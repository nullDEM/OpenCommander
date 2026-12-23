import Foundation

public struct ComparisonItem: Identifiable, Hashable, Sendable {
    public enum State: String, Sendable { case onlyLeft, onlyRight, differs }
    /// Ścieżka względem porównywanych folderów.
    public let relativePath: String
    public let state: State
    public let isDirectory: Bool
    public let leftSize: Int64?
    public let rightSize: Int64?
    public let leftDate: Date?
    public let rightDate: Date?
    public var id: String { relativePath }
}

public struct FolderDiff: Sendable {
    public var items: [ComparisonItem] = []
    public var identical = 0
    /// Elementy nieodczytane lub pominięte (dowiązania, błędy) — wynik jest wtedy niepełny.
    public var skipped = 0
    public var truncated = false
    /// Tylko porównanie z serwerem: pliki uznane za takie same, bo mają ten sam rozmiar, a data na serwerze jest nowsza
    /// (wysłany plik dostaje datę wysłania) albo serwer nie podaje wiarygodnych dat.
    public var serverLater = 0
    public var sizeOnly = 0
    public init() {}
}

/// Porównanie dwóch drzew po nazwie, rodzaju, rozmiarze i dacie modyfikacji (bez czytania zawartości).
/// Foldery obecne tylko po jednej stronie są raportowane jako jedna pozycja (bez rozwijania).
public enum FolderComparison {
    /// Różnica dat poniżej tego progu jest ignorowana (systemy plików FAT zaokrąglają do 2 s).
    public static let dateTolerance: TimeInterval = 2.5
    public static let itemLimit = 20000

    public static func compare(left: URL, right: URL) async throws -> FolderDiff {
        let task = Task.detached(priority: .userInitiated) { try compareSync(left: left, right: right) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private struct Node { let isDir: Bool; let isLink: Bool; let size: Int64?; let date: Date? }

    private static func list(_ dir: URL) -> [String: Node]? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return nil }
        var map: [String: Node] = [:]
        for u in urls {
            let v = try? u.resourceValues(forKeys: Set(keys))
            let link = v?.isSymbolicLink ?? false
            map[u.lastPathComponent] = Node(isDir: !link && (v?.isDirectory ?? false), isLink: link,
                                            size: v?.fileSize.map(Int64.init), date: v?.contentModificationDate)
        }
        return map
    }

    public static func compareSync(left: URL, right: URL) throws -> FolderDiff {
        var result = FolderDiff()
        // Przechodzenie poziomami: pary podfolderów jednego poziomu są listowane równolegle (listowanie to praca dysku).
        var frontier = [Pair(l: left, r: right, prefix: "")]
        let stop = StopFlag()
        while !frontier.isEmpty {
            let level = try ParallelWork.map(frontier, stop: stop) { pair, stop in try compareOne(pair, stop: stop) }
            var next: [Pair] = []
            for part in level {
                guard let part else { continue }
                result.items += part.items
                result.identical += part.identical
                result.skipped += part.skipped
                next += part.children
            }
            if result.items.count >= itemLimit { result.truncated = true; break }
            frontier = next
        }
        result.items.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        if result.items.count > itemLimit { result.items.removeLast(result.items.count - itemLimit) }
        return result
    }

    private struct Pair { let l: URL; let r: URL; let prefix: String }
    private struct Partial { var items: [ComparisonItem] = []; var identical = 0; var skipped = 0; var children: [Pair] = [] }

    /// Jedna para folderów (bez schodzenia w głąb — podfoldery wracają jako `children`).
    private static func compareOne(_ p: Pair, stop: StopFlag) throws -> Partial {
        var out = Partial()
        guard let lm = list(p.l), let rm = list(p.r) else { out.skipped = 1; return out }
        for name in Set(lm.keys).union(rm.keys) {
            try stop.check()
            let rel = p.prefix + name
            switch (lm[name], rm[name]) {
            case let (a?, nil):
                out.items.append(.init(relativePath: rel, state: .onlyLeft, isDirectory: a.isDir, leftSize: a.size, rightSize: nil, leftDate: a.date, rightDate: nil))
            case let (nil, b?):
                out.items.append(.init(relativePath: rel, state: .onlyRight, isDirectory: b.isDir, leftSize: nil, rightSize: b.size, leftDate: nil, rightDate: b.date))
            case let (a?, b?):
                if a.isLink || b.isLink { out.skipped += 1; continue }
                if a.isDir && b.isDir {
                    out.children.append(Pair(l: p.l.appendingPathComponent(name, isDirectory: true),
                                             r: p.r.appendingPathComponent(name, isDirectory: true), prefix: rel + "/"))
                } else if a.isDir != b.isDir {
                    out.items.append(.init(relativePath: rel, state: .differs, isDirectory: false, leftSize: a.size, rightSize: b.size, leftDate: a.date, rightDate: b.date))
                } else if a.size == b.size, datesClose(a.date, b.date) {
                    out.identical += 1
                } else {
                    out.items.append(.init(relativePath: rel, state: .differs, isDirectory: false, leftSize: a.size, rightSize: b.size, leftDate: a.date, rightDate: b.date))
                }
            case (nil, nil): break
            }
        }
        return out
    }

