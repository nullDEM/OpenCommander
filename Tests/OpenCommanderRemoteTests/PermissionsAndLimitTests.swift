import XCTest
@testable import OpenCommanderCore
@testable import OpenCommanderRemote

private func mode(_ u: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions]) as? NSNumber)?.intValue ?? -1 }

/// Mierzy czas transferu z limitem 400 kB/s: 200 kB musi trwać co najmniej ~0,2 s (0,5 s minus zapas 0,25 s).
private func limited(_ body: () async throws -> Void) async throws -> TimeInterval {
    TransferLimiter.shared.bytesPerSecond = 400_000
    defer { TransferLimiter.shared.bytesPerSecond = nil }
    let t = Date(); try await body(); return Date().timeIntervalSince(t)
}

extension FTPIntegrationTests {
    func testChmodAndUnsupportedServer() async throws {
        try write("a ą.txt", "x"); let p = try await provider(); defer { Task { await p.disconnect() } }
        XCTAssertTrue(p.capabilities.setPermissions)
        try await p.setPermissions(RemotePath(parsing: "/a ą.txt"), mode: 0o640)
        XCTAssertEqual(mode(root.appendingPathComponent("a ą.txt")), 0o640)
        do { try await p.setPermissions(RemotePath(parsing: "/brak"), mode: 0o640); XCTFail() } catch {}
        XCTAssertTrue(p.capabilities.setPermissions, "błąd jednego pliku nie wyłącza funkcji")
        server.supportsChmod = false
        do { try await p.setPermissions(RemotePath(parsing: "/a ą.txt"), mode: 0o600); XCTFail() } catch let e as NetworkError { guard case .unsupported = e else { return XCTFail("\(e)") } }
        XCTAssertFalse(p.capabilities.setPermissions)
    }

    func testSpeedLimitBothWays() async throws {
        let p = try await provider(); defer { Task { await p.disconnect() } }
        let src = try localFile("l.bin", bytes: 200_000), back = work.appendingPathComponent("b.bin")
        let up = try await limited { try await p.upload(from: src, to: RemotePath(parsing: "/l.bin"), overwrite: false) { _ in } }
        let down = try await limited { try await p.download(RemotePath(parsing: "/l.bin"), to: back) { _ in } }
        XCTAssertGreaterThan(up, 0.2); XCTAssertGreaterThan(down, 0.2); XCTAssertEqual(try Data(contentsOf: src), try Data(contentsOf: back))
    }
}

extension WebDAVIntegrationTests {
    func testSpeedLimitBothWaysAndNoChmod() async throws {
        try await start(); let p = try await provider(); defer { Task { await p.disconnect() } }
        XCTAssertFalse(p.capabilities.setPermissions)
        let src = try localFile("l.bin", bytes: 200_000), back = work.appendingPathComponent("b.bin")
        let up = try await limited { try await p.upload(from: src, to: RemotePath(parsing: "/l.bin"), overwrite: false) { _ in } }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("l.bin")), try Data(contentsOf: src), "wysyłanie strumieniem nie zmienia treści")
        let down = try await limited { try await p.download(RemotePath(parsing: "/l.bin"), to: back) { _ in } }
        XCTAssertGreaterThan(up, 0.2); XCTAssertGreaterThan(down, 0.2); XCTAssertEqual(try Data(contentsOf: src), try Data(contentsOf: back))
    }
}

extension SFTPIntegrationTests {
    func testChmodKeepsSpecialBits() async throws {
        let p = try await connected(); defer { Task { await p.disconnect() } }
        XCTAssertTrue(p.capabilities.setPermissions)
        let f = root.appendingPathComponent("a.txt"), d = root.appendingPathComponent("d")
        try "x".write(to: f, atomically: true, encoding: .utf8); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: d.path)
        try await p.setPermissions(RemotePath(parsing: "/a.txt"), mode: 0o640); XCTAssertEqual(mode(f), 0o640)
        try await p.setPermissions(RemotePath(parsing: "/d"), mode: 0o755); XCTAssertEqual(mode(d), 0o1755, "bit „sticky” zostaje")
        let shown = try await p.stat(RemotePath(parsing: "/a.txt"))?.permissions
        XCTAssertEqual(FilePermissions(listing: shown)?.octal, "640")
    }

    func testReplacingFileKeepsPermissionsOnServer() async throws {
        let p = try await connected(); defer { Task { await p.disconnect() } }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("oc-perm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: local) }
        let src = local.appendingPathComponent("skrypt.sh"), old = root.appendingPathComponent("skrypt.sh")
        try "nowy".write(to: src, atomically: true, encoding: .utf8); try "stary".write(to: old, atomically: true, encoding: .utf8)
        for wanted in [0o600, 0o755] {
            try FileManager.default.setAttributes([.posixPermissions: wanted], ofItemAtPath: old.path)
            let r = await FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in p }))
                .run(FileOperation(kind: .copy, sources: [src], destination: RemoteLocation(connectionID: UUID(), path: .root).url, conflictPolicy: .replace))
            XCTAssertEqual(r.completedCount, 1, r.summary); XCTAssertEqual(r.permissionsLost, 0)
            XCTAssertEqual(mode(old), wanted); XCTAssertEqual(try String(contentsOf: old, encoding: .utf8), "nowy")
        }
    }

    func testSpeedLimitBothWays() async throws {
        let p = try await connected(); defer { Task { await p.disconnect() } }
        let src = try writeLocal("l.bin", bytes: 200_000), back = work.appendingPathComponent("b.bin")
        let up = try await limited { try await p.upload(from: src, to: RemotePath(parsing: "/l.bin"), overwrite: false) { _ in } }
        let down = try await limited { try await p.download(RemotePath(parsing: "/l.bin"), to: back) { _ in } }
        XCTAssertGreaterThan(up, 0.2); XCTAssertGreaterThan(down, 0.2); XCTAssertEqual(try Data(contentsOf: src), try Data(contentsOf: back))
    }
}
