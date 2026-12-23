import XCTest
@testable import OpenCommanderCore

/// Poprawki po przeglądzie całego kodu.
final class FullReviewTests: TempDirTestCase {
    private let id = UUID()
    private func remote(_ path: String) -> URL { RemoteLocation(connectionID: id, path: RemotePath(parsing: path)).url }

    // MARK: Przenoszenie między woluminami

    private func crossMove(_ sources: [URL], to dest: URL, onProgress: @escaping @Sendable (OperationProgress) -> Void = { _ in }) async -> OperationReport {
        await FileOperationEngine(trasher: FakeTrasher(bin: bin), forceCrossVolumeMove: true, allowClone: false, progressInterval: 0)
            .run(FileOperation(kind: .move, sources: sources, destination: dest), progress: onProgress)
    }

    func testCrossVolumeMoveKeepsSourceWhenFileAppearsMeanwhile() async throws {
        let src = try makeDir("src/dane"), dest = try makeDir("cel")
        for i in 0..<20 { try Data(count: 1_000_000).write(to: src.appendingPathComponent("p\(i).bin")) }
        let late = src.appendingPathComponent("a-nowy.txt")
        let r = await crossMove([src], to: dest) { p in
            if p.bytesDone > 5_000_000, !FileManager.default.fileExists(atPath: late.path) { try? Data("ważne".utf8).write(to: late) }
        }
        XCTAssertEqual(try String(contentsOf: late, encoding: .utf8), "ważne")
        XCTAssertTrue(exists(src.appendingPathComponent("p0.bin")), "oryginał zostaje w całości")
        guard case .failed(.sourceNotRemoved)? = r.results.first?.outcome else { return XCTFail("\(r.results)") }
    }

