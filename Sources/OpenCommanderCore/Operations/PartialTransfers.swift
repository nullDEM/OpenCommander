import Foundation

/// Pozostałości przerwanych transferów z serwerem, które można **jawnie** wznowić.
///
/// Wpis powstaje tylko po zerwaniu połączenia albo przekroczeniu limitu czasu (nie po anulowaniu przez użytkownika).
/// Pobieranie: częściowy plik lokalny `.opencommander-tmp-…` w folderze docelowym. Wysyłanie: plik tymczasowy
/// `.opencommander-tmp-…` na serwerze. Przed wznowieniem silnik sprawdza, że źródło się nie zmieniło (rozmiar i data)
/// i że ostatnie bajty częściowej kopii zgadzają się ze źródłem (zakładka do 64 KiB). To nie jest pełna suma
/// kontrolna — pełne porównanie wymagałoby ponownego przesłania całości.
public final class PartialTransfers: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        /// `folder`: niepełny, widoczny folder po nieudanym pobraniu — `part` to jego ścieżka na tym Macu.
        public enum Direction: String, Codable, Sendable { case download, upload, folder }
        public var id = UUID()
        public let direction: Direction
        public let connectionID: UUID
        /// Pobieranie: ścieżka pliku na serwerze. Wysyłanie: ścieżka folderu docelowego na serwerze.
        public let remote: String
        /// Pobieranie: folder docelowy na tym Macu. Wysyłanie: ścieżka pliku źródłowego na tym Macu.
        public let local: String
        /// Częściowa kopia: plik lokalny (pobieranie) albo plik na serwerze (wysyłanie).
        public let part: String
        /// Pełny rozmiar źródła w chwili przerwania.
        public let size: Int64
        /// Data modyfikacji źródła w chwili przerwania (sekundy od 2001-01-01; `nil`, gdy serwer jej nie podał).
        public let modified: Double?
        public let createdAt: Date

        public init(direction: Direction, connectionID: UUID, remote: String, local: String, part: String,
                    size: Int64, modified: Date?, createdAt: Date = Date()) {
            self.direction = direction; self.connectionID = connectionID; self.remote = remote; self.local = local
            self.part = part; self.size = size; self.modified = modified?.timeIntervalSinceReferenceDate; self.createdAt = createdAt
        }

        /// Czy źródło jest nadal takie, jak w chwili przerwania (rozmiar i data — tolerancja 1 ms).
        public func sourceUnchanged(size: Int64?, modified: Date?) -> Bool {
            guard size == self.size else { return false }
            switch (self.modified, modified) {
            case (nil, nil): return true
            case let (a?, b?): return abs(a - b.timeIntervalSinceReferenceDate) < 0.001
            default: return false
            }
        }
    }

    /// Okno zakładki porównywanej przed wznowieniem.
    public static let overlapWindow: Int64 = 64 * 1024
    /// Po tylu dniach niewznowione pozostałości lokalne są sprzątane (tylko pliki z prefiksem tymczasowym).
    public static let maxAge: TimeInterval = 7 * 24 * 3600

    /// Fragment do porównania: ostatnie bajty części (do `overlapWindow`). `nil`, gdy część jest pusta lub nie krótsza od całości.
    public static func overlap(partLength: Int64, total: Int64, window: Int64 = overlapWindow) -> (offset: Int64, length: Int)? {
        guard partLength > 0, partLength < total else { return nil }
        let n = min(window, partLength)
        return (partLength - n, Int(n))
    }

    private let url: URL?
    private let lock = NSLock()
    private var items: [Entry]

    public static let shared = PartialTransfers(url: {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.opencommander.OpenCommander", isDirectory: true)
        return base.appendingPathComponent("partial-transfers.json", isDirectory: false)
    }())

    /// `url == nil` — tylko w pamięci (testy).
    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode([Entry].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    public var entries: [Entry] { lock.withLock { items } }

    public func find(_ direction: Entry.Direction, connectionID: UUID, remote: String, local: String) -> Entry? {
        lock.withLock { items.last { $0.direction == direction && $0.connectionID == connectionID && $0.remote == remote && $0.local == local } }
    }

    /// Czy dla źródła z nieudanego zadania czeka częściowa kopia (do pokazania przycisku „Wznów”).
    public func hasPartial(source: URL, destination: URL?) -> Bool {
        guard let destination else { return false }
        if let loc = RemoteLocation(url: source) {
            return find(.download, connectionID: loc.connectionID, remote: loc.path.string, local: destination.path) != nil
                || find(.folder, connectionID: loc.connectionID, remote: loc.path.string, local: destination.path) != nil
        }
        if let dest = RemoteLocation(url: destination), source.isFileURL {
            return find(.upload, connectionID: dest.connectionID, remote: dest.path.string, local: source.path) != nil
        }
        return false
    }

    /// Niepełny folder o tej ścieżce (menu „Dokończ pobieranie z serwera”).
    public func incompleteFolder(at url: URL) -> Entry? {
        lock.withLock { items.last { $0.direction == .folder && $0.part == url.path } }
    }

    public func add(_ entry: Entry) {
        lock.withLock {
            items.removeAll { $0.direction == entry.direction && $0.connectionID == entry.connectionID && $0.remote == entry.remote && $0.local == entry.local }
            items.append(entry)
        }
        save()
    }

    public func remove(_ id: UUID) {
        let changed: Bool = lock.withLock {
            let before = items.count
            items.removeAll { $0.id == id }
            return items.count != before
        }
        if changed { save() }
    }

    /// Usuwa z rejestru wpisy starsze niż `maxAge` i zwraca je (wołający sprząta własne pliki tymczasowe).
    /// Niepełne foldery należą do użytkownika, więc nie wygasają.
    public func expire(now: Date = Date()) -> [Entry] {
        let isOld: (Entry) -> Bool = { $0.direction != .folder && now.timeIntervalSince($0.createdAt) > Self.maxAge }
        let old: [Entry] = lock.withLock {
            let o = items.filter(isOld)
            items.removeAll(where: isOld)
            return o
        }
        if !old.isEmpty { save() }
        return old
    }

    private func save() {
        guard let url else { return }
        let snapshot = entries
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
