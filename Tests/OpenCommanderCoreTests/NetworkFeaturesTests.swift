import Foundation
import Testing
import XCTest
@testable import OpenCommanderCore

// MARK: - known_hosts

@Suite struct KnownHostsTests {
    /// Klucz testowy wygenerowany na potrzeby testu; odcisk podał `ssh-keygen -lf`.
    static let ed = "AAAAC3NzaC1lZDI1NTE5AAAAIF7ePAxM8vRxA1VBfFmCdfgGKn0cH9PyTJmc157ku2Qb"
    static let edFingerprint = "SHA256:8rXpHQuuXFESCpVcd3dnuz4RAv4pRSiFu0KJ/oX6LNE"

    static func blob(_ type: String, payload: Int = 40) -> String {
        var d = Data()
        let t = Data(type.utf8)
        d.append(contentsOf: withUnsafeBytes(of: UInt32(t.count).bigEndian, Array.init)); d.append(t)
        d.append(Data((0..<payload).map { UInt8($0) }))
        return d.base64EncodedString()
    }

    @Test func fingerprintMatchesOpenSSH() {
        let r = KnownHosts.parse("serwer.example ssh-ed25519 \(Self.ed) komentarz")
        #expect(r.keys == [HostKeyInfo(host: "serwer.example", port: 22, keyType: "ssh-ed25519", fingerprint: Self.edFingerprint)])
        #expect(r.skipped.isEmpty)
    }

    @Test func parsesPortsListsAndSkipsWhatItCannotTrust() {
        let text = """
        # komentarz

        a.example,10.0.0.5 ssh-ed25519 \(Self.ed)
        [b.example]:2222 ecdsa-sha2-nistp256 \(Self.blob("ecdsa-sha2-nistp256"))
        |1|abc=|def= ssh-ed25519 \(Self.ed)
        @revoked c.example ssh-ed25519 \(Self.ed)
        @cert-authority *.example ssh-ed25519 \(Self.ed)
        *.wild.example ssh-ed25519 \(Self.ed)
        d.example ssh-dss \(Self.blob("ssh-dss"))
        e.example ssh-rsa !!!niebase64
        f.example ssh-rsa \(Self.blob("ssh-ed25519"))
        g.example ssh-ed25519
        """
        let r = KnownHosts.parse(text)
        #expect(r.keys.map { "\($0.host):\($0.port) \($0.keyType)" } == ["a.example:22 ssh-ed25519", "10.0.0.5:22 ssh-ed25519", "b.example:2222 ecdsa-sha2-nistp256"])
        #expect(r.skipped.map(\.line) == [5, 6, 7, 8, 9, 10, 11, 12])
        #expect(r.skipped.first { $0.line == 5 }?.reason.contains("zahaszowana") == true)
        #expect(r.skipped.first { $0.line == 6 }?.reason.contains("unieważniony") == true)
        #expect(r.skipped.first { $0.line == 11 }?.reason.contains("uszkodzony") == true, "typ w bloku musi się zgadzać z typem w wierszu")
    }

    @Test func importAddsOnlyNewKeysAndNeverReplacesADifferentOne() {
        var hosts = TrustedHosts()
        let a = HostKeyInfo(host: "a.example", port: 22, keyType: "ssh-ed25519", fingerprint: "SHA256:AAA")
        _ = hosts.trust(a)
        let same = a
        let other = HostKeyInfo(host: "a.example", port: 22, keyType: "ssh-ed25519", fingerprint: "SHA256:ZLY")
        let rsa = HostKeyInfo(host: "a.example", port: 22, keyType: "ssh-rsa", fingerprint: "SHA256:RSA")
        let fresh = HostKeyInfo(host: "b.example", port: 2222, keyType: "ssh-ed25519", fingerprint: "SHA256:BBB")
        #expect(hosts.importStatus(of: same) == .alreadyTrusted)
        #expect(hosts.importStatus(of: other) == .conflict(existing: "SHA256:AAA"))
        #expect(hosts.importStatus(of: rsa) == .new)
        #expect(hosts.importKeys([same, other, rsa, fresh]) == 2)
        #expect(hosts.verdict(for: a) == .trusted)
        #expect(hosts.verdict(for: rsa) == .trusted, "host może mieć klucze kilku typów, jak w known_hosts")
        #expect(hosts.verdict(for: other) == .changed(expected: "SHA256:AAA"), "import nie podmienia klucza")
        #expect(hosts.verdict(for: fresh) == .trusted)
    }
}

