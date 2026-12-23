import Foundation

/// Zapisana kopia folderu z serwera: każde wykonanie tworzy nowy folder z datą. Pliki, które się nie zmieniły od
/// poprzedniej udanej kopii, są klonowane z niej na dysku, a pobierane są tylko zmienione. Starych kopii nic nie usuwa.
public struct ServerBackup: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var connectionID: UUID
    public var remotePath: String
    /// Folder na tym Macu, w którym powstają kolejne kopie.
    public var folder: String
    /// Ostatnia UDANA kopia (podstawa następnej).
    public var lastSnapshot: String?
    public var lastRun: Date?
    public var lastResult: String?

    public init(name: String, connectionID: UUID, remotePath: String, folder: String) {
        self.name = name; self.connectionID = connectionID; self.remotePath = remotePath; self.folder = folder
    }

    /// „strona 2026-12-23 17.30.05” — bez dwukropków, sortuje się według daty.
    public static func snapshotName(_ name: String, at date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = timeZone; f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        return "\(safe.hasPrefix(".") || safe.isEmpty ? "kopia" + safe : safe) \(f.string(from: date))"
    }

    public func operation(at date: Date = Date()) -> FileOperation {
        let source = RemoteLocation(connectionID: connectionID, path: RemotePath(parsing: remotePath)).url
        var op = FileOperation(kind: .copy, sources: [source], destination: URL(fileURLWithPath: folder, isDirectory: true), conflictPolicy: .keepBoth)
        op.saveAs = Self.snapshotName(name, at: date)
        op.baseline = lastSnapshot.map { URL(fileURLWithPath: $0, isDirectory: true) }
        op.backupID = id
        op.label = tr("Kopia serwera: „\(name)”")
        return op
    }
}

/// Lista kopii w ustawieniach (bez sekretów — tylko identyfikator połączenia i ścieżki).
public struct ServerBackupStore {
    private let defaults: UserDefaults
    private let key = "OpenCommander.serverBackups.v1"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> [ServerBackup] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([ServerBackup].self, from: $0) } ?? []
    }
    public func save(_ list: [ServerBackup]) { if let d = try? JSONEncoder().encode(list) { defaults.set(d, forKey: key) } }
}
