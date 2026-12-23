import XCTest
@testable import OpenCommanderCore

/// Testy błędów znalezionych w audycie z 2026-12-23.
final class AuditFixesTests: TempDirTestCase {
    private let id = UUID()

    private func engine(_ p: any FileProvider) -> FileOperationEngine {
        FileOperationEngine(remote: RemoteTransferEngine(providerFor: { _ in p }, trasher: FakeTrasher(bin: bin)))
    }
    private func remote(_ path: String) -> URL { RemoteLocation(connectionID: id, path: RemotePath(parsing: path)).url }

    /// Serwer z folderem `/d`: dwa dobre pliki i jeden, którego nie da się pobrać.
    private func serverWithBrokenFile() -> FakeProvider {
        let p = FakeProvider()
        p.seedFile("/d/a.txt", "AAA"); p.seedFile("/d/z.txt", "ZZZ")
        p.injectedListNames["/d"] = [RemoteEntry(name: "a.txt", kind: .file, size: 3), RemoteEntry(name: "brak.txt", kind: .file, size: 5),
                                     RemoteEntry(name: "z.txt", kind: .file, size: 3)]
        return p
    }

    // MARK: Pobieranie folderu

    func testOneBadFileDoesNotThrowAwayTheWholeDownloadedFolder() async throws {
        let dest = try makeDir("cel")
        let r = await engine(serverWithBrokenFile()).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(r.failures.count, 1, "brak pliku nadal jest zgłaszany jako błąd")
        XCTAssertEqual(names(dest), ["d (niepełne)"], "pobrane pliki zostają pod nazwą, która nie udaje kompletu")
        XCTAssertEqual(names(dest.appendingPathComponent("d (niepełne)")), ["a.txt", "z.txt"])
        XCTAssertTrue(r.failures.first?.1.localizedDescription.contains("d (niepełne)") == true, r.summary)
    }

    func testLostConnectionKeepsFilesAlreadyDownloadedInFolder() async throws {
        let p = FakeProvider()
        p.seedFile("/d/a.txt", "AAA"); p.seedFile("/d/b.txt", "BBBBBB")
        let breaker = BreakOnDownload(base: p, name: "b.txt", error: .connectionLost)
        let dest = try makeDir("cel")
        let r = await engine(breaker).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(r.failures.count, 1)
        XCTAssertEqual(names(dest.appendingPathComponent("d (niepełne)")), ["a.txt"], "urwany plik znika, gotowy zostaje")
    }

    func testFolderDownloadWithNothingFetchedLeavesNothing() async throws {
        let p = FakeProvider(); p.seedFile("/d/b.txt", "BBBBBB")
        let dest = try makeDir("cel")
        _ = await engine(BreakOnDownload(base: p, name: "b.txt", error: .connectionLost)).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(names(dest), [])
    }

    func testNamesDifferingOnlyInCaseAreReportedNotOverwritten() async throws {
        let dest = try makeDir("cel")
        guard try dest.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames != true else { throw XCTSkip("wolumin rozróżnia wielkość liter") }
        let p = FakeProvider(); p.seedFile("/d/README", "duże"); p.seedFile("/d/readme", "małe")
        let r = await engine(p).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(r.failures.count, 1, "utrata jednego z plików nie może być cicha")
        XCTAssertEqual(names(dest.appendingPathComponent("d (niepełne)")).count, 1)
    }

    func testForbiddenSubfolderDoesNotBlockTheRest() async throws {
        let p = FakeProvider(); p.seedFile("/d/a.txt", "AAA")
        p.injectedListNames["/d"] = [RemoteEntry(name: "a.txt", kind: .file, size: 3), RemoteEntry(name: "tajne", kind: .directory)]
        let dest = try makeDir("cel")
        let r = await engine(p).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(r.failures.count, 1)
        XCTAssertEqual(read(dest.appendingPathComponent("d (niepełne)/a.txt")), "AAA")
    }