// MARK: - Rejestr przerwanych transferów

@Suite struct PartialTransfersTests {
    @Test func overlapWindow() {
        #expect(PartialTransfers.overlap(partLength: 0, total: 10) == nil)
        #expect(PartialTransfers.overlap(partLength: 10, total: 10) == nil, "pełna długość to nie wznowienie")
        #expect(PartialTransfers.overlap(partLength: 20, total: 100)! == (0, 20))
        #expect(PartialTransfers.overlap(partLength: 200_000, total: 300_000)! == (200_000 - 65_536, 65_536))
    }

    @Test func sourceUnchangedComparesSizeAndDate() {
        let d = Date(timeIntervalSinceReferenceDate: 1000.123456)
        let e = PartialTransfers.Entry(direction: .download, connectionID: UUID(), remote: "/a", local: "/tmp", part: "/tmp/p", size: 10, modified: d)
        #expect(e.sourceUnchanged(size: 10, modified: d))
        #expect(!e.sourceUnchanged(size: 11, modified: d))
        #expect(!e.sourceUnchanged(size: 10, modified: d.addingTimeInterval(1)))
        #expect(!e.sourceUnchanged(size: 10, modified: nil))
    }

    @Test func persistsFindsAndExpires() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("oc-partials-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let id = UUID()
        let store = PartialTransfers(url: url)
        let old = PartialTransfers.Entry(direction: .upload, connectionID: id, remote: "/in", local: "/tmp/a.bin", part: "/in/.opencommander-tmp-x",
                                         size: 5, modified: nil, createdAt: Date().addingTimeInterval(-8 * 24 * 3600))
        let new = PartialTransfers.Entry(direction: .download, connectionID: id, remote: "/x.bin", local: "/tmp/dl", part: "/tmp/dl/.opencommander-tmp-y",
                                         size: 9, modified: Date(timeIntervalSinceReferenceDate: 5))
        store.add(old); store.add(new)
        let reloaded = PartialTransfers(url: url)
        #expect(reloaded.entries.count == 2)
        #expect(reloaded.find(.download, connectionID: id, remote: "/x.bin", local: "/tmp/dl")?.part == new.part)
        #expect(reloaded.hasPartial(source: RemoteLocation(connectionID: id, path: RemotePath(parsing: "/x.bin")).url,
                                    destination: URL(fileURLWithPath: "/tmp/dl", isDirectory: true)))
        #expect(reloaded.hasPartial(source: URL(fileURLWithPath: "/tmp/a.bin", isDirectory: false),
                                    destination: RemoteLocation(connectionID: id, path: RemotePath(parsing: "/in")).url))
        #expect(reloaded.expire().map(\.part) == [old.part])
        #expect(PartialTransfers(url: url).entries.map(\.part) == [new.part])
        reloaded.remove(new.id)
        #expect(PartialTransfers(url: url).entries.isEmpty)
    }
}

// MARK: - Wznawianie i równoległość w silniku

final class ResumeAndParallelTests: TempDirTestCase {
    var provider: FakeProvider!
    var partials: PartialTransfers!
    let connID = UUID()

    override func setUpWithError() throws {
        try super.setUpWithError()
        provider = FakeProvider()
        provider.capabilities.resume = true
        provider.capabilities.resumeUpload = true
        partials = PartialTransfers(url: nil)
    }

    private func engine(parallel: Int = 1, workers: (@Sendable (UUID) async throws -> any FileProvider)? = nil) -> FileOperationEngine {
        let p = provider!
        let remote = RemoteTransferEngine(providerFor: { _ in p }, workerProviderFor: workers, parallelism: { parallel },
                                          partials: partials, trasher: FakeTrasher(bin: bin))
        return FileOperationEngine(trasher: FakeTrasher(bin: bin), remote: remote)
    }

    private func remoteURL(_ path: String) -> URL { RemoteLocation(connectionID: connID, path: RemotePath(parsing: path)).url }