    func testCrossVolumeMoveStillRemovesUnchangedTree() async throws {
        let src = try makeDir("src/dane"), dest = try makeDir("cel")
        try makeFile("src/dane/a.txt", "A"); try makeFile("src/dane/b/c.txt", "C"); try makeDir("src/dane/pusty")
        try FileManager.default.createSymbolicLink(atPath: src.appendingPathComponent("link").path, withDestinationPath: try makeFile("obcy.txt", "X").path)
        let r = await crossMove([src], to: dest)
        XCTAssertEqual(r.completedCount, 1); XCTAssertFalse(exists(src))
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("dane/b/c.txt"), encoding: .utf8), "C")
        XCTAssertTrue(exists(root.appendingPathComponent("obcy.txt")), "cel dowiązania nietknięty")
    }

    func testRemovingOriginalNeverDeletesWhatWasNotInTheSnapshot() throws {
        let src = try makeDir("dane"); try makeFile("dane/a.txt", "A"); try makeFile("dane/b/c.txt", "C")
        let snapshot = try XCTUnwrap(SourceSnapshot.capture(src))
        let late = try makeFile("dane/b/nowy.txt", "N")
        XCTAssertFalse(snapshot.isUnchanged(at: src))
        XCTAssertThrowsError(try snapshot.removeOriginal(at: src))
        XCTAssertTrue(exists(late))
        let one = try makeFile("jeden.txt", "stara"), s = try XCTUnwrap(SourceSnapshot.capture(one))
        try "nowsza treść".write(to: one, atomically: false, encoding: .utf8)
        XCTAssertThrowsError(try s.removeOriginal(at: one)); XCTAssertTrue(exists(one))
    }

    func testPartlyRemovedSourceIsReportedAsSuch() async throws {
        let src = try makeDir("src/dane"), dest = try makeDir("cel"), locked = try makeDir("src/dane/a")
        try makeFile("src/dane/a/stoi.txt", "S"); try makeFile("src/dane/z.txt", "Z")
        let engineReport: OperationReport
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer { for d in [locked, dest.appendingPathComponent("dane/a")] { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path) } }
            engineReport = await crossMove([src], to: dest)
        }
        guard case .failed(.sourcePartlyRemoved(let name, _))? = engineReport.results.first?.outcome else { return XCTFail("\(engineReport.results)") }
        XCTAssertEqual(name, "dane"); XCTAssertFalse(exists(src.appendingPathComponent("z.txt")))
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("dane/z.txt"), encoding: .utf8), "Z")
        XCTAssertEqual(try String(contentsOf: dest.appendingPathComponent("dane/a/stoi.txt"), encoding: .utf8), "S")
        XCTAssertTrue(engineReport.failures[0].1.localizedDescription.contains("częściowo"))
    }

    // MARK: Podpowiedzi ścieżki

    func testHighlightNeverPointsOutsideShorterList() {
        let urls = (0..<5).map { URL(fileURLWithPath: "/x/\($0)", isDirectory: true) }
        var s = SuggestionList(); s.move(1); XCTAssertNil(s.completion)
        s.replace(with: urls); XCTAssertEqual(s.completion, urls[0]); XCTAssertNil(s.chosen)
        for _ in 0..<9 { s.move(1) }; XCTAssertEqual(s.chosen, urls[4])
        s.replace(with: urls); XCTAssertEqual(s.chosen, urls[4], "ta sama lista nie gubi wyboru")
        s.replace(with: [urls[1]]); XCTAssertNil(s.chosen); XCTAssertEqual(s.completion, urls[1])
        s.move(-1); XCTAssertEqual(s.chosen, urls[1])
        s.replace(with: []); XCTAssertNil(s.completion)
    }

    // MARK: Nieudane wycofanie

    private struct OccupyingTrasher: Trashing {
        let source: URL
        func trash(_ url: URL) async throws { try Data("intruz".utf8).write(to: source); throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO)) }
    }

    func testMovedItemThatCannotGoBackGetsVisibleNameAndIsReported() async throws {
        let f = try makeFile("src/x.txt", "ORYGINAŁ"), dest = try makeDir("cel"); try makeFile("cel/x.txt", "stary")
        let j = TempJournal(fileURL: root.appendingPathComponent("j.json"))
        let r = await FileOperationEngine(trasher: OccupyingTrasher(source: f), journal: j)
            .run(FileOperation(kind: .move, sources: [f], destination: dest, conflictPolicy: .replace))
        let kept = root.appendingPathComponent("src/x kopia.txt")
        XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "ORYGINAŁ")
        XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), "intruz")
        XCTAssertTrue(r.failures.first?.1.localizedDescription.contains("x kopia.txt") == true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dest.path), ["x.txt"]); XCTAssertEqual(j.count, 0)
    }

    // MARK: Uprawnienia na serwerze

    private func send(_ p: FakeProvider) async throws -> OperationReport {
        let f = try makeFile("konfig.php", "nowe")
        return await FileOperationEngine(trasher: FakeTrasher(bin: bin), remote: RemoteTransferEngine(providerFor: { _ in p }, trasher: FakeTrasher(bin: bin)))
            .run(FileOperation(kind: .copy, sources: [f], destination: remote("/"), conflictPolicy: .replace))
    }

    func testReplacingServerFileKeepsItsPermissions() async throws {
        let p = FakeProvider(); p.capabilities.setPermissions = true; p.seedFile("/konfig.php", "stare")
        try await p.setPermissions(RemotePath(parsing: "/konfig.php"), mode: 0o600)
        let r = try await send(p)
        XCTAssertEqual(r.completedCount, 1); XCTAssertEqual(p.contents("/konfig.php"), "nowe")
        XCTAssertEqual(p.modes["/konfig.php"], 0o600); XCTAssertEqual(p.tempLeftovers, []); XCTAssertEqual(r.permissionsLost, 0)
    }

    func testLostPermissionsAreReported() async throws {
        let p = FakeProvider(); p.capabilities.setPermissions = true; p.seedFile("/konfig.php", "stare")
        try await p.setPermissions(RemotePath(parsing: "/konfig.php"), mode: 0o600)
        p.capabilities.setPermissions = false
        let r = try await send(p)
        XCTAssertEqual(r.completedCount, 1); XCTAssertEqual(r.permissionsLost, 1); XCTAssertTrue(r.summary.contains("nie zachowano uprawnień"))
    }

    // MARK: Archiwa

    func testArchiveListingShowsPolishNames() async throws {
        let f = try makeFile("zażółć.txt", "x")
        let zip = try await ArchiveTool.compress([f], into: root)
        let names = try await ArchiveTool.list(zip).map { $0.path.precomposedStringWithCanonicalMapping }
        XCTAssertEqual(names, ["zażółć.txt"])
        // Tak samo bez ustawień językowych powłoki (aplikacja uruchomiona z Findera).
        var bare = ArchiveTool.listingEnvironment; for k in ["LANG", "LC_ALL"] { bare[k] = nil }
        let out = try await ArchiveTool.run("/usr/bin/tar", ["-tf", zip.path], environment: bare)
        XCTAssertFalse(out.contains("\\"))
        XCTAssertNil(ArchiveTool.listingEnvironment["LC_ALL"], "LC_ALL przesłoniłoby LC_CTYPE")
    }

    // MARK: Cofnij

    func testUndoCanBeRepeatedOnceAfterObstacleIsGone() throws {
        let a = try makeFile("a.txt", "A"); let b = try FileService.rename(a, to: "b.txt")
        let step = try XCTUnwrap(UndoStep.capture("t", [(a, b)]))
        let blocker = try makeFile("a.txt", "zajęte")
        let first = step.run()
        XCTAssertTrue(first.restored.isEmpty); let retry = try XCTUnwrap(first.retry)
        XCTAssertNil(retry.run().retry, "druga porażka zamyka krok")
        try FileManager.default.removeItem(at: blocker)
        XCTAssertEqual(retry.run().restored, [a]); XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "A")
    }

    func testUndoIsNotRepeatedForReplacedFile() throws {
        let a = try makeFile("a.txt", "A"); let b = try FileService.rename(a, to: "b.txt")
        let step = try XCTUnwrap(UndoStep.capture("t", [(a, b)]))
        try FileManager.default.moveItem(at: b, to: root.appendingPathComponent("c.txt")); try makeFile("b.txt", "inny")
        XCTAssertNil(step.run().retry)
    }
}

