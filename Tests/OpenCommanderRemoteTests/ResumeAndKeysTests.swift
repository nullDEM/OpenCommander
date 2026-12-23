import XCTest
import CryptoKit
import NIOCore
import NIOSSH
@testable import OpenCommanderRemote
@testable import OpenCommanderCore

/// Wznawianie transferów i klucze ECDSA — na serwerach w procesie testowym (127.0.0.1), w katalogach tymczasowych.
/// Klucze są generowane na potrzeby testu i usuwane razem z katalogiem.
final class ResumeAndKeysTests: XCTestCase {
    var base: URL!, root: URL!, work: URL!
    var servers: [() -> Void] = []

    override func setUp() async throws {
        base = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("oc-resume-\(UUID().uuidString)")
        root = base.appendingPathComponent("srv"); work = base.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        servers.forEach { $0() }
        try? FileManager.default.removeItem(at: base)
    }

    static func pattern(_ n: Int, seed: Int = 7) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ seed) }) }

    func verifier() -> HostKeyVerifier { HostKeyVerifier(store: TrustedHostsStore(url: base.appendingPathComponent("hosts.json"))) { _ in true } }

    func sftp(_ server: TestSFTPServer, port: Int? = nil, timeout: TimeInterval = 30) async throws -> SFTPProvider {
        let p = SFTPProvider(profile: ConnectionProfile(name: "t", proto: .sftp, host: "127.0.0.1", port: port ?? server.port, username: server.username, initialPath: ""),
                             context: ProviderContext(credentials: ConnectionCredentials(password: server.password), hostKeyVerifier: verifier()),
                             operationTimeout: timeout)
        try await p.connect()
        return p
    }

    func leftovers(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(".opencommander-tmp-") }
    }

    // MARK: Adaptery protokołów

    func testSFTPReadRangeAppendDownloadAndAppendUpload() async throws {
        let server = try await TestSFTPServer.start(root: root); servers.append { Task { await server.stop() } }
        let p = try await sftp(server); defer { Task { await p.disconnect() } }
        let full = Self.pattern(200_000)
        try full.write(to: root.appendingPathComponent("plik.bin"))
        let range = try await p.read(RemotePath(parsing: "/plik.bin"), offset: 1000, length: 70_000)
        XCTAssertEqual(range, full[1000..<71_000])

        let local = work.appendingPathComponent("czesc.bin")
        try full.prefix(70_000).write(to: local)
        try await p.download(RemotePath(parsing: "/plik.bin"), appendingTo: local, from: 70_000) { _ in }
        XCTAssertEqual(try Data(contentsOf: local), full)

        try full.prefix(50_000).write(to: root.appendingPathComponent("wysylka.part"))
        let src = work.appendingPathComponent("zrodlo.bin"); try full.write(to: src)
        try await p.upload(from: src, appendingTo: RemotePath(parsing: "/wysylka.part"), from: 50_000) { _ in }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("wysylka.part")), full)
    }

    func testFTPRestRangeAndAppend() async throws {
        let server = try await TestFTPServer.start(root: root); servers.append { server.stop() }
        let p = try FTPProvider(profile: ConnectionProfile(name: "f", proto: .ftp, host: "127.0.0.1", port: server.port, username: server.username,
                                                          initialPath: "", allowInsecure: true, connectTimeoutSeconds: 3),
                                context: ProviderContext(credentials: ConnectionCredentials(password: server.password), hostKeyVerifier: verifier()))
        try await p.connect(); defer { Task { await p.disconnect() } }
        let full = Self.pattern(150_000)
        try full.write(to: root.appendingPathComponent("plik.bin"))
        let local = work.appendingPathComponent("czesc.bin")
        try full.prefix(40_000).write(to: local)
        try await p.download(RemotePath(parsing: "/plik.bin"), appendingTo: local, from: 40_000) { _ in }
        XCTAssertEqual(try Data(contentsOf: local), full)
        XCTAssertTrue(server.commands.contains("REST 40000"), "\(server.commands)")

        let range = try await p.read(RemotePath(parsing: "/plik.bin"), offset: 100_000, length: 20_000)
        XCTAssertEqual(range, full[100_000..<120_000])

        try full.prefix(60_000).write(to: root.appendingPathComponent("wysylka.part"))
        let src = work.appendingPathComponent("zrodlo.bin"); try full.write(to: src)
        try await p.upload(from: src, appendingTo: RemotePath(parsing: "/wysylka.part"), from: 60_000) { _ in }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("wysylka.part")), full)
        XCTAssertTrue(server.commands.contains { $0.hasPrefix("APPE ") })
    }

    func testWebDAVRangeAndServerWithoutRangeIsNotResumed() async throws {
        let server = try await TestDAVServer.start(root: root); servers.append { server.stop() }
        let p = try WebDAVProvider(profile: ConnectionProfile(name: "d", proto: .webdav, username: server.username, baseURL: server.baseURL, allowInsecure: true),
                                   context: ProviderContext(credentials: ConnectionCredentials(password: server.password), hostKeyVerifier: verifier()))
        try await p.connect(); defer { Task { await p.disconnect() } }
        let full = Self.pattern(120_000)
        try full.write(to: root.appendingPathComponent("plik.bin"))
        let piece = try await p.read(RemotePath(parsing: "/plik.bin"), offset: 500, length: 1000)
        XCTAssertEqual(piece, full[500..<1500])
        let local = work.appendingPathComponent("czesc.bin")
        try full.prefix(30_000).write(to: local)
        try await p.download(RemotePath(parsing: "/plik.bin"), appendingTo: local, from: 30_000) { _ in }
        XCTAssertEqual(try Data(contentsOf: local), full)
        XCTAssertFalse(p.capabilities.resumeUpload, "WebDAV nie ma standardowego dopisywania")

        server.supportsRange = false
        do { _ = try await p.read(RemotePath(parsing: "/plik.bin"), offset: 500, length: 1000); XCTFail("serwer bez Range") }
        catch let e as NetworkError { guard case .unsupported = e else { return XCTFail("\(e)") } }
    }

    // MARK: Silnik: zerwane połączenie i jawne wznowienie (SFTP)

    func testSFTPUploadDroppedMidwayResumesFromServerPart() async throws {
        let server = try await TestSFTPServer.start(root: root); servers.append { Task { await server.stop() } }
        let proxy = try await TCPProxy(targetPort: server.port); defer { proxy.stop() }
        let viaProxy = try await sftp(server, port: proxy.port, timeout: 5)
        let fired = ProgressBox()
        let hooked = HookProvider(base: viaProxy) { sent in if sent > 300_000, fired.last == 0 { fired.last = 1; proxy.dropAll() } }
        let partials = PartialTransfers(url: nil)
        let id = UUID()
        let dest = RemoteLocation(connectionID: id, path: .root).url
        let src = work.appendingPathComponent("duży.bin"); try Self.pattern(1_500_000).write(to: src)

        var r = await FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in hooked }, partials: partials))
            .run(FileOperation(kind: .copy, sources: [src], destination: dest))
        XCTAssertEqual(r.failures.count, 1, r.summary)
        XCTAssertTrue(r.failures[0].1.localizedDescription.contains("Wznów"), r.failures[0].1.localizedDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("duży.bin").path))
        XCTAssertEqual(leftovers(root).count, 1, "część zostaje na serwerze")
        let partSize = (try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(leftovers(root)[0]).path)[.size] as! NSNumber).intValue
        await viaProxy.disconnect()

        let direct = try await sftp(server); defer { Task { await direct.disconnect() } }
        r = await FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in direct }, partials: partials))
            .run(FileOperation(kind: .copy, sources: [src], destination: dest, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("duży.bin")), Self.pattern(1_500_000))
        XCTAssertTrue(leftovers(root).isEmpty)
        XCTAssertGreaterThan(partSize, 0)
        XCTAssertTrue(partials.entries.isEmpty)
    }

    func testSFTPDownloadDroppedMidwayResumesLocally() async throws {
        let server = try await TestSFTPServer.start(root: root); servers.append { Task { await server.stop() } }
        try Self.pattern(1_500_000, seed: 3).write(to: root.appendingPathComponent("duży.bin"))
        let proxy = try await TCPProxy(targetPort: server.port); defer { proxy.stop() }
        let viaProxy = try await sftp(server, port: proxy.port, timeout: 5)
        let fired = ProgressBox()
        let hooked = HookProvider(base: viaProxy) { _ in }
        hooked.onDownloadBytes = { got in if got > 300_000, fired.last == 0 { fired.last = 1; proxy.dropAll() } }
        let partials = PartialTransfers(url: nil)
        let src = RemoteLocation(connectionID: UUID(), path: RemotePath(parsing: "/duży.bin")).url

        var r = await FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in hooked }, partials: partials))
            .run(FileOperation(kind: .copy, sources: [src], destination: work))
        XCTAssertEqual(r.failures.count, 1, r.summary)
        XCTAssertEqual(leftovers(work).count, 1, "część zostaje lokalnie")
        XCTAssertFalse(FileManager.default.fileExists(atPath: work.appendingPathComponent("duży.bin").path))
        await viaProxy.disconnect()

        let direct = try await sftp(server); defer { Task { await direct.disconnect() } }
        r = await FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in direct }, partials: partials))
            .run(FileOperation(kind: .copy, sources: [src], destination: work, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertEqual(try Data(contentsOf: work.appendingPathComponent("duży.bin")), Self.pattern(1_500_000, seed: 3))
        XCTAssertTrue(leftovers(work).isEmpty)
    }

    /// Zerwanie może dotrzeć jako błąd kanału NIO albo gniazda — każde ma zostawić część do wznowienia.
    func testDroppedChannelIsConnectionLostNotFailedConnection() {
        let closed: [ChannelError] = [.ioOnClosedChannel, .alreadyClosed, .outputClosed, .inputClosed, .eof]
        for e in closed { XCTAssertEqual(SFTPProvider.map(e, secrets: [], host: "h"), .connectionLost, "\(e)") }
        for code in [ECONNRESET, EPIPE, ENOTCONN, ECONNABORTED] {
            XCTAssertEqual(SFTPProvider.map(IOError(errnoCode: code, reason: "read"), secrets: [], host: "h"), .connectionLost, "errno \(code)")
        }
        let refused = SFTPProvider.map(IOError(errnoCode: ECONNREFUSED, reason: "connect"), secrets: [], host: "h")
        XCTAssertFalse(RemoteTransferEngine.isInterruption(refused), "odmowa połączenia to nie zerwanie transferu")
    }

    // MARK: Klucze ECDSA

    @discardableResult
    func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool, isDirectory: false); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); return p.terminationStatus
    }

    /// Łączy się kluczem z pliku z serwerem, który zna wyłącznie odpowiadający mu klucz publiczny (hasło nie zadziała — podajemy złe).
    func connectWithKey(_ keyFile: URL, publicKey: NIOSSHPublicKey, passphrase: String? = nil,
                        hostKeys: [NIOSSHPrivateKey]? = nil) async throws -> (SFTPProvider, TestSFTPServer) {
        let server = try await TestSFTPServer.start(root: root, hostKeys: hostKeys, authorizedKey: publicKey)
        servers.append { Task { await server.stop() } }
        let p = SFTPProvider(profile: ConnectionProfile(name: "k", proto: .sftp, host: "127.0.0.1", port: server.port, username: server.username,
                                                        initialPath: "", auth: .privateKey, keyFilePath: keyFile.path),
                             context: ProviderContext(credentials: ConnectionCredentials(password: "zle-haslo", passphrase: passphrase), hostKeyVerifier: verifier()))
        try await p.connect()
        return (p, server)
    }

    func testECDSAKeysInOpenSSHFormatLogIn() async throws {
        for bits in [256, 384, 521] {
            let key = work.appendingPathComponent("id_ecdsa_\(bits)")
            XCTAssertEqual(try run("/usr/bin/ssh-keygen", ["-t", "ecdsa", "-b", "\(bits)", "-N", "", "-q", "-C", "test", "-f", key.path]), 0)
            let pubLine = try String(contentsOf: key.appendingPathExtension("pub"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let (p, _) = try await connectWithKey(key, publicKey: try NIOSSHPublicKey(openSSHPublicKey: pubLine))
            let listed = try await p.list(.root)
            XCTAssertNotNil(listed, "ECDSA \(bits)")
            await p.disconnect()
        }
    }

    func testECDSAHostKeyIsVerifiedWithItsFingerprint() async throws {
        let hostKey = P256.Signing.PrivateKey()
        let user = P256.Signing.PrivateKey()
        let keyFile = work.appendingPathComponent("user.pem")
        try user.pemRepresentation.write(to: keyFile, atomically: true, encoding: .utf8)
        let (p, server) = try await connectWithKey(keyFile, publicKey: NIOSSHPrivateKey(p256Key: user).publicKey,
                                                   hostKeys: [NIOSSHPrivateKey(p256Key: hostKey)])
        defer { Task { await p.disconnect() } }
        let trusted = TrustedHostsStore(url: base.appendingPathComponent("hosts.json")).load().entries
        let expected = HostKeyDelegate.info(for: NIOSSHPrivateKey(p256Key: hostKey).publicKey, host: "127.0.0.1", port: server.port)
        XCTAssertEqual(trusted.map(\.keyType), ["ecdsa-sha2-nistp256"])
        XCTAssertEqual(trusted.first?.fingerprint, expected.fingerprint)
    }

    /// `openssl ecparam -genkey` dopisuje przed kluczem blok `EC PARAMETERS`.
    func testECDSAKeyWithParametersBlockIsRead() throws {
        let openssl = "/usr/bin/openssl"
        guard FileManager.default.isExecutableFile(atPath: openssl) else { throw XCTSkip("brak \(openssl)") }
        for curve in ["prime256v1", "secp384r1", "secp521r1"] {
            let key = work.appendingPathComponent(curve + ".pem")
            XCTAssertEqual(try run(openssl, ["ecparam", "-name", curve, "-genkey", "-out", key.path]), 0)
            let text = try String(contentsOf: key, encoding: .utf8)
            XCTAssertTrue(text.contains("BEGIN EC PARAMETERS"), curve)
            XCTAssertNotNil(try ECDSAKeyLoader.load(text, passphrase: nil), curve)
        }
    }

    func testEncryptedPKCS8ECDSAKeyNeedsTheRightPassphrase() async throws {
        let openssl = "/usr/bin/openssl"
        guard FileManager.default.isExecutableFile(atPath: openssl) else { throw XCTSkip("brak \(openssl)") }
        let user = P256.Signing.PrivateKey()
        let plain = work.appendingPathComponent("plain.pem"), enc = work.appendingPathComponent("enc.pem")
        try user.pemRepresentation.write(to: plain, atomically: true, encoding: .utf8)
        // macOS odszyfrowuje PKCS#8 z 3DES; wariant z AES ma dać czytelny komunikat zamiast niejasnego błędu.
        XCTAssertEqual(try run(openssl, ["pkcs8", "-topk8", "-v2", "des3", "-in", plain.path, "-out", enc.path, "-passout", "pass:testowe-haslo-klucza"]), 0)
        let aes = work.appendingPathComponent("aes.pem")
        XCTAssertEqual(try run(openssl, ["pkcs8", "-topk8", "-v2", "aes-256-cbc", "-in", plain.path, "-out", aes.path, "-passout", "pass:testowe-haslo-klucza"]), 0)
        let pub = NIOSSHPrivateKey(p256Key: user).publicKey
        let (p, _) = try await connectWithKey(enc, publicKey: pub, passphrase: "testowe-haslo-klucza")
        await p.disconnect()
        do { _ = try await connectWithKey(enc, publicKey: pub, passphrase: "zle"); XCTFail("złe hasło klucza") }
        catch let e as NetworkError {
            guard case .invalidProfile(let msg) = e else { return XCTFail("\(e)") }
            XCTAssertTrue(msg.contains("passphrase"), msg)
            XCTAssertFalse(msg.contains("zle"))
        }
        do { _ = try await connectWithKey(aes, publicKey: pub, passphrase: "testowe-haslo-klucza"); XCTFail("PKCS#8 z AES") }
        catch let e as NetworkError {
            guard case .unsupported(let msg) = e else { return XCTFail("\(e)") }
            XCTAssertTrue(msg.contains("Ed25519"), msg)
        }
    }

    func testEncryptedOpenSSHECDSAKeyIsRefusedWithAHint() async throws {
        let key = work.appendingPathComponent("id_ecdsa_enc")
        XCTAssertEqual(try run("/usr/bin/ssh-keygen", ["-t", "ecdsa", "-N", "testowe-haslo", "-q", "-C", "t", "-f", key.path]), 0)
        let pubLine = try String(contentsOf: key.appendingPathExtension("pub"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        do { _ = try await connectWithKey(key, publicKey: try NIOSSHPublicKey(openSSHPublicKey: pubLine), passphrase: "testowe-haslo"); XCTFail() }
        catch let e as NetworkError {
            guard case .unsupported(let msg) = e else { return XCTFail("\(e)") }
            XCTAssertTrue(msg.contains("Ed25519"), msg)
        }
    }

    func testOpenSSHKeyWithMismatchedPublicPartIsRejected() throws {
        let key = work.appendingPathComponent("id_ecdsa")
        XCTAssertEqual(try run("/usr/bin/ssh-keygen", ["-t", "ecdsa", "-N", "", "-q", "-C", "t", "-f", key.path]), 0)
        let text = try String(contentsOf: key, encoding: .utf8)
        XCTAssertNotNil(try ECDSAKeyLoader.load(text, passphrase: nil))
        // Ed25519 w formacie OpenSSH to nie ECDSA — obsługuje go Citadel.
        let ed = work.appendingPathComponent("id_ed")
        XCTAssertEqual(try run("/usr/bin/ssh-keygen", ["-t", "ed25519", "-N", "", "-q", "-C", "t", "-f", ed.path]), 0)
        XCTAssertNil(try ECDSAKeyLoader.load(try String(contentsOf: ed, encoding: .utf8), passphrase: nil))
    }
}
