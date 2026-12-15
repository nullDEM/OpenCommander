import Foundation

/// Rejestr elementów przeniesionych do Kosza przez OpenCommander: adres w Koszu → pierwotne miejsce.
/// Na jego podstawie działa „Odłóż z powrotem” (pomysł za Strata Files, MIT). Elementy wyrzucone przez Findera
/// nie są tu zapisane — dla nich zostaje Finder. Plik rejestru: Application Support (osobno dla każdego identyfikatora pakietu).
public final class TrashLedger: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var map: [String: String]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL), let m = try? JSONDecoder().decode([String: String].self, from: data) {
            map = m
        } else {
            map = [:]
        }
    }

    public static let shared: TrashLedger = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "OpenCommander", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return TrashLedger(fileURL: dir.appendingPathComponent("trash-ledger.json"))
    }()

    public func record(trashed: URL, original: URL) {
        lock.withLock { map[trashed.path] = original.path; save() }
    }

    public func original(of trashed: URL) -> URL? {
        lock.withLock { map[trashed.path].map { URL(fileURLWithPath: $0) } }
    }

    public func forget(_ trashed: URL) { lock.withLock { map[trashed.path] = nil; save() } }

    /// Usuwa wpisy elementów, których już nie ma w Koszu (opróżniony Kosz, usunięte w Finderze). Wołaj poza wątkiem głównym.
    public func prune() {
        lock.withLock {
            let before = map.count
            map = map.filter { FileManager.default.fileExists(atPath: $0.key) || isLink($0.key) }
            if map.count != before { save() }
        }
    }

    private func isLink(_ path: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    private func save() {
        if let data = try? JSONEncoder().encode(map) { try? data.write(to: fileURL, options: .atomic) }
    }
}
