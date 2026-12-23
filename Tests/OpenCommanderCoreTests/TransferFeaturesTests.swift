import XCTest
@testable import OpenCommanderCore

/// Transfery: dokańczanie folderu, daty z serwera, lista pomijanych, limit prędkości, kopia serwera, porównanie, resztki.
final class TransferFeaturesTests: TempDirTestCase {
    private let id = UUID()
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func engine(_ p: any FileProvider, partials: PartialTransfers? = nil) -> FileOperationEngine {
        FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in p }, partials: partials, trasher: FakeTrasher(bin: bin)))
    }
    private func remote(_ path: String) -> URL { RemoteLocation(connectionID: id, path: RemotePath(parsing: path)).url }
    private func date(_ u: URL) -> Date? { try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date }

    // MARK: Daty z serwera

    func testDownloadedFileKeepsServerDate() async throws {
        let p = FakeProvider(); p.setFile("/a.txt", Data("A".utf8), date: day)
        _ = try? await p.makeDirectory(RemotePath(parsing: "/d")); p.setFile("/d/b.txt", Data("B".utf8), date: day)
        let dest = try makeDir("cel")
        let r = await engine(p).run(FileOperation(kind: .copy, sources: [remote("/a.txt"), remote("/d")], destination: dest))
        XCTAssertEqual(r.completedCount, 2, r.summary)
        XCTAssertEqual(date(dest.appendingPathComponent("a.txt")), day)
        XCTAssertEqual(date(dest.appendingPathComponent("d/b.txt")), day)
    }

    func testUnreliableAndAbsurdDatesAreIgnored() async throws {
        let p = FakeProvider(); p.capabilities.reliableMetadata = false; p.setFile("/a.txt", Data("A".utf8), date: day)
        let dest = try makeDir("cel")
        _ = await engine(p).run(FileOperation(kind: .copy, sources: [remote("/a.txt")], destination: dest))
        XCTAssertNotEqual(date(dest.appendingPathComponent("a.txt")), day, "przybliżona data z LIST nie jest przepisywana")
        let f = try makeFile("x.txt"); let before = date(f)
        RemoteTransferEngine.keepServerDate(Date(timeIntervalSince1970: 0), on: f)
        RemoteTransferEngine.keepServerDate(Date().addingTimeInterval(400 * 86_400), on: f)
        XCTAssertEqual(date(f), before)
    }

    // MARK: Dokończenie folderu

    private func brokenServer() -> (FakeProvider, BreakOnDownload) {
        let p = FakeProvider()
        for (n, t) in [("a.txt", "AAA"), ("b.txt", "BBBBBB"), ("c.txt", "CC")] { p.seedFile("/d/\(n)", t) }
        return (p, BreakOnDownload(base: p, name: "b.txt", error: .connectionLost))
    }

    func testFinishingFolderDownloadsOnlyMissingFilesAndRestoresItsName() async throws {
        let (p, broken) = brokenServer(); let partials = PartialTransfers(url: nil); let dest = try makeDir("cel")
        let op = FileOperation(kind: .copy, sources: [remote("/d")], destination: dest)
        _ = await engine(broken, partials: partials).run(op)
        XCTAssertEqual(names(dest), ["d (niepełne)"])
        XCTAssertTrue(partials.hasPartial(source: remote("/d"), destination: dest))
        XCTAssertNotNil(partials.incompleteFolder(at: dest.appendingPathComponent("d (niepełne)")))
        XCTAssertTrue(partials.expire(now: Date().addingTimeInterval(365 * 86_400)).isEmpty, "folder użytkownika nie wygasa")

        let r = await engine(p, partials: partials).run(op.retrying(op.sources, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertEqual(names(dest), ["d"])
        XCTAssertEqual(names(dest.appendingPathComponent("d")), ["a.txt", "b.txt", "c.txt"])
        XCTAssertEqual(p.logLines.filter { $0 == "download /d/a.txt" }.count, 1, "gotowy plik nie jest pobierany drugi raz")
        XCTAssertTrue(partials.entries.isEmpty)
    }

    func testFinishingNeverTouchesFileOfDifferentSize() async throws {
        let (p, broken) = brokenServer(); let partials = PartialTransfers(url: nil); let dest = try makeDir("cel")
        let op = FileOperation(kind: .copy, sources: [remote("/d")], destination: dest)
        _ = await engine(broken, partials: partials).run(op)
        let mine = try makeFile("cel/d (niepełne)/a.txt", "moja zmiana")
        let r = await engine(p, partials: partials).run(op.retrying(op.sources, resume: true))
        XCTAssertEqual(r.failures.count, 1, "różnica jest zgłaszana")
        XCTAssertEqual(read(mine), "moja zmiana")
        XCTAssertEqual(read(dest.appendingPathComponent("d (niepełne)/b.txt")), "BBBBBB", "brakujący plik i tak dochodzi")
        XCTAssertFalse(partials.entries.isEmpty, "można spróbować jeszcze raz")
    }

    func testRetryWithoutResumeLeavesIncompleteFolderAlone() async throws {
        let (p, broken) = brokenServer(); let partials = PartialTransfers(url: nil); let dest = try makeDir("cel")
        let op = FileOperation(kind: .copy, sources: [remote("/d")], destination: dest)
        _ = await engine(broken, partials: partials).run(op)
        _ = await engine(p, partials: partials).run(op.retrying(op.sources, resume: false))
        XCTAssertEqual(names(dest), ["d", "d (niepełne)"])
    }

    func testCancelWhileFinishingKeepsFolderWithoutTempFiles() async throws {
        let (p, broken) = brokenServer(); let partials = PartialTransfers(url: nil); let dest = try makeDir("cel")
        let op = FileOperation(kind: .copy, sources: [remote("/d")], destination: dest)
        _ = await engine(broken, partials: partials).run(op)
        let r = await engine(BreakOnDownload(base: p, name: "b.txt", error: .cancelled), partials: partials).run(op.retrying(op.sources, resume: true))
        XCTAssertEqual(r.cancelledCount, 1)
        XCTAssertEqual(names(dest.appendingPathComponent("d (niepełne)")).first, "a.txt")
        XCTAssertFalse(names(dest.appendingPathComponent("d (niepełne)")).contains { $0.hasPrefix(".opencommander-tmp-") })
    }

    // MARK: Lista pomijanych

    func testPatterns() {
        let p = NamePatterns("node_modules, *.LOG\ncache/ ; .git")
        XCTAssertTrue(p.matches("node_modules", isDirectory: true)); XCTAssertTrue(p.matches("error.log", isDirectory: false))
        XCTAssertTrue(p.matches("cache", isDirectory: true)); XCTAssertFalse(p.matches("cache", isDirectory: false), "ukośnik = tylko folder")
        XCTAssertFalse(p.matches("gitara", isDirectory: false)); XCTAssertFalse(NamePatterns.none.matches("x", isDirectory: false))
        XCTAssertTrue(NamePatterns(" , \n;").isEmpty)
        XCTAssertTrue(NamePatterns("Żółw*").matches("Żółw.txt".decomposedStringWithCanonicalMapping, isDirectory: false))
    }

    func testExclusionsApplyBothWaysAndAreCounted() async throws {
        try makeFile("proj/a.php"); try makeFile("proj/node_modules/x.js"); try makeFile("proj/lib/debug.log")
        let p = FakeProvider()
        var up = FileOperation(kind: .copy, sources: [root.appendingPathComponent("proj")], destination: remote("/")); up.exclusions = NamePatterns("node_modules,*.log")
        let r = await engine(p).run(up)
        XCTAssertEqual(p.allPaths, ["/", "/proj", "/proj/a.php", "/proj/lib"])
        XCTAssertEqual(r.excludedInside, 2); XCTAssertTrue(r.summary.contains("z listy pomijanych: 2"), r.summary)

        p.seedFile("/proj/lib/e.log", "x"); let dest = try makeDir("cel")
        var down = FileOperation(kind: .copy, sources: [remote("/proj")], destination: dest); down.exclusions = NamePatterns("*.log")
        _ = await engine(p).run(down)
        XCTAssertEqual(names(dest.appendingPathComponent("proj/lib")), [])
    }

    func testExplicitlyChosenSingleItemIsNotExcluded() async throws {
        let one = try makeFile("a.log"), two = try makeFile("b.txt"); let p = FakeProvider()
        var op = FileOperation(kind: .copy, sources: [one], destination: remote("/")); op.exclusions = NamePatterns("*.log")
        _ = await engine(p).run(op)
        XCTAssertNotNil(p.data("/a.log"))
        var many = FileOperation(kind: .copy, sources: [one, two], destination: remote("/")); many.exclusions = NamePatterns("*.log")
        let r = await engine(p).run(many)
        XCTAssertEqual(r.skippedCount, 1)
    }

    // MARK: Limit prędkości

    func testLimiterSpreadsBytesOverTime() {
        let l = TransferLimiter(bytesPerSecond: 1000)
        XCTAssertEqual(l.reserve(250, now: 100), 0, accuracy: 0.001)          // zapas ćwierć sekundy
        XCTAssertEqual(l.reserve(1000, now: 100), 1, accuracy: 0.001)
        XCTAssertEqual(l.reserve(1000, now: 100), 2, accuracy: 0.001, "drugie połączenie dzieli ten sam limit")
        l.bytesPerSecond = nil
        XCTAssertEqual(l.reserve(1_000_000, now: 100), 0)
    }

    // MARK: Kopia serwera

    func testSecondBackupDownloadsOnlyChangesAndKeepsTheFirst() async throws {
        let p = FakeProvider(); _ = try? await p.makeDirectory(RemotePath(parsing: "/www"))
        p.setFile("/www/a.txt", Data("AAA".utf8), date: day); p.setFile("/www/b.txt", Data("BBB".utf8), date: day)
        let folder = try makeDir("kopie")
        var job = ServerBackup(name: "strona", connectionID: id, remotePath: "/www", folder: folder.path)
        let r1 = await engine(p).run(job.operation(at: Date(timeIntervalSince1970: 1_800_000_000)))
        guard case .completed(let first?)? = r1.results.first?.outcome else { return XCTFail(r1.summary) }
        job.lastSnapshot = first.path
        p.setFile("/www/b.txt", Data("bbb".utf8), date: day.addingTimeInterval(60))   // ten sam rozmiar, nowa data
        let r2 = await engine(p).run(job.operation(at: Date(timeIntervalSince1970: 1_800_000_100)))
        guard case .completed(let second?)? = r2.results.first?.outcome else { return XCTFail(r2.summary) }
        XCTAssertNotEqual(first, second); XCTAssertEqual(names(folder).count, 2)
        XCTAssertEqual(read(first.appendingPathComponent("b.txt")), "BBB", "starsza kopia bez zmian")
        XCTAssertEqual(read(second.appendingPathComponent("a.txt")), "AAA"); XCTAssertEqual(read(second.appendingPathComponent("b.txt")), "bbb")
        XCTAssertEqual(p.logLines.filter { $0 == "download /www/a.txt" }.count, 1)
        XCTAssertEqual(p.logLines.filter { $0 == "download /www/b.txt" }.count, 2)
    }

    func testBackupWithoutReliableDatesDownloadsEverything() async throws {
        let p = FakeProvider(); p.seedFile("/www/a.txt", "AAA"); p.capabilities.reliableMetadata = false
        let folder = try makeDir("kopie"); let old = try makeDir("kopie/stara"); try makeFile("kopie/stara/a.txt", "xxx")
        var job = ServerBackup(name: "s/tr:ona", connectionID: id, remotePath: "/www", folder: folder.path); job.lastSnapshot = old.path
        let r = await engine(p).run(job.operation())
        guard case .completed(let u?)? = r.results.first?.outcome else { return XCTFail(r.summary) }
        XCTAssertEqual(read(u.appendingPathComponent("a.txt")), "AAA"); XCTAssertTrue(u.lastPathComponent.hasPrefix("s-tr-ona "))
    }

    // MARK: Porównanie z serwerem

    func testComparisonWithServerSendsOnlyWhatChangedLocally() async throws {
        let p = FakeProvider(); _ = try? await p.makeDirectory(RemotePath(parsing: "/w")); _ = try? await p.makeDirectory(RemotePath(parsing: "/w/sub"))
        func pair(_ n: String, _ l: String, _ s: String, local: TimeInterval) throws {
            let f = try makeFile("w/\(n)", l); try FileManager.default.setAttributes([.modificationDate: day.addingTimeInterval(local)], ofItemAtPath: f.path)
            p.setFile("/w/\(n)", Data(s.utf8), date: day)
        }
        try pair("same.txt", "AAA", "AAA", local: 0)
        try pair("sent.txt", "AAA", "AAA", local: -900)       // wysłany wcześniej: serwer ma późniejszą datę
        try pair("edited.txt", "BBB", "AAA", local: 900)      // ten sam rozmiar, zmieniony tutaj
        try pair("sub/ą #1.txt", "BBBB", "AAA", local: 900)
        try pair("server.txt", "A", "AAA", local: -900)       // zmieniony na serwerze
        try makeFile("w/new.txt"); try makeFile("w/skip.log")
        p.seedFile("/w/only.txt", "x"); p.seedFile("/w/.opencommander-tmp-1", "x")
        let left = root.appendingPathComponent("w", isDirectory: true), right = remote("/w")
        let d = try await FolderComparison.compareWithServer(left: left, right: right, provider: p, exclusions: NamePatterns("*.log"))
        XCTAssertEqual(d.identical, 2); XCTAssertEqual(d.serverLater, 1)
        let plan = try FolderSync.plan(d, mode: .leftToRight)
        XCTAssertEqual(plan.toRight.sorted(), ["edited.txt", "new.txt", "sub/ą #1.txt"])
        XCTAssertEqual(plan.conflicts.map(\.path), ["server.txt"], "nowszej wersji na serwerze nie nadpisujemy")
        for op in FolderSync.operations(for: plan, left: left, right: right) { let r = await engine(p).run(op); XCTAssertTrue(r.failures.isEmpty, r.summary) }
        XCTAssertEqual(p.data("/w/edited.txt"), Data("BBB".utf8)); XCTAssertEqual(p.data("/w/sub/ą #1.txt"), Data("BBBB".utf8))
        XCTAssertNotNil(p.data("/w/only.txt")); XCTAssertEqual(p.data("/w/server.txt"), Data("AAA".utf8))
    }

    func testMirrorNeverDeletesOnServer() {
        var plan = SyncPlan(); plan.trashRight = ["a.txt"]; plan.trashLeft = ["b.txt"]
        XCTAssertTrue(FolderSync.operations(for: plan, left: remote("/x"), right: remote("/y")).isEmpty)
        XCTAssertFalse(FolderSync.serverModes.contains(.mirrorLeft))
    }

    // MARK: Resztki na serwerze

    func testLeftoverScanFindsOnlyOwnTempFiles() async throws {
        let p = FakeProvider(); _ = try? await p.makeDirectory(RemotePath(parsing: "/w"))
        let now = Date()
        p.setFile("/w/.opencommander-tmp-AAA", Data("123".utf8), date: now.addingTimeInterval(-3 * 86_400))
        p.setFile("/w/.opencommander-tmp-NEW", Data("1".utf8), date: now)
        p.setFile("/w/.opencommander-tmp-old-BBB", Data("12".utf8), date: now.addingTimeInterval(-3 * 86_400))
        p.setFile("/w/x.opencommander-tmp-", Data(), date: day); p.seedFile("/top.txt", "x")
        let r = try await RemoteLeftovers.scan(p, root: .root, recursive: true)
        XCTAssertEqual(r.items.count, 3); XCTAssertEqual(r.items.filter(\.isSafeToSuggest).map(\.path.string), ["/w/.opencommander-tmp-AAA"],
                                                        "świeży plik i zapas poprzedniej wersji nie są proponowane")
        let shallow = try await RemoteLeftovers.scan(p, root: .root, recursive: false)
        XCTAssertTrue(shallow.items.isEmpty)
        XCTAssertFalse(p.logLines.contains { $0.hasPrefix("delete") }, "skanowanie niczego nie usuwa")
    }

    // MARK: Uprawnienia na serwerze

    func testServerPermissionsForTreeSkipLinks() async throws {
        let p = FakeProvider(); p.capabilities.setPermissions = true
        p.seedFile("/w/a.php", "x"); p.seedFile("/w/s/b.php", "x"); p.seedSymlink("/w/link", targetIsDir: true)
        let c = PermissionChange(mode: FilePermissions(mode: 0o755), contents: (FilePermissions(mode: 0o644), FilePermissions(mode: 0o755)))
        let r = try await c.apply(to: RemotePath(parsing: "/w"), provider: p)
        XCTAssertEqual(r.changed, 4); XCTAssertEqual(p.modes, ["/w": 0o755, "/w/a.php": 0o644, "/w/s": 0o755, "/w/s/b.php": 0o644])
        p.capabilities.setPermissions = false
        do { _ = try await c.apply(to: RemotePath(parsing: "/w"), provider: p); XCTFail() } catch {}
    }

    // MARK: Otwarte pliki

    func testOpenedFilesSurviveRestartAndMissingCopiesAreDropped() throws {
        let store = RemoteOpenedFileStore(url: root.appendingPathComponent("s/lista.json")); let f = try makeFile("k/a.txt", "abc")
        let stamp = try XCTUnwrap(FileStamp.of(local: f))
        let a = RemoteOpenedFile(id: UUID(), remote: remote("/a.txt"), local: f, localBaseline: stamp, remoteBaseline: nil)
        let gone = RemoteOpenedFile(id: UUID(), remote: remote("/b.txt"), local: root.appendingPathComponent("nie ma"), localBaseline: stamp, remoteBaseline: nil)
        try store.save([a, gone])
        XCTAssertEqual(store.load(), [a])
        try "abcd".write(to: f, atomically: true, encoding: .utf8)
        XCTAssertTrue(try XCTUnwrap(store.load().first).isModifiedLocally(now: FileStamp.of(local: f)), "zmiana sprzed ponownego uruchomienia jest widoczna")
    }
}

/// Dwa tory kolejki.
@MainActor final class OperationLanesTests: TempDirTestCase {
    private let id = UUID()
    private func center(_ p: FakeProvider) -> OperationCenter {
        OperationCenter(trasher: FakeTrasher(bin: bin), remote: RemoteTransferEngine(providerFor: { _ in p }, trasher: FakeTrasher(bin: bin)))
    }
    private func remote(_ path: String) -> URL { RemoteLocation(connectionID: id, path: RemotePath(parsing: path)).url }

    func testLongDownloadDoesNotBlockLocalCopy() async throws {
        let p = FakeProvider(); p.seedFile("/a.txt", "A"); p.transferDelay = 1
        let c = center(p); let f = try makeFile("src/x.txt"); let d1 = try makeDir("d1"), d2 = try makeDir("d2")
        c.enqueue(FileOperation(kind: .copy, sources: [remote("/a.txt")], destination: d1))
        c.enqueue(FileOperation(kind: .copy, sources: [f], destination: d2))
        for _ in 0..<100 where !c.jobs[1].state.isFinished { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(c.jobs[1].state, .completed); XCTAssertEqual(c.jobs[0].state, .running)
        await c.waitUntilIdle()
        XCTAssertEqual(c.jobs[0].state, .completed)
    }

    func testUploadWaitsForLocalCopyOfTheSameFile() async throws {
        let p = FakeProvider(); let c = center(p)
        let f = try makeFile("src/x.txt", "NOWE"); let dest = try makeDir("cel"); try makeFile("cel/x.txt", "STARE")
        c.enqueue(FileOperation(kind: .copy, sources: [f], destination: dest))            // pyta o konflikt
        c.enqueue(FileOperation(kind: .copy, sources: [dest.appendingPathComponent("x.txt")], destination: remote("/")))
        for _ in 0..<200 where c.pendingConflict == nil { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(c.jobs[1].state, .queued, "wysłanie czeka na kopiowanie tego samego pliku")
        c.resolveConflict(ConflictDecision(.replace)); await c.waitUntilIdle()
        XCTAssertEqual(p.data("/x.txt"), Data("NOWE".utf8))
    }

    func testQuestionsFromBothLanesAreAskedOneAfterAnother() async throws {
        let p = FakeProvider(); p.seedFile("/a.txt", "S"); let c = center(p)
        let d1 = try makeDir("d1"), d2 = try makeDir("d2"); try makeFile("d1/a.txt", "L"); try makeFile("d2/x.txt", "L")
        var asked = 0; c.onQuestion = { _, _ in asked += 1 }
        c.enqueue(FileOperation(kind: .copy, sources: [remote("/a.txt")], destination: d1))
        c.enqueue(FileOperation(kind: .copy, sources: [try makeFile("src/x.txt", "N")], destination: d2))
        for _ in 0..<200 where asked < 2 { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(asked, 2)
        let first = try XCTUnwrap(c.pendingConflict)
        c.resolveConflict(ConflictDecision(.keepBoth))
        let second = try XCTUnwrap(c.pendingConflict); XCTAssertNotEqual(first.jobID, second.jobID)
        c.cancel(second.jobID); XCTAssertNil(c.pendingConflict)
        await c.waitUntilIdle()
        XCTAssertEqual(c.jobs.first { $0.id == first.jobID }?.state, .completed)
        XCTAssertEqual(c.jobs.first { $0.id == second.jobID }?.state, .cancelled)
    }

    func testCancelStopsOnlyTheChosenLane() async throws {
        let p = FakeProvider(); p.seedFile("/a.txt", "S"); p.transferDelay = 0.3; let c = center(p)
        let d = try makeDir("d"), e = try makeDir("e"); try makeFile("e/x.txt")
        c.enqueue(FileOperation(kind: .copy, sources: [try makeFile("src/x.txt")], destination: e))   // czeka na decyzję
        c.enqueue(FileOperation(kind: .copy, sources: [remote("/a.txt")], destination: d))
        c.cancel(c.jobs[0].id); await c.waitUntilIdle()
        XCTAssertEqual(c.jobs.map(\.state), [.cancelled, .completed])
        XCTAssertFalse(c.preventsSleep)
    }
}
