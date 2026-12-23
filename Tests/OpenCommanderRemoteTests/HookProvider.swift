import Foundation
@testable import OpenCommanderRemote
@testable import OpenCommanderCore

/// Provider-opakowanie: woła `onUploadBytes` przy każdym kawałku uploadu (deterministyczne wstrzykiwanie awarii/anulowania).
final class HookProvider: FileProvider, @unchecked Sendable {
    let base: any FileProvider; let hook: @Sendable (Int64) -> Void
    var onDownloadBytes: (@Sendable (Int64) -> Void)?
    /// Symuluje system lub narzędzie w tle, które po zapisie pliku oznacza go jako ukryty (`UF_HIDDEN`).
    var hideDownloadedFiles = false
    init(base: any FileProvider, onUploadBytes: @escaping @Sendable (Int64) -> Void) { self.base = base; self.hook = onUploadBytes }
    var capabilities: ProviderCapabilities { base.capabilities }
    func connect() async throws { try await base.connect() }
    func disconnect() async { await base.disconnect() }
    func initialPath() async throws -> RemotePath { try await base.initialPath() }
    func list(_ p: RemotePath) async throws -> [RemoteEntry] { try await base.list(p) }
    func stat(_ p: RemotePath) async throws -> RemoteEntry? { try await base.stat(p) }
    func download(_ p: RemotePath, to l: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let h = onDownloadBytes
        try await base.download(p, to: l) { n in h?(n); progress(n) }
        if hideDownloadedFiles { chflags(l.path, UInt32(UF_HIDDEN)) }
    }
    func download(_ p: RemotePath, appendingTo l: URL, from o: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await base.download(p, appendingTo: l, from: o, progress: progress)
    }
    func read(_ p: RemotePath, offset: Int64, length: Int) async throws -> Data { try await base.read(p, offset: offset, length: length) }
    func upload(from l: URL, appendingTo p: RemotePath, from o: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await base.upload(from: l, appendingTo: p, from: o, progress: progress)
    }
    func upload(from l: URL, to p: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let h = hook
        try await base.upload(from: l, to: p, overwrite: overwrite) { n in h(n); progress(n) }
    }
    func makeDirectory(_ p: RemotePath) async throws { try await base.makeDirectory(p) }
    func rename(_ a: RemotePath, to b: RemotePath) async throws { try await base.rename(a, to: b) }
    func setPermissions(_ p: RemotePath, mode: Int) async throws { try await base.setPermissions(p, mode: mode) }
    func delete(_ p: RemotePath, isDirectory: Bool) async throws { try await base.delete(p, isDirectory: isDirectory) }
}
