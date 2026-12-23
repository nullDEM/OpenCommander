import CoreGraphics
import Foundation

/// Węzeł mapy zajętości dysku. Drobne elementy folderu są łączone w jeden węzeł „pozostałe”, żeby drzewo dużego
/// dysku nie zajmowało setek MB pamięci.
public final class DiskNode: Identifiable, @unchecked Sendable {
    public let id = UUID()
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    /// Węzeł zbiorczy „pozostałe” (wiele małych elementów).
    public let isAggregate: Bool
    public internal(set) var size: Int64
    public internal(set) var children: [DiskNode]
    public internal(set) var fileCount: Int

    init(name: String, url: URL, isDirectory: Bool, isAggregate: Bool = false, size: Int64 = 0, children: [DiskNode] = [], fileCount: Int = 0) {
        self.name = name; self.url = url; self.isDirectory = isDirectory; self.isAggregate = isAggregate
        self.size = size; self.children = children; self.fileCount = fileCount
    }
}

public struct DiskUsageResult: Sendable {
    public let root: DiskNode
    /// Największe pliki w całym drzewie (malejąco).
    public let largestFiles: [(url: URL, size: Int64)]
    public let unreadableFolders: Int
}

/// Skan zajętości: rozmiary logiczne plików (jak w „Rozmiar folderu”), bez podążania za dowiązaniami i bez
/// wchodzenia na inne woluminy. Liczony wyłącznie na żądanie użytkownika. Podfoldery pierwszego poziomu równolegle.
public enum DiskUsage {
    /// Ile dzieci folderu zostaje osobno; reszta trafia do węzła „pozostałe”.
    public static let keptChildren = 60
    public static let largestFilesLimit = 100

    public static func scan(_ root: URL, progress: (@Sendable (Int) -> Void)? = nil) async throws -> DiskUsageResult {
        let task = Task.detached(priority: .userInitiated) { try scanSync(root, progress: progress) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var files: [(URL, Int64)] = []
        private var minKept: Int64 = 0
        var unreadable = 0
        var scanned = 0
        let progress: (@Sendable (Int) -> Void)?
        init(progress: (@Sendable (Int) -> Void)?) { self.progress = progress }

        func add(file url: @autoclosure () -> URL, size: Int64) {
            lock.lock(); defer { lock.unlock() }
            guard files.count < largestFilesLimit * 4 || size > minKept else { return }
            files.append((url(), size))
            if files.count >= largestFilesLimit * 8 {
                files.sort { $0.1 > $1.1 }
                files.removeLast(files.count - largestFilesLimit * 4)
                minKept = files.last?.1 ?? 0
            }
        }
        func noteUnreadable() { lock.lock(); unreadable += 1; lock.unlock() }
        func noteScanned(_ n: Int) {
            lock.lock(); scanned += n; let total = scanned; lock.unlock()
            if total % 2000 < n { progress?(total) }
        }
        var largest: [(URL, Int64)] {
            lock.lock(); defer { lock.unlock() }
            return Array(files.sorted { $0.1 > $1.1 }.prefix(largestFilesLimit))
        }
    }

    public static func scanSync(_ root: URL, progress: (@Sendable (Int) -> Void)? = nil) throws -> DiskUsageResult {
        let collector = Collector(progress: progress)
        let stop = StopFlag()
        let name = root.lastPathComponent.isEmpty ? root.path : root.lastPathComponent
        let node = DiskNode(name: name, url: root, isDirectory: true)
        let items = try entries(of: root, collector: collector, stop: stop)
        var dirs: [(String, URL)] = []
        for item in items {
            if item.isDirectory { dirs.append((item.name, root.appendingPathComponent(item.name, isDirectory: true))) }
            else { add(file: item, in: root, to: node, collector: collector) }
        }
        let subtrees = try ParallelWork.map(dirs, stop: stop) { pair, stop in
            try scanDirectory(name: pair.0, url: pair.1, collector: collector, stop: stop)
        }
        for sub in subtrees.compactMap({ $0 }) { node.children.append(sub); node.size += sub.size; node.fileCount += sub.fileCount }
        compact(node)
        return DiskUsageResult(root: node, largestFiles: collector.largest.map { (url: $0.0, size: $0.1) },
                               unreadableFolders: collector.unreadable)
    }

    struct Item { let name: String; let isDirectory: Bool; let size: Int64 }

    /// Elementy folderu: dowiązania jako pliki o rozmiarze 0, punkty montowania pomijane.
    static func entries(of dir: URL, collector: Collector, stop: StopFlag) throws -> [Item] {
        try stop.check()
        if let raws = BulkDirectoryReader.read(dir, isCancelled: { stop.isSet }) {
            try stop.check()
            collector.noteScanned(raws.count)
            return raws.compactMap { $0.isMountPoint ? nil : Item(name: $0.name, isDirectory: $0.isDirectory, size: $0.isDirectory ? 0 : $0.size) }
        }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .volumeIdentifierKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else {
            collector.noteUnreadable(); return []
        }
        let volume = try? dir.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        collector.noteScanned(urls.count)
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            let link = v.isSymbolicLink ?? false
            let isDir = !link && (v.isDirectory ?? false)
            if isDir, let volume, let other = v.volumeIdentifier as? NSObject, !volume.isEqual(other) { return nil }
            return Item(name: u.lastPathComponent, isDirectory: isDir, size: isDir ? 0 : Int64(v.fileSize ?? 0))
        }
    }