    func testFullDiskStopsFolderDownloadAtOnceAndFreesSpace() async throws {
        let p = FakeProvider()
        for n in ["a", "b", "c", "d"] { p.seedFile("/d/\(n).txt", "XXX") }
        let breaker = BreakOnDownload(base: p, name: "b.txt", error: .noSpace)
        let dest = try makeDir("cel")
        let r = await engine(breaker).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertEqual(r.failures.count, 1)
        XCTAssertEqual(p.logLines.filter { $0.hasPrefix("download") }.count, 1, "po braku miejsca nie próbujemy kolejnych plików")
        XCTAssertEqual(names(dest), [], "przy pełnym dysku niedokończony folder jest sprzątany")
    }

    func testFlagSetLaterOnTemporaryTreeIsClearedAfterDownload() async throws {
        let p = FakeProvider()
        for n in ["a.txt", "pod/b.txt", "pod/głębiej/c.txt"] { p.seedFile("/d/\(n)", "XXX") }
        let dest = try makeDir("cel")
        let r = await engine(HideTreeOnDownload(base: p, dest: dest)).run(FileOperation(kind: .copy, sources: [remote("/d")], destination: dest))
        XCTAssertTrue(r.failures.isEmpty, r.summary)
        for rel in ["d", "d/a.txt", "d/pod", "d/pod/b.txt", "d/pod/głębiej", "d/pod/głębiej/c.txt"] {
            XCTAssertFalse(HiddenFlag.isSet(at: dest.appendingPathComponent(rel)), "\(rel) został ukryty")
        }
    }

    // MARK: Dwie uruchomione kopie aplikacji

    func testSecondInstanceDoesNotRemoveFilesOfRunningOne() throws {
        let support = try makeDir("support"), dest = try makeDir("cel")
        let first = TempJournal.exclusive(in: support)
        let tmp = dest.appendingPathComponent(TempJournal.tempPrefix + "w-toku")
        try "pobierane".write(to: tmp, atomically: true, encoding: .utf8)
        first.register(.init(tmp: tmp.path, kind: .copy))
        let second = TempJournal.exclusive(in: support)
        XCTAssertTrue(second.sweep().isEmpty)
        XCTAssertTrue(exists(tmp), "druga kopia aplikacji usunęła trwające pobieranie pierwszej")
        second.register(.init(tmp: "/x/\(TempJournal.tempPrefix)y", kind: .copy))
        XCTAssertEqual(first.count, 1)
        withExtendedLifetime(first) {}
    }

    func testJournalOfCrashedInstanceIsSweptByNextOne() throws {
        let support = try makeDir("support"), dest = try makeDir("cel")
        let tmpA = dest.appendingPathComponent(TempJournal.tempPrefix + "a"), tmpB = dest.appendingPathComponent(TempJournal.tempPrefix + "b")
        for t in [tmpA, tmpB] { try "x".write(to: t, atomically: true, encoding: .utf8) }
        do {
            let a = TempJournal.exclusive(in: support), b = TempJournal.exclusive(in: support)
            a.register(.init(tmp: tmpA.path, kind: .copy)); b.register(.init(tmp: tmpB.path, kind: .copy))
        }   // obie „awarie”: blokady znikają razem z obiektami
        XCTAssertEqual(TempJournal.exclusive(in: support).sweep().removed, 2, "sprzątane są też dzienniki dodatkowych kopii")
        XCTAssertFalse(exists(tmpA)); XCTAssertFalse(exists(tmpB))
    }

    // MARK: Pamięć

    func testHashingLargeFileDoesNotKeepItInMemory() throws {
        let big = root.appendingPathComponent("duży.bin")
        FileManager.default.createFile(atPath: big.path, contents: nil)
        let h = try FileHandle(forWritingTo: big); try h.truncate(atOffset: 400 << 20); try h.close()
        let before = Self.residentMB()
        try DispatchQueue(label: "hash").sync { _ = try DuplicateFinder.hash(big) }
        XCTAssertLessThan(Self.residentMB() - before, 100, "skrót 400 MB nie może trzymać pliku w pamięci")
    }

