import Foundation

/// Historia wykonanych operacji (co, skąd, dokąd, wynik). Tylko zapis faktów — bez cofania (aplikacja nie obiecuje undo).
/// Plik w Application Support (osobno dla każdego identyfikatora pakietu), najwyżej `limit` wpisów.
public final class OperationHistory: @unchecked Sendable {
    public struct Entry: Codable, Identifiable, Equatable, Sendable {
        public var id: UUID
        public var date: Date
        public var title: String
        /// Pierwsze nazwy elementów (do podglądu), pełna liczba w `itemCount`.
        public var names: [String]
        public var itemCount: Int
        /// Folder źródłowy (pierwszego elementu) i docelowy — do „Pokaż w panelu”.
        public var sourceFolder: String?
        public var destination: String?
        public var result: String
        public var succeeded: Bool

        public init(id: UUID = UUID(), date: Date = Date(), title: String, names: [String], itemCount: Int,
                    sourceFolder: String?, destination: String?, result: String, succeeded: Bool) {
            self.id = id; self.date = date; self.title = title; self.names = names; self.itemCount = itemCount
            self.sourceFolder = sourceFolder; self.destination = destination; self.result = result; self.succeeded = succeeded
        }
    }

    public static let limit = 500
    private let fileURL: URL
    private let lock = NSLock()
    private var list: [Entry]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        list = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    public static let shared: OperationHistory = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "OpenCommander", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return OperationHistory(fileURL: dir.appendingPathComponent("operation-history.json"))
    }()

    /// Najnowsze na początku.
    public var entries: [Entry] { lock.withLock { list } }

    public func record(_ e: Entry) {
        lock.withLock {
            list.insert(e, at: 0)
            if list.count > Self.limit { list.removeLast(list.count - Self.limit) }
            save()
        }
    }

    public func clear() { lock.withLock { list = []; save() } }

    private func save() {
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// Wpis dla zakończonej operacji z kolejki.
    public static func entry(for op: FileOperation, state: OperationState, report: OperationReport?) -> Entry {
        let local = op.sources.first.map { $0.isFileURL ? $0.deletingLastPathComponent().path : $0.absoluteString }
        let dest = op.destination.map { $0.isFileURL ? $0.path : $0.absoluteString }
        let result: String
        switch state {
        case .completed: result = report?.summary ?? tr("gotowe")
        case .completedWithIssues: result = tr("z błędami — ") + (report?.summary ?? "")
        case .failed: result = tr("nie powiodło się")
        case .cancelled: result = tr("anulowano — ") + (report?.summary ?? tr("nic nie wykonano"))
        default: result = "\(state)"
        }
        return Entry(title: op.title, names: op.sources.prefix(5).map(\.lastPathComponent), itemCount: op.sources.count,
                     sourceFolder: local, destination: dest, result: result, succeeded: state == .completed)
    }
}

/// Ścieżki w różnych formatach do schowka.
public enum PathFormat: String, CaseIterable, Identifiable, Sendable {
    case posix, quoted, tilde, fileURL, name, parent
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .posix: return tr("Ścieżka")
        case .quoted: return tr("Ścieżka w cudzysłowie (dla Terminala)")
        case .tilde: return tr("Ścieżka z ~")
        case .fileURL: return tr("Adres file://")
        case .name: return tr("Sama nazwa")
        case .parent: return tr("Folder nadrzędny")
        }
    }

    public func format(_ urls: [URL], home: String = NSHomeDirectory()) -> String {
        urls.map { url in
            let p = url.isFileURL ? url.path : url.absoluteString
            switch self {
            case .posix: return p
            case .quoted: return "'" + p.replacingOccurrences(of: "'", with: "'\\''") + "'"
            case .tilde: return p == home ? "~" : (p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p)
            case .fileURL: return url.isFileURL ? URL(fileURLWithPath: p, isDirectory: url.hasDirectoryPath).absoluteString : p
            case .name: return url.lastPathComponent
            case .parent: return url.deletingLastPathComponent().path
            }
        }.joined(separator: "\n")
    }
}