    static func pattern(_ n: Int, seed: UInt8 = 7) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(seed)) }) }

    private func leftovers(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(".opencommander-tmp-") }
    }

    private func interruptedDownload(_ dest: URL, size: Int = 300_000, cut: Int = 100_000) async throws {
        provider.setFile("/duzy.bin", Self.pattern(size), date: Date(timeIntervalSinceReferenceDate: 1000))
        provider.failDownloadAfterBytes = cut
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest))
        XCTAssertEqual(r.failures.count, 1, r.summary)
        XCTAssertTrue(r.failures[0].1.localizedDescription.contains("Wznów"), r.failures[0].1.localizedDescription)
        XCTAssertFalse(exists(dest.appendingPathComponent("duzy.bin")), "przerwane pobranie nie wygląda jak kompletny plik")
        XCTAssertEqual(leftovers(dest).count, 1, "część zostaje do wznowienia")
        XCTAssertEqual(partials.entries.count, 1)
    }

    func testInterruptedDownloadResumesOnlyWhenAskedAndAfterVerification() async throws {
        let dest = try makeDir("pobrane")
        try await interruptedDownload(dest)
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertTrue(provider.logLines.contains("download-append /duzy.bin from 100000"), "\(provider.logLines)")
        XCTAssertTrue(provider.logLines.contains { $0.hasPrefix("read /duzy.bin 34464+65536") }, "zakładka sprawdzona przed wznowieniem")
        XCTAssertEqual(try Data(contentsOf: dest.appendingPathComponent("duzy.bin")), Self.pattern(300_000))
        XCTAssertTrue(leftovers(dest).isEmpty)
        XCTAssertTrue(partials.entries.isEmpty)
    }

    /// Pobieranie poznaje rozmiar od serwera — bez tego pasek postępu, prędkość i czas do końca nie miały danych.
    func testDownloadReportsTotalBytesOnceKnown() async throws {
        let dest = try makeDir("pobrane")
        provider.setFile("/duzy.bin", Self.pattern(300_000), date: Date())
        provider.seedDir("/f")
        provider.setFile("/f/a.bin", Self.pattern(1_000), date: Date())
        provider.setFile("/f/b.bin", Self.pattern(2_000), date: Date())
        func lastTotal(_ sources: [String]) async -> Int64? {
            let box = TotalBox()
            _ = await engine().run(FileOperation(kind: .copy, sources: sources.map(remoteURL), destination: dest),
                                   progress: { box.set($0.totalBytes) })
            return box.value
        }
        let file = await lastTotal(["/duzy.bin"])
        XCTAssertEqual(file, 300_000)
        let folder = await lastTotal(["/f"])
        XCTAssertEqual(folder, 3_000)
        let several = await lastTotal(["/f/a.bin", "/f/b.bin"])
        XCTAssertNil(several, "przy kilku elementach całość nie jest znana z góry — nie zgadujemy")
    }

    private final class TotalBox: @unchecked Sendable {
        private let lock = NSLock(); private var v: Int64?
        func set(_ x: Int64?) { lock.withLock { v = x } }
        var value: Int64? { lock.withLock { v } }
    }

    func testInterruptionIsReportedSoTheSessionReconnectsOnRetry() async throws {
        let dest = try makeDir("pobrane")
        provider.setFile("/duzy.bin", Self.pattern(300_000), date: Date())
        provider.failDownloadAfterBytes = 50_000
        let noted = WorkerLog()
        let p = provider!
        let remote = RemoteTransferEngine(providerFor: { _ in p }, partials: partials,
                                          onInterruption: { _ in _ = noted.make(p) }, trasher: FakeTrasher(bin: bin))
        let r = await FileOperationEngine(trasher: FakeTrasher(bin: bin), remote: remote)
            .run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest))
        XCTAssertEqual(r.failures.count, 1)
        XCTAssertEqual(noted.created, 1, "zerwanie zgłoszone raz")
    }

    func testWithoutResumeTheLeftoverIsRemovedAndTheFileStartsOver() async throws {
        let dest = try makeDir("pobrane")
        try await interruptedDownload(dest)
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertFalse(provider.logLines.contains { $0.hasPrefix("download-append") }, "bez prośby użytkownika nie wznawiamy")
        XCTAssertEqual(try Data(contentsOf: dest.appendingPathComponent("duzy.bin")), Self.pattern(300_000))
        XCTAssertTrue(leftovers(dest).isEmpty, "pozostałość posprzątana")
        XCTAssertTrue(partials.entries.isEmpty)
    }

    func testCorruptedPartialIsNotResumed() async throws {
        let dest = try makeDir("pobrane")
        try await interruptedDownload(dest)
        let part = dest.appendingPathComponent(leftovers(dest)[0])
        let h = try FileHandle(forWritingTo: part); try h.seek(toOffset: 99_000); try h.write(contentsOf: Data(repeating: 0xFF, count: 500)); try h.close()
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertFalse(provider.logLines.contains { $0.hasPrefix("download-append") }, "niezgodna zakładka = od początku")
        XCTAssertEqual(try Data(contentsOf: dest.appendingPathComponent("duzy.bin")), Self.pattern(300_000))
        XCTAssertTrue(leftovers(dest).isEmpty)
    }

    func testChangedSourceOnServerIsNotResumed() async throws {
        let dest = try makeDir("pobrane")
        try await interruptedDownload(dest)
        // Ten sam rozmiar i ten sam początek, ale nowsza wersja — zakładka by się zgodziła, data już nie.
        var changed = Self.pattern(300_000); changed[250_000] ^= 0xFF
        provider.setFile("/duzy.bin", changed, date: Date(timeIntervalSinceReferenceDate: 2000))
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest, resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertFalse(provider.logLines.contains { $0.hasPrefix("download-append") })
        XCTAssertEqual(try Data(contentsOf: dest.appendingPathComponent("duzy.bin")), changed)
    }

    func testCancelledDownloadKeepsNoPartial() async throws {
        let dest = try makeDir("pobrane")
        provider.setFile("/duzy.bin", Self.pattern(10_000), date: Date())
        provider.transferDelay = 2
        let e = engine()
        let task = Task { await e.run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest)) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        let r = await task.value
        XCTAssertEqual(r.cancelledCount, 1, r.summary)
        XCTAssertTrue(partials.entries.isEmpty, "anulowanie przez użytkownika nie zostawia części")
        XCTAssertTrue(leftovers(dest).isEmpty)
    }

    func testDataErrorKeepsNoPartial() async throws {
        let dest = try makeDir("pobrane")
        provider.setFile("/duzy.bin", Self.pattern(10_000), date: Date())
        provider.corruptDownloads = true      // o bajt za mało, bez zerwania połączenia — to błąd danych, nie przerwa
        let r = await engine().run(FileOperation(kind: .copy, sources: [remoteURL("/duzy.bin")], destination: dest))
        XCTAssertEqual(r.failures.count, 1, r.summary)
        XCTAssertTrue(partials.entries.isEmpty, "część zostaje tylko po zerwaniu połączenia")
        XCTAssertTrue(leftovers(dest).isEmpty)
    }

    func testCancelledUploadKeepsNoPartial() async throws {
        let src = root.appendingPathComponent("wysylka.bin")
        try Self.pattern(10_000).write(to: src)
        provider.seedDir("/in")
        provider.uploadDelay = 2
        let e = engine()
        let task = Task { await e.run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in"))) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        let r = await task.value
        XCTAssertEqual(r.cancelledCount, 1, r.summary)
        XCTAssertTrue(partials.entries.isEmpty, "anulowanie przez użytkownika nie zostawia części")
        XCTAssertTrue(provider.tempLeftovers.isEmpty)
    }

    func testInterruptedUploadResumesFromServerPartAfterVerification() async throws {
        let src = root.appendingPathComponent("wysylka.bin")
        try Self.pattern(300_000, seed: 3).write(to: src)
        provider.seedDir("/in")
        provider.failUploadAfterBytes = 120_000
        var r = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in")))
        XCTAssertEqual(r.failures.count, 1, r.summary)
        XCTAssertTrue(r.failures[0].1.localizedDescription.contains("Wznów"))
        XCTAssertFalse(provider.has("/in/wysylka.bin"))
        XCTAssertEqual(provider.tempLeftovers.count, 1, "część zostaje na serwerze do wznowienia")
        let tmp = provider.tempLeftovers[0]
        provider.failUploadAfterBytes = nil
        r = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in"), resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertTrue(provider.logLines.contains("upload-append \(tmp) from 120000"), "\(provider.logLines)")
        XCTAssertEqual(provider.data("/in/wysylka.bin"), Self.pattern(300_000, seed: 3))
        XCTAssertTrue(provider.tempLeftovers.isEmpty)
        XCTAssertTrue(exists(src), "lokalne źródło zostaje")
    }

    func testTamperedServerPartIsNotResumedAndIsCleanedUp() async throws {
        let src = root.appendingPathComponent("wysylka.bin")
        try Self.pattern(300_000, seed: 3).write(to: src)
        provider.seedDir("/in")
        provider.failUploadAfterBytes = 120_000
        _ = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in")))
        let tmp = provider.tempLeftovers[0]
        var bad = provider.data(tmp)!; bad[119_000] ^= 0xFF
        provider.setFile(tmp, bad, date: Date())
        provider.failUploadAfterBytes = nil
        let r = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in"), resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertFalse(provider.logLines.contains { $0.hasPrefix("upload-append") })
        XCTAssertEqual(provider.data("/in/wysylka.bin"), Self.pattern(300_000, seed: 3))
        XCTAssertTrue(provider.tempLeftovers.isEmpty, "stara część posprzątana: \(provider.tempLeftovers)")
    }

    func testChangedLocalSourceIsNotResumed() async throws {
        let src = root.appendingPathComponent("wysylka.bin")
        try Self.pattern(300_000, seed: 3).write(to: src)
        provider.seedDir("/in")
        provider.failUploadAfterBytes = 120_000
        _ = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in")))
        provider.failUploadAfterBytes = nil
        var changed = Self.pattern(300_000, seed: 3); changed[200_000] ^= 0xFF
        try changed.write(to: src)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: src.path)
        let r = await engine().run(FileOperation(kind: .copy, sources: [src], destination: remoteURL("/in"), resume: true))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertFalse(provider.logLines.contains { $0.hasPrefix("upload-append") })
        XCTAssertEqual(provider.data("/in/wysylka.bin"), changed)
    }

    // MARK: Równoległość

    func testFolderFilesGoInParallelOverOneConnectionThatSupportsIt() async throws {
        provider.capabilities.concurrentTransfers = true
        provider.transferDelay = 0.15
        provider.seedDir("/f")
        for i in 0..<8 { provider.setFile("/f/p\(i).txt", Data("plik \(i)".utf8), date: Date()) }
        let dest = try makeDir("pobrane")
        let r = await engine(parallel: 3).run(FileOperation(kind: .copy, sources: [remoteURL("/f")], destination: dest))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertEqual(provider.maxInFlight, 3)
        for i in 0..<8 { XCTAssertEqual(read(dest.appendingPathComponent("f/p\(i).txt")), "plik \(i)") }
        XCTAssertTrue(leftovers(dest).isEmpty)
    }

    func testParallelUploadUsesSeparateWorkerConnectionsAndClosesThem() async throws {
        provider.transferDelay = 0.15
        let dir = try makeDir("lok/f")
        for i in 0..<6 { try makeFile("lok/f/p\(i).txt", "plik \(i)") }
        provider.seedDir("/in")
        let made = WorkerLog()
        let base = provider!
        let r = await engine(parallel: 3, workers: { _ in made.make(base) }).run(
            FileOperation(kind: .copy, sources: [dir], destination: remoteURL("/in")))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        XCTAssertEqual(made.created, 2, "dwa dodatkowe połączenia")
        XCTAssertEqual(made.disconnected, 2, "dodatkowe połączenia są zamykane")
        XCTAssertGreaterThan(provider.maxInFlight, 1)
        for i in 0..<6 { XCTAssertEqual(provider.contents("/in/f/p\(i).txt"), "plik \(i)") }
        XCTAssertTrue(provider.tempLeftovers.isEmpty)
    }

    func testWorkerConnectionFailureFallsBackToFewerConnections() async throws {
        provider.seedDir("/f")
        for i in 0..<4 { provider.setFile("/f/p\(i).txt", Data("x\(i)".utf8), date: Date()) }
        let dest = try makeDir("pobrane")
        let r = await engine(parallel: 4, workers: { _ in throw NetworkError.connectionFailed("limit połączeń") })
            .run(FileOperation(kind: .copy, sources: [remoteURL("/f")], destination: dest))
        XCTAssertEqual(r.completedCount, 1, r.summary)
        for i in 0..<4 { XCTAssertEqual(read(dest.appendingPathComponent("f/p\(i).txt")), "x\(i)") }
    }
}