    static func residentMB() -> Int {
        var i = mach_task_basic_info(); var c = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &c) } }
        return Int(i.resident_size) >> 20
    }

    // MARK: Odsyłanie na serwer

    func testEditMadeDuringSendBackStaysMarkedAsUnsent() {
        let t = Date()
        var f = RemoteOpenedFile(id: UUID(), remote: remote("/a.txt"), local: root.appendingPathComponent("a.txt"),
                                 localBaseline: FileStamp(size: 1, modified: t), remoteBaseline: nil)
        let sent = FileStamp(size: 2, modified: t.addingTimeInterval(10)), later = FileStamp(size: 3, modified: t.addingTimeInterval(20))
        f.markSent(stampBeforeSending: sent, remote: nil)
        XCTAssertFalse(f.isModifiedLocally(now: sent))
        XCTAssertTrue(f.isModifiedLocally(now: later), "zapis w trakcie wysyłania nie dotarł na serwer")
    }

    // MARK: Usypianie

    @MainActor func testRunningJobKeepsMacAwakeOnlyWhileWorking() async throws {
        let f = try makeFile("a.txt", "x"), dest = try makeDir("cel")
        let center = OperationCenter(engine: FileOperationEngine(trasher: FakeTrasher(bin: bin)))
        XCTAssertFalse(center.preventsSleep)
        center.enqueue(FileOperation(kind: .copy, sources: [f], destination: dest))
        XCTAssertTrue(center.preventsSleep)
        await center.waitUntilIdle()
        XCTAssertFalse(center.preventsSleep)
    }
}

/// Zgłasza błąd przy pobieraniu wskazanego pliku.
private final class BreakOnDownload: FileProvider, @unchecked Sendable {
    let base: FakeProvider, name: String, error: NetworkError
    init(base: FakeProvider, name: String, error: NetworkError) { self.base = base; self.name = name; self.error = error }
    var capabilities: ProviderCapabilities { base.capabilities }
    func connect() async throws {}
    func disconnect() async {}
    func initialPath() async throws -> RemotePath { .root }
    func list(_ p: RemotePath) async throws -> [RemoteEntry] { try await base.list(p) }
    func stat(_ p: RemotePath) async throws -> RemoteEntry? { try await base.stat(p) }
    func download(_ p: RemotePath, to l: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        if p.lastComponent == name { try Data("X".utf8).write(to: l); throw error }
        try await base.download(p, to: l, progress: progress)
    }
    func upload(from l: URL, to p: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func makeDirectory(_ p: RemotePath) async throws {}
    func rename(_ a: RemotePath, to b: RemotePath) async throws {}
    func delete(_ p: RemotePath, isDirectory: Bool) async throws {}
}

/// Udaje usługę systemową, która co jakiś czas oznacza CAŁE dotychczasowe drzewo jako ukryte (nie tylko nowy plik).
private final class HideTreeOnDownload: FileProvider, @unchecked Sendable {
    let base: FakeProvider, dest: URL
    init(base: FakeProvider, dest: URL) { self.base = base; self.dest = dest }
    var capabilities: ProviderCapabilities { base.capabilities }
    func connect() async throws {}
    func disconnect() async {}
    func initialPath() async throws -> RemotePath { .root }
    func list(_ p: RemotePath) async throws -> [RemoteEntry] { try await base.list(p) }
    func stat(_ p: RemotePath) async throws -> RemoteEntry? { try await base.stat(p) }
    func download(_ p: RemotePath, to l: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await base.download(p, to: l, progress: progress)
        for rel in (try? FileManager.default.subpathsOfDirectory(atPath: dest.path)) ?? [] { chflags(dest.path + "/" + rel, UInt32(UF_HIDDEN)) }
    }
    func upload(from l: URL, to p: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func makeDirectory(_ p: RemotePath) async throws {}
    func rename(_ a: RemotePath, to b: RemotePath) async throws {}
    func delete(_ p: RemotePath, isDirectory: Bool) async throws {}
}