@MainActor final class FullReviewQueueTests: TempDirTestCase {
    private let id = UUID()
    private func remote(_ path: String) -> URL { RemoteLocation(connectionID: id, path: RemotePath(parsing: path)).url }
    private func center(_ p: FakeProvider) -> OperationCenter {
        OperationCenter(trasher: FakeTrasher(bin: bin), remote: RemoteTransferEngine(providerFor: { _ in p }, trasher: FakeTrasher(bin: bin)))
    }

    func testChainAcrossLanesKeepsItsOrder() async throws {
        let p = FakeProvider(); p.seedFile("/x.txt", "ZDALNE"); p.transferDelay = 0.2
        let c = center(p); let a = try makeDir("A"), b = try makeDir("B"), d = try makeDir("C")
        c.enqueue(FileOperation(kind: .copy, sources: [remote("/x.txt")], destination: a))
        c.enqueue(FileOperation(kind: .copy, sources: [a.appendingPathComponent("x.txt")], destination: b))
        c.enqueue(FileOperation(kind: .copy, sources: [b.appendingPathComponent("x.txt")], destination: d))
        await c.waitUntilIdle()
        XCTAssertEqual(c.jobs.map(\.state), [.completed, .completed, .completed])
        XCTAssertEqual(try String(contentsOf: d.appendingPathComponent("x.txt"), encoding: .utf8), "ZDALNE")
    }

    func testCancellingQueuedJobIsReported() async throws {
        let p = FakeProvider(); p.seedFile("/a.txt", "A"); p.seedFile("/b.txt", "B"); p.transferDelay = 0.2
        let c = center(p); var done: [OperationCenter.Job] = []; c.onJobFinished = { done.append($0) }
        let d = try makeDir("d")
        c.enqueue(FileOperation(kind: .copy, sources: [remote("/a.txt")], destination: d))
        let second = FileOperation(kind: .copy, sources: [remote("/b.txt")], destination: d)
        c.enqueue(second); c.cancel(second.id)
        XCTAssertEqual(done.map(\.id), [second.id]); XCTAssertEqual(done.first?.state, .cancelled); XCTAssertEqual(done.first?.report?.cancelledCount, 1)
        c.cancel(second.id); await c.waitUntilIdle()
        XCTAssertEqual(done.count, 2, "każde zadanie zgłoszone raz"); XCTAssertEqual(c.jobs[0].state, .completed)
    }

    func testPanelStartsInNearestExistingFolder() async throws {
        let d = try makeDir("jest")
        let p = PanelState(side: .left, location: d.appendingPathComponent("nie ma/głębiej", isDirectory: true)); p.recoversMissingFolder = true
        p.reload(); while p.isLoading { await p.waitUntilIdle() }
        XCTAssertEqual(p.location.path, PathSpelling.standardizedPath(d.path)); XCTAssertNil(p.loadError)
        p.navigate(to: d.appendingPathComponent("też nie ma", isDirectory: true)); await p.waitUntilIdle()
        XCTAssertNotNil(p.loadError, "później brak folderu jest zwykłym błędem"); XCTAssertEqual(p.location.path, PathSpelling.standardizedPath(d.path))
    }
}