    private static func datesClose(_ a: Date?, _ b: Date?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.timeIntervalSince(b)) <= dateTolerance
    }

    // MARK: Z serwerem

    /// Folder na tym Macu kontra folder na serwerze (dokładnie jedna strona zdalna). Bez pobierania treści plików.
    /// Ten sam rozmiar i nowsza data na serwerze = bez zmian: tak wygląda każdy plik po wysłaniu.
    public static func compareWithServer(left: URL, right: URL, provider: any FileProvider, exclusions: NamePatterns = .none,
                                         progress: @Sendable (Int) -> Void = { _ in }) async throws -> FolderDiff {
        let serverOnRight = right.isRemoteLocation
        guard serverOnRight != left.isRemoteLocation, let server = RemoteLocation(url: serverOnRight ? right : left) else {
            throw NetworkError.unsupported(tr("porównanie dwóch serwerów"))
        }
        let localRoot = serverOnRight ? left : right
        var result = FolderDiff()
        var queue: [(local: URL, remote: RemotePath, prefix: String)] = [(localRoot, server.path, "")]
        var folders = 0
        while !queue.isEmpty {
            try Task.checkCancellation()
            let (local, remote, prefix) = queue.removeFirst()
            folders += 1
            progress(folders)
            let entries: [RemoteEntry]
            do { entries = try await provider.list(remote) } catch {
                if prefix.isEmpty || error is CancellationError || (error as? NetworkError) == .cancelled || RemoteTransferEngine.isInterruption(error) { throw error }
                result.skipped += 1; continue
            }
            guard let mine = await Task.detached(operation: { list(local) }).value else {
                if prefix.isEmpty { throw OperationError.sourceMissing(local.lastPathComponent) }
                result.skipped += 1; continue
            }
            let datesKnown = provider.capabilities.reliableMetadata
            // Nazwy z serwera bywają w innej postaci Unicode niż na dysku.
            func key(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
            func ignored(_ name: String, _ isDir: Bool) -> Bool { name.hasPrefix(TempJournal.tempPrefix) || name == ".DS_Store" || exclusions.matches(name, isDirectory: isDir) }
            let ours = Dictionary(mine.map { (key($0.key), (name: $0.key, node: $0.value)) }, uniquingKeysWith: { a, _ in a })
            let theirs = Dictionary(entries.map { (key($0.name), $0) }, uniquingKeysWith: { a, _ in a })
            for k in Set(ours.keys).union(theirs.keys) {
                let a = ours[k], b = theirs[k]
                if ignored(k, a?.node.isDir ?? b?.isDirectory ?? false) { continue }
                if a?.node.isLink == true || b?.kind == .symlink || b?.kind == .other { result.skipped += 1; continue }
                let bDate = datesKnown ? b?.modified : nil
                func item(_ state: ComparisonItem.State, isDirectory: Bool) -> ComparisonItem {
                    let (l, s) = ((a?.node.isDir == true ? nil : a?.node.size, a?.node.date), (b?.isDirectory == true ? nil : b?.size, bDate))
                    let (x, y) = serverOnRight ? (l, s) : (s, l)
                    return ComparisonItem(relativePath: prefix + (a?.name ?? b?.name ?? k), state: state, isDirectory: isDirectory,
                                          leftSize: x.0, rightSize: y.0, leftDate: x.1, rightDate: y.1)
                }
                switch (a, b) {
                case let (a?, nil): result.items.append(item(serverOnRight ? .onlyLeft : .onlyRight, isDirectory: a.node.isDir))
                case let (nil, b?): result.items.append(item(serverOnRight ? .onlyRight : .onlyLeft, isDirectory: b.isDirectory))
                case let (a?, b?):
                    if a.node.isDir && b.isDirectory {
                        queue.append((local.appendingPathComponent(a.name, isDirectory: true), try remote.appending(b.name), prefix + a.name + "/"))
                    } else if a.node.isDir != b.isDirectory || a.node.size != b.size {
                        result.items.append(item(.differs, isDirectory: false))
                    } else if let mineDate = a.node.date, let serverDate = bDate {
                        if mineDate.timeIntervalSince(serverDate) > dateTolerance { result.items.append(item(.differs, isDirectory: false)) }
                        else {
                            result.identical += 1
                            if serverDate.timeIntervalSince(mineDate) > dateTolerance { result.serverLater += 1 }
                        }
                    } else { result.identical += 1; result.sizeOnly += 1 }
                case (nil, nil): break
                }
            }
            if result.items.count >= itemLimit { result.truncated = true; break }
        }
        result.items.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        return result
    }
}