/// Dodatkowe „połączenie” do testów równoległości: przekazuje do wspólnego serwera w pamięci i liczy zamknięcia.
final class WorkerLog: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var created = 0
    private var closed = 0
    var disconnected: Int { lock.withLock { closed } }
    func make(_ base: FakeProvider) -> any FileProvider { lock.withLock { created += 1 }; return Worker(base: base, log: self) }
    fileprivate func noteClosed() { lock.withLock { closed += 1 } }

    private final class Worker: FileProvider, @unchecked Sendable {
        let base: FakeProvider; let log: WorkerLog
        init(base: FakeProvider, log: WorkerLog) { self.base = base; self.log = log }
        var capabilities: ProviderCapabilities { base.capabilities }
        func connect() async throws {}
        func disconnect() async { log.noteClosed() }
        func initialPath() async throws -> RemotePath { .root }
        func list(_ p: RemotePath) async throws -> [RemoteEntry] { try await base.list(p) }
        func stat(_ p: RemotePath) async throws -> RemoteEntry? { try await base.stat(p) }
        func download(_ p: RemotePath, to l: URL, progress: @escaping @Sendable (Int64) -> Void) async throws { try await base.download(p, to: l, progress: progress) }
        func upload(from l: URL, to p: RemotePath, overwrite: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {
            try await base.upload(from: l, to: p, overwrite: overwrite, progress: progress)
        }
        func makeDirectory(_ p: RemotePath) async throws { try await base.makeDirectory(p) }
        func rename(_ a: RemotePath, to b: RemotePath) async throws { try await base.rename(a, to: b) }
        func delete(_ p: RemotePath, isDirectory: Bool) async throws { try await base.delete(p, isDirectory: isDirectory) }
    }
}