@MainActor final class FullReviewConnectionTests: TempDirTestCase {
    private final class Server: @unchecked Sendable { var hosts: [String] = []; var passwords: [String?] = []; var made: [FakeProvider] = [] }
    private final class Refusing: FileProvider, @unchecked Sendable {
        var capabilities: ProviderCapabilities { .init() }
        func connect() async throws { throw NetworkError.authenticationFailed }
        func disconnect() async {}
        func initialPath() async throws -> RemotePath { .root }
        func list(_ p: RemotePath) async throws -> [RemoteEntry] { [] }
        func stat(_ p: RemotePath) async throws -> RemoteEntry? { nil }
        func download(_ p: RemotePath, to l: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {}
        func upload(from l: URL, to p: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {}
        func makeDirectory(_ p: RemotePath) async throws {}
        func rename(_ f: RemotePath, to: RemotePath) async throws {}
        func delete(_ p: RemotePath, isDirectory: Bool) async throws {}
    }
    private let secrets = InMemorySecretStore()
    private let server = Server()

    private func manager() -> ConnectionManager {
        let m = ConnectionManager(profileStore: ProfileStore(defaults: UserDefaults(suiteName: "oc-rf-\(UUID().uuidString)")!), secrets: secrets,
                                  trustedHostsStore: TrustedHostsStore(url: root.appendingPathComponent("hosts.json")))
        let server = server
        m.providerFactory = { p, c in
            server.hosts.append(p.host); server.passwords.append(c.credentials.password)
            if c.credentials.password == "złe" { return Refusing() }
            let f = FakeProvider(); server.made.append(f); return f
        }
        return m
    }
    private var profile: ConnectionProfile { ConnectionProfile(name: "A", proto: .sftp, host: "stary.test", username: "ola") }

    func testEditingAddressEndsTheOldSessionAndForgetsItsPassword() async throws {
        let m = manager(); var p = try m.save(profile), asked = 0, left: [UUID] = []
        m.credentialPrompt = { _, _ in asked += 1; return "hasło\(asked)" }; m.onEndpointChanged = { left.append($0) }
        _ = try await m.provider(for: p.id)
        p.name = "Inna nazwa"; p.colorName = "red"; p = try m.save(p)
        XCTAssertEqual(m.state(p.id), .connected, "zmiana nazwy nie rozłącza"); XCTAssertEqual(left, [])
        p.host = "nowy.test"; p = try m.save(p)
        XCTAssertEqual(m.state(p.id), .disconnected); XCTAssertEqual(left, [p.id])
        _ = try await m.provider(for: p.id)
        XCTAssertEqual(server.hosts, ["stary.test", "nowy.test"])
        XCTAssertEqual(server.passwords, ["hasło1", "hasło2"], "hasło starego serwera nie trafia do nowego")
        for _ in 0..<100 where server.made[0].disconnectCalls == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(server.made[0].disconnectCalls, 1)
    }

    func testRejectedSessionPasswordIsAskedAgain() async throws {
        let m = manager(); let p = try m.save(profile); var answers = ["złe", "dobre"]
        m.credentialPrompt = { _, _ in answers.isEmpty ? nil : answers.removeFirst() }
        do { _ = try await m.connect(p.id); XCTFail() } catch { XCTAssertEqual(error as? NetworkError, .authenticationFailed) }
        _ = try await m.connect(p.id)
        XCTAssertEqual(server.passwords, ["złe", "dobre"]); XCTAssertEqual(m.state(p.id), .connected)
    }

    func testTurningOffRememberRemovesPasswordFromKeychain() async throws {
        let m = manager(); let p = try m.save(profile, password: "tajne")
        XCTAssertEqual(secrets.count, 1)
        let q = try m.save(p, password: "", passphrase: "", rememberPassword: false)
        XCTAssertNil(q.passwordRef); XCTAssertEqual(secrets.count, 0)
        m.credentialPrompt = { _, _ in XCTFail("do rozłączenia hasło jest w pamięci sesji"); return nil }
        _ = try await m.connect(p.id); XCTAssertEqual(server.passwords, ["tajne"])
    }

    func testSharedKeychainPasswordStaysForTheOtherProfile() throws {
        let m = manager(); let p = try m.save(profile, password: "tajne")
        let other = try m.save(ConnectionProfile(name: "B", proto: .sftp, host: "b.test", username: "ola", passwordRef: p.passwordRef))
        _ = try m.save(p, rememberPassword: false)
        XCTAssertEqual(try secrets.secret(for: XCTUnwrap(other.passwordRef)), "tajne")
    }
}
