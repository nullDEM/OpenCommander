import Foundation

/// Co dany serwer faktycznie potrafi. Nie zakładamy identycznych możliwości — UI pokazuje tylko to,
/// co jest zaimplementowane i wspierane; resztę zgłasza jako `NetworkError.unsupported`.
public struct ProviderCapabilities: Equatable, Sendable {
    public var list = true
    public var read = true
    public var write = true
    public var makeDirectory = true
    public var rename = true
    /// Przeniesienie w obrębie serwera (nie między serwerami i nie między lokalnym a zdalnym).
    public var move = true
    public var delete = true
    /// Wznawianie przerwanych **pobrań**: `download(_:appendingTo:from:)` i `read(_:offset:length:)`.
    /// Wznowienie jest zawsze jawną decyzją użytkownika i poprzedza je weryfikacja (patrz `RemoteTransferEngine`).
    public var resume = false
    /// Wznawianie przerwanych **wysyłek** (dopisywanie do pliku tymczasowego na serwerze): `upload(from:appendingTo:from:)`.
    public var resumeUpload = false
    /// Jedno połączenie obsługuje wiele równoczesnych transferów (HTTP). Inaczej równoległość wymaga osobnych połączeń.
    public var concurrentTransfers = false
    /// Zmiana uprawnień (chmod): SFTP zawsze, FTP — dopóki serwer nie odrzuci `SITE CHMOD`, WebDAV nie.
    public var setPermissions = false
    /// Listowanie zwraca ustrukturyzowane, pewne metadane (FTP: MLSD; LIST jest tylko heurystyką).
    public var reliableMetadata = true

    public init() {}
}

public enum RemoteEntryKind: String, Sendable, Codable { case file, directory, symlink, other }

public struct RemoteEntry: Equatable, Sendable {
    public var name: String
    public var kind: RemoteEntryKind
    public var size: Int64?
    public var modified: Date?
    public var permissions: String?
    /// Dla dowiązania: czy cel jest katalogiem (ustalone przez stat; `nil` = nieznane).
    public var symlinkTargetIsDirectory: Bool?

    public init(name: String, kind: RemoteEntryKind, size: Int64? = nil, modified: Date? = nil,
                permissions: String? = nil, symlinkTargetIsDirectory: Bool? = nil) {
        self.name = name; self.kind = kind; self.size = size; self.modified = modified
        self.permissions = permissions; self.symlinkTargetIsDirectory = symlinkTargetIsDirectory
    }

    public var isDirectory: Bool { kind == .directory }
}

/// Dostawca plików zdalnych. Wszystkie metody są asynchroniczne i poza głównym wątkiem; anulowanie przez `Task.cancel()`
/// (w obsługiwanym zakresie — po anulowaniu provider zgłasza `NetworkError.cancelled`).
public protocol FileProvider: Sendable {
    var capabilities: ProviderCapabilities { get }

    func connect() async throws
    func disconnect() async
    /// Katalog początkowy po zalogowaniu (np. katalog domowy).
    func initialPath() async throws -> RemotePath

    func list(_ path: RemotePath) async throws -> [RemoteEntry]
    /// `nil`, gdy zasób nie istnieje.
    func stat(_ path: RemotePath) async throws -> RemoteEntry?

    /// Pobiera do wskazanego pliku lokalnego (tworzy go; wołający odpowiada za plik tymczasowy i finalny rename).
    func download(_ path: RemotePath, to localFile: URL, progress: @escaping @Sendable (Int64) -> Void) async throws
    /// Wysyła plik lokalny pod `path`. Provider nie może nadpisać istniejącego zasobu, jeśli `overwrite == false`.
    func upload(from localFile: URL, to path: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws

    func makeDirectory(_ path: RemotePath) async throws
    func rename(_ from: RemotePath, to: RemotePath) async throws
    /// Usuwa pojedynczy plik albo PUSTY katalog. Rekurencja jest po stronie wołającego (listowanie + usuwanie).
    func delete(_ path: RemotePath, isDirectory: Bool) async throws

    /// Ustawia dziewięć bitów rwx pliku lub folderu. Tylko gdy `capabilities.setPermissions`.
    func setPermissions(_ path: RemotePath, mode: Int) async throws

    /// Dopisuje do ISTNIEJĄCEGO pliku lokalnego dane z serwera od bajtu `offset` (wznowienie pobrania).
    /// `progress` dostaje liczbę bajtów całego pliku (łącznie z już pobranymi). Tylko gdy `capabilities.resume`.
    func download(_ path: RemotePath, appendingTo localFile: URL, from offset: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws
    /// Odczytuje fragment pliku z serwera (weryfikacja zakładki przed wznowieniem). Tylko gdy `capabilities.resume`.
    func read(_ path: RemotePath, offset: Int64, length: Int) async throws -> Data
    /// Dopisuje do ISTNIEJĄCEGO pliku na serwerze dane z pliku lokalnego od bajtu `offset` (wznowienie wysyłki).
    /// Tylko gdy `capabilities.resumeUpload`.
    func upload(from localFile: URL, appendingTo path: RemotePath, from offset: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws
}

public extension FileProvider {
    func setPermissions(_ path: RemotePath, mode: Int) async throws { throw NetworkError.unsupported(tr("zmiana uprawnień")) }
    func download(_ path: RemotePath, appendingTo localFile: URL, from offset: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
        throw NetworkError.unsupported(tr("wznawianie pobierania"))
    }
    func read(_ path: RemotePath, offset: Int64, length: Int) async throws -> Data {
        throw NetworkError.unsupported(tr("odczyt fragmentu pliku"))
    }
    func upload(from localFile: URL, appendingTo path: RemotePath, from offset: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
        throw NetworkError.unsupported(tr("wznawianie wysyłania"))
    }
}