// MARK: - Pliki otwarte z serwera

@Suite struct RemoteOpenedFileTests {
    let date = Date(timeIntervalSinceReferenceDate: 10_000)
    func file() -> RemoteOpenedFile {
        let id = UUID()
        return RemoteOpenedFile(id: id, remote: RemoteLocation(connectionID: UUID(), path: RemotePath(parsing: "/dok/notatka.txt")).url,
                                local: URL(fileURLWithPath: "/tmp/x/notatka.txt", isDirectory: false),
                                localBaseline: FileStamp(size: 10, modified: date), remoteBaseline: FileStamp(size: 10, modified: date))
    }

    @Test func localChangeIsSizeOrDate() {
        let f = file()
        #expect(!f.isModifiedLocally(now: FileStamp(size: 10, modified: date.addingTimeInterval(0.4))))
        #expect(f.isModifiedLocally(now: FileStamp(size: 11, modified: date)))
        #expect(f.isModifiedLocally(now: FileStamp(size: 10, modified: date.addingTimeInterval(5))))
        #expect(!f.isModifiedLocally(now: nil), "zniknięta kopia nie jest „zmieniona”")
    }

    @Test func serverChangeIncludesDeletion() {
        let f = file()
        #expect(!f.serverChanged(now: RemoteEntry(name: "notatka.txt", kind: .file, size: 10, modified: date)))
        #expect(f.serverChanged(now: RemoteEntry(name: "notatka.txt", kind: .file, size: 12, modified: date)))
        #expect(f.serverChanged(now: RemoteEntry(name: "notatka.txt", kind: .file, size: 10, modified: date.addingTimeInterval(60))))
        #expect(f.serverChanged(now: nil), "plik usunięty z serwera to też zmiana")
    }

    @Test func sendBackGoesToTheSameServerFolder() {
        let f = file()
        #expect(RemoteLocation(url: f.remoteFolder!)?.path.string == "/dok")
        #expect(RemoteLocation(url: f.remoteFolder!)?.connectionID == RemoteLocation(url: f.remote)?.connectionID)
        let a = RemoteOpenedFile.folder(for: UUID(), in: URL(fileURLWithPath: "/tmp/base", isDirectory: true))
        let b = RemoteOpenedFile.folder(for: UUID(), in: URL(fileURLWithPath: "/tmp/base", isDirectory: true))
        #expect(a != b, "każda kopia w osobnym folderze")
    }
}

@Suite struct LocalMappingTests {
    @Test func folderUnderPrivateTmpIsNotFalselyBlocked() throws {
        let dir = URL(fileURLWithPath: "/private/tmp/oc-mapping-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(LocalMapping.url(for: "z-serwera", in: dir)?.path == dir.path + "/z-serwera")
        #expect(LocalMapping.url(for: "..", in: dir) == nil)
        #expect(LocalMapping.url(for: "a/b", in: dir) == nil)
        #expect(LocalMapping.url(for: "", in: dir) == nil)
    }
}
