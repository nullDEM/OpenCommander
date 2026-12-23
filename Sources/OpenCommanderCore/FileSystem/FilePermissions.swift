import Darwin
import Foundation

/// Uprawnienia uniksowe (dziewięć bitów rwx).
public struct FilePermissions: Equatable, Sendable {
    public var mode: Int
    public init(mode: Int) { self.mode = mode & 0o777 }

    /// „644”, „0755”; `nil`, gdy to nie jest liczba ósemkowa do 777.
    public init?(octal text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard (3...4).contains(t.count), let v = Int(t, radix: 8), v >= 0, v <= 0o777, t.allSatisfy(\.isNumber) else { return nil }
        mode = v
    }

    /// Z listingu serwera: „rwxr-xr-x” albo „0755”.
    public init?(listing: String?) {
        guard let listing else { return nil }
        if let o = FilePermissions(octal: listing) { self = o; return }
        let c = Array(listing.suffix(9))
        guard c.count == 9, c.allSatisfy({ "rwxsStT-".contains($0) }) else { return nil }
        mode = c.enumerated().reduce(0) { $0 | ($1.element == "-" || $1.element == "S" || $1.element == "T" ? 0 : 1 << (8 - $1.offset)) }
    }

    /// Uprawnienia elementu na dysku (bez podążania za dowiązaniem).
    public static func read(_ url: URL) -> FilePermissions? { var i = stat(); return lstat(url.path, &i) == 0 ? FilePermissions(mode: Int(i.st_mode)) : nil }

    public var octal: String { let s = String(mode, radix: 8); return String(repeating: "0", count: 3 - s.count) + s }

    public enum Who: Int, CaseIterable, Sendable { case owner = 6, group = 3, others = 0 }
    public enum Right: Int, CaseIterable, Sendable { case read = 4, write = 2, execute = 1 }
    public subscript(_ who: Who, _ right: Right) -> Bool {
        get { mode & (right.rawValue << who.rawValue) != 0 }
        set { if newValue { mode |= right.rawValue << who.rawValue } else { mode &= ~(right.rawValue << who.rawValue) } }
    }
}

public struct PermissionChange: Sendable {
    public let mode: FilePermissions
    /// Gdy podane: folder dostaje `mode`, a jego zawartość — osobno pliki i podfoldery.
    public let contents: (files: FilePermissions, folders: FilePermissions)?
    public init(mode: FilePermissions, contents: (files: FilePermissions, folders: FilePermissions)? = nil) { self.mode = mode; self.contents = contents }

    public struct Outcome: Equatable, Sendable {
        public var changed = 0
        public var failures: [String] = []
        public init() {}
    }

    // MARK: Lokalnie

    /// Dowiązania są pomijane (nigdy nie zmieniamy uprawnień celu). Bity specjalne (setuid, sticky) zostają.
    static func setMode(_ path: String, _ mode: FilePermissions) throws {
        var info = stat()
        guard lstat(path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_mode & S_IFMT != S_IFLNK else { return }
        let value = (info.st_mode & 0o7000) | mode_t(mode.mode)
        guard fchmodat(AT_FDCWD, path, value, AT_SYMLINK_NOFOLLOW) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    public func apply(to urls: [URL]) -> Outcome {
        var out = Outcome()
        func set(_ url: URL, _ m: FilePermissions) {
            do { try Self.setMode(url.path, m); out.changed += 1 }
            catch { out.failures.append("„\(url.lastPathComponent)”: \(error.localizedDescription)") }
        }
        for url in urls {
            if let contents, Self.kind(url) == S_IFDIR {
                var folders: [URL] = []
                let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [], errorHandler: { u, e in
                    out.failures.append("„\(u.lastPathComponent)”: \(e.localizedDescription)"); return true
                })
                while let u = walker?.nextObject() as? URL {
                    switch Self.kind(u) {
                    case S_IFDIR: folders.append(u)
                    case S_IFREG: set(u, contents.files)
                    default: break
                    }
                }
                // Foldery na końcu, od najgłębszych: odebranie sobie prawa wejścia nie może uciąć przeglądania.
                for f in folders.reversed() { set(f, contents.folders) }
            }
            set(url, mode)
        }
        return out
    }

    private static func kind(_ url: URL) -> mode_t? { var i = stat(); return lstat(url.path, &i) == 0 ? i.st_mode & S_IFMT : nil }

    // MARK: Na serwerze

    public func apply(to path: RemotePath, provider: any FileProvider) async throws -> Outcome {
        guard provider.capabilities.setPermissions else { throw NetworkError.unsupported(tr("zmiana uprawnień")) }
        guard let entry = try await provider.stat(path) else { throw NetworkError.notFound(path.string) }
        guard entry.kind == .file || entry.kind == .directory else { return Outcome() }   // dowiązanie: serwer zmieniłby jego cel
        var out = Outcome()
        if let contents, entry.kind == .directory { try await applyInside(path, contents, provider, depth: 0, &out) }
        try await set(path, mode, provider, &out)
        return out
    }

    private func applyInside(_ dir: RemotePath, _ c: (files: FilePermissions, folders: FilePermissions), _ p: any FileProvider, depth: Int, _ out: inout Outcome) async throws {
        guard depth < RemoteTransferEngine.maxDepth else { return }
        for e in try await p.list(dir) {
            try Task.checkCancellation()
            guard let child = try? dir.appending(e.name) else { continue }
            switch e.kind {
            case .file: try await set(child, c.files, p, &out)
            case .directory:
                do { try await applyInside(child, c, p, depth: depth + 1, &out) } catch { try Self.note(error, child, &out) }
                try await set(child, c.folders, p, &out)
            case .symlink, .other: break
            }
        }
    }

    private func set(_ path: RemotePath, _ m: FilePermissions, _ p: any FileProvider, _ out: inout Outcome) async throws {
        do { try await p.setPermissions(path, mode: m.mode); out.changed += 1 } catch { try Self.note(error, path, &out) }
    }

    /// Błąd jednego elementu zapisujemy; zerwanie, anulowanie i brak obsługi przerywają całość.
    private static func note(_ error: Error, _ path: RemotePath, _ out: inout Outcome) throws {
        if error is CancellationError || RemoteTransferEngine.isInterruption(error) { throw error }
        if let n = error as? NetworkError { if n == .cancelled { throw n }; if case .unsupported = n { throw n } }
        out.failures.append("„\(path.lastComponent ?? "/")”: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
    }
}