    private static func add(file item: Item, in dir: URL, to node: DiskNode, collector: Collector) {
        node.children.append(DiskNode(name: item.name, url: dir.appendingPathComponent(item.name), isDirectory: false, size: item.size, fileCount: 1))
        node.size += item.size
        node.fileCount += 1
        collector.add(file: dir.appendingPathComponent(item.name), size: item.size)
    }

    static func scanDirectory(name: String, url: URL, collector: Collector, stop: StopFlag) throws -> DiskNode {
        let node = DiskNode(name: name, url: url, isDirectory: true)
        for item in try entries(of: url, collector: collector, stop: stop) {
            if item.isDirectory {
                let child = try scanDirectory(name: item.name, url: url.appendingPathComponent(item.name, isDirectory: true),
                                              collector: collector, stop: stop)
                node.children.append(child); node.size += child.size; node.fileCount += child.fileCount
            } else {
                add(file: item, in: url, to: node, collector: collector)
            }
        }
        compact(node)
        return node
    }

    /// Sortuje dzieci malejąco i łączy nadmiar w „pozostałe”.
    static func compact(_ node: DiskNode) {
        node.children.sort { $0.size > $1.size }
        guard node.children.count > keptChildren else { return }
        let rest = node.children[keptChildren...]
        let aggregate = DiskNode(name: tr("Pozostałe (\(rest.count))"), url: node.url, isDirectory: false, isAggregate: true,
                                 size: rest.reduce(0) { $0 + $1.size }, fileCount: rest.reduce(0) { $0 + $1.fileCount })
        node.children = Array(node.children[..<keptChildren]) + [aggregate]
    }
}

/// Układ „squarified treemap” (Bruls, Huizing, van Wijk): prostokąty o polach proporcjonalnych do wartości,
/// możliwie zbliżone do kwadratów. Wartości ≤ 0 dostają pusty prostokąt.
public enum Treemap {
    public static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var result = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0) { $0 + max($1, 0) }
        guard total > 0, rect.width > 0, rect.height > 0 else { return result }
        let scale = Double(rect.width * rect.height) / total
        let order = values.indices.filter { values[$0] > 0 }.sorted { values[$0] > values[$1] }
        var remaining = rect
        var row: [Int] = []

        func worst(_ row: [Int], side: Double) -> Double {
            let areas = row.map { values[$0] * scale }
            let sum = areas.reduce(0, +)
            guard let maxA = areas.max(), let minA = areas.min(), sum > 0, minA > 0 else { return .infinity }
            return max(side * side * maxA / (sum * sum), (sum * sum) / (side * side * minA))
        }
        func place(_ row: [Int]) {
            let areas = row.map { values[$0] * scale }
            let sum = areas.reduce(0, +)
            if remaining.width >= remaining.height {
                let w = CGFloat(sum / Double(remaining.height))
                var y = remaining.minY
                for (i, idx) in row.enumerated() {
                    let h = CGFloat(areas[i]) / w
                    result[idx] = CGRect(x: remaining.minX, y: y, width: w, height: h); y += h
                }
                remaining = CGRect(x: remaining.minX + w, y: remaining.minY, width: max(0, remaining.width - w), height: remaining.height)
            } else {
                let h = CGFloat(sum / Double(remaining.width))
                var x = remaining.minX
                for (i, idx) in row.enumerated() {
                    let w = CGFloat(areas[i]) / h
                    result[idx] = CGRect(x: x, y: remaining.minY, width: w, height: h); x += w
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + h, width: remaining.width, height: max(0, remaining.height - h))
            }
        }
        for idx in order {
            let side = Double(min(remaining.width, remaining.height))
            if row.isEmpty || worst(row + [idx], side: side) <= worst(row, side: side) {
                row.append(idx)
            } else {
                place(row); row = [idx]
            }
        }
        if !row.isEmpty { place(row) }
        return result
    }
}
