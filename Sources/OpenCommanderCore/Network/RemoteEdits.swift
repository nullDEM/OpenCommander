import Foundation

/// Rozmiar i data modyfikacji — wystarczą, by zauważyć zmianę bez czytania treści pliku.
public struct FileStamp: Equatable, Codable, Sendable {
    public let size: Int64
    public let modified: Date?
    public init(size: Int64, modified: Date?) { self.size = size; self.modified = modified }

    /// Stan pliku lokalnego (czyta tylko atrybuty). Woła się poza głównym wątkiem.
    public static func of(local url: URL) -> FileStamp? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (a[.size] as? NSNumber)?.int64Value else { return nil }
        return FileStamp(size: size, modified: a[.modificationDate] as? Date)
    }

    /// Ta sama wersja (daty z dokładnością do sekundy — serwery FTP podają często tylko sekundy).
    public func sameVersion(as other: FileStamp) -> Bool {
        guard size == other.size else { return false }
        switch (modified, other.modified) {
        case let (a?, b?): return abs(a.timeIntervalSince(b)) < 1
        default: return true
        }
    }
}

/// Plik z serwera otwarty na tym Macu: pobrana kopia w osobnym folderze i stan obu stron z chwili pobrania
/// (albo ostatniego wysłania). Nic nie jest wysyłane automatycznie — wysłanie z powrotem wymaga potwierdzenia.
public struct RemoteOpenedFile: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    /// Adres `ocremote://` pliku na serwerze.
    public let remote: URL
    /// Kopia na tym Macu.
    public let local: URL
    public var localBaseline: FileStamp
    /// Stan pliku na serwerze; `nil`, gdy serwer nie podał rozmiaru.
    public var remoteBaseline: FileStamp?

    public init(id: UUID, remote: URL, local: URL, localBaseline: FileStamp, remoteBaseline: FileStamp?) {
        self.id = id; self.remote = remote; self.local = local
        self.localBaseline = localBaseline; self.remoteBaseline = remoteBaseline
    }

    public var name: String { local.lastPathComponent }

    /// Folder na serwerze, do którego trafia wysyłka z powrotem.
    public var remoteFolder: URL? {
        guard let loc = RemoteLocation(url: remote) else { return nil }
        return RemoteLocation(connectionID: loc.connectionID, path: loc.path.parent).url
    }

    /// Czy kopia zmieniła się od pobrania / ostatniego wysłania.
    public func isModifiedLocally(now: FileStamp?) -> Bool {
        guard let now else { return false }        // kopia zniknęła — nie ma czego wysyłać
        return !now.sameVersion(as: localBaseline)
    }

    /// Po udanym wysłaniu: punktem odniesienia jest stan kopii sprzed startu wysyłania. Stan „po” zawierałby też zapisy
    /// zrobione w trakcie, które na serwer nie dotarły, i aplikacja uznałaby je za wysłane.
    public mutating func markSent(stampBeforeSending: FileStamp, remote: FileStamp?) {
        localBaseline = stampBeforeSending
        remoteBaseline = remote
    }

    /// Czy plik na serwerze zmienił się od pobrania (ktoś inny go zapisał albo usunął).
    public func serverChanged(now: RemoteEntry?) -> Bool {
        guard let base = remoteBaseline else { return false }
        guard let now, let size = now.size else { return true }
        return !FileStamp(size: size, modified: now.modified).sameVersion(as: base)
    }

    /// Osobny folder dla każdej otwartej kopii (pod tą samą nazwą mogą być pliki z różnych serwerów).
    public static func folder(for id: UUID, in base: URL) -> URL {
        base.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// Folder kopii w Application Support, nie w Caches: kopia może zawierać niewysłane zmiany, a Caches system czyści sam.
    public static var defaultBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.opencommander.OpenCommander", isDirectory: true)
            .appendingPathComponent("Otwarte z serwerów", isDirectory: true)
    }
}

/// Lista otwartych kopii w pliku JSON (bez sekretów), żeby niewysłane zmiany przetrwały ponowne uruchomienie aplikacji.
public struct RemoteOpenedFileStore: Sendable {
    private let url: URL
    public init(url: URL) { self.url = url }
    public static var `default`: RemoteOpenedFileStore {
        RemoteOpenedFileStore(url: RemoteOpenedFile.defaultBase.deletingLastPathComponent().appendingPathComponent("opened-remote-files.json", isDirectory: false))
    }

    /// Tylko kopie, które nadal istnieją i mają poprawny adres serwera.
    public func load() -> [RemoteOpenedFile] {
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([RemoteOpenedFile].self, from: data) else { return [] }
        return list.filter { RemoteLocation(url: $0.remote) != nil && $0.local.isFileURL && FileManager.default.fileExists(atPath: $0.local.path) }
    }

    public func save(_ files: [RemoteOpenedFile]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(files).write(to: url, options: .atomic)
    }
}
