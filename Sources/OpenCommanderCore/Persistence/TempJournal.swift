import Foundation

/// Dziennik plików tymczasowych aplikacji. Pozwala po awarii lub zamknięciu w trakcie operacji
/// posprzątać wyłącznie własne pliki — i odzyskać dane, które chwilowo leżały pod nazwą tymczasową.
public final class TempJournal: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            /// Niepełna kopia — można usunąć.
            case copy
            /// Oryginał przeniesiony pod nazwę tymczasową (rename) — NIE wolno usuwać, trzeba przywrócić.
            case movedSource
        }
        public var tmp: String
        public var kind: Kind
        public var original: String?
        public init(tmp: String, kind: Kind, original: String? = nil) {
            self.tmp = tmp; self.kind = kind; self.original = original
        }
    }

    public struct SweepResult: Equatable, Sendable {
        public var removed = 0
        public var restored = 0
        /// Pliki, których nie wolno było ani usunąć, ani przywrócić — zostają dla użytkownika.
        public var leftBehind: [String] = []
        public var isEmpty: Bool { removed == 0 && restored == 0 && leftBehind.isEmpty }
    }

    public static let tempPrefix = ".opencommander-tmp-"

    private let fileURL: URL
    private let lock = NSLock()
    private var entries: [String: Entry]
    /// Trzymana przez całe życie aplikacji; `nil` — dziennik bez blokady (testy).
    private let instanceLock: FileLock?

    public convenience init(fileURL: URL) { self.init(fileURL: fileURL, instanceLock: nil) }

    private init(fileURL: URL, instanceLock: FileLock?) {
        self.fileURL = fileURL
        self.instanceLock = instanceLock
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Dictionary(list.map { ($0.tmp, $0) }, uniquingKeysWith: { a, _ in a })
        } else {
            entries = [:]
        }
    }

    public static var `default`: TempJournal {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        // Folder wg identyfikatora pakietu: instancje o innym identyfikatorze (np. testowa kopia) nie współdzielą dziennika.
        let id = Bundle.main.bundleIdentifier ?? "OpenCommander"
        let dir = base.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return exclusive(in: dir)
    }

    private static let maxInstances = 32
    private static func fileURL(_ slot: Int, in dir: URL) -> URL {
        dir.appendingPathComponent(slot == 0 ? "temp-journal.json" : "temp-journal-\(slot).json", isDirectory: false)
    }

    /// Dziennik na wyłączność tej uruchomionej kopii aplikacji. Bez tego druga kopia (np. z Xcode obok zainstalowanej)
    /// przy starcie uznałaby trwające transfery pierwszej za pozostałości po awarii i usunęłaby ich pliki.
    /// Blokadę zwalnia jądro także po awarii, więc porzucone dzienniki sprząta następne uruchomienie.
    static func exclusive(in dir: URL) -> TempJournal {
        for slot in 0..<maxInstances {
            let url = fileURL(slot, in: dir)
            if let lock = FileLock(url.appendingPathExtension("lock")) { return TempJournal(fileURL: url, instanceLock: lock) }
        }
        return TempJournal(fileURL: dir.appendingPathComponent("temp-journal-\(UUID().uuidString).json"))
    }

    /// Dzienniki innych kopii, które już nie działają (ich blokada jest wolna).
    private func sweepAbandoned(into result: inout SweepResult) {
        guard instanceLock != nil else { return }
        let dir = fileURL.deletingLastPathComponent()
        for slot in 0..<Self.maxInstances {
            let url = Self.fileURL(slot, in: dir)
            guard url.lastPathComponent != fileURL.lastPathComponent, FileManager.default.fileExists(atPath: url.path),
                  let lock = FileLock(url.appendingPathExtension("lock")) else { continue }
            let r = TempJournal(fileURL: url, instanceLock: nil).sweep()
            withExtendedLifetime(lock) {}
            result.removed += r.removed; result.restored += r.restored; result.leftBehind += r.leftBehind
        }
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }

    public func register(_ entry: Entry) {
        lock.lock(); defer { lock.unlock() }
        entries[entry.tmp] = entry
        save()
    }

    public func unregister(tmpPath: String) {
        lock.lock(); defer { lock.unlock() }
        if entries.removeValue(forKey: tmpPath) != nil { save() }
    }

    /// Sprząta po poprzedniej sesji. Wywołuj przy starcie, zanim ruszy jakakolwiek operacja.
    public func sweep() -> SweepResult {
        lock.lock(); defer { lock.unlock() }
        var result = SweepResult()
        let fm = FileManager.default
        for entry in entries.values {
            let tmp = URL(fileURLWithPath: entry.tmp)
            // Twarda zasada: dotykamy wyłącznie plików o naszej nazwie tymczasowej.
            guard tmp.lastPathComponent.hasPrefix(Self.tempPrefix),
                  (try? fm.attributesOfItem(atPath: tmp.path)) != nil else { continue }
            switch entry.kind {
            case .copy:
                if (try? fm.removeItem(at: tmp)) != nil { result.removed += 1 } else { result.leftBehind.append(entry.tmp) }
            case .movedSource:
                guard let original = entry.original else { result.leftBehind.append(entry.tmp); continue }
                let originalURL = URL(fileURLWithPath: original)
                if (try? fm.attributesOfItem(atPath: originalURL.path)) == nil,
                   (try? SafeRename.move(tmp, to: originalURL)) != nil {
                    result.restored += 1
                } else {
                    result.leftBehind.append(entry.tmp)
                }
            }
        }
        entries.removeAll()
        save()
        sweepAbandoned(into: &result)
        return result
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Array(entries.values)) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
