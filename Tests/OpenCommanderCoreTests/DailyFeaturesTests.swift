import XCTest
@testable import OpenCommanderCore

/// Uprawnienia, cofanie, sumy kontrolne i import listy serwerów.
final class DailyFeaturesTests: TempDirTestCase {
    private func mode(_ u: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions]) as? NSNumber)?.intValue ?? -1 }

    // MARK: Uprawnienia

    func testPermissionParsing() {
        XCTAssertEqual(FilePermissions(octal: "644")?.mode, 0o644); XCTAssertEqual(FilePermissions(octal: "0755")?.mode, 0o755)
        for bad in ["888", "64", "1777", "-64", "abc", "", "+64", "٦٤٤"] { XCTAssertNil(FilePermissions(octal: bad), bad) }
        XCTAssertEqual(FilePermissions(listing: "rwxr-xr-x")?.octal, "755"); XCTAssertEqual(FilePermissions(listing: "-rw-r-----")?.octal, "640")
        XCTAssertEqual(FilePermissions(listing: "0600")?.octal, "600"); XCTAssertNil(FilePermissions(listing: "adfrw"), "MLSD „perm” to nie uprawnienia uniksowe")
        XCTAssertEqual(FilePermissions(listing: "rwsr-xr-T")?.octal, "754")
        var p = FilePermissions(mode: 0); p[.owner, .read] = true; p[.others, .execute] = true; XCTAssertEqual(p.octal, "401"); XCTAssertTrue(p[.owner, .read])
        p[.owner, .read] = false; XCTAssertEqual(p.octal, "001")
    }

    func testLocalPermissionsRecurseWithoutFollowingLinks() throws {
        let outside = try makeFile("poza.txt"); let before = mode(outside)
        let a = try makeFile("d/a.txt"), s = try makeDir("d/s"), b = try makeFile("d/s/b.txt")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("d/link"), withDestinationURL: outside)
        let c = PermissionChange(mode: FilePermissions(mode: 0o750), contents: (FilePermissions(mode: 0o600), FilePermissions(mode: 0o700)))
        let r = c.apply(to: [root.appendingPathComponent("d", isDirectory: true)])
        XCTAssertEqual(r.changed, 4); XCTAssertEqual(r.failures, [])
        XCTAssertEqual([mode(root.appendingPathComponent("d")), mode(a), mode(s), mode(b)], [0o750, 0o600, 0o700, 0o600])
        XCTAssertEqual(mode(outside), before, "cel dowiązania bez zmian")
        _ = PermissionChange(mode: FilePermissions(mode: 0o777)).apply(to: [root.appendingPathComponent("d/link")])
        XCTAssertEqual(mode(outside), before)
    }

    func testRemovingOwnAccessStillReachesDeepFiles() throws {
        let deep = try makeFile("d/s/t/x.txt")
        let c = PermissionChange(mode: FilePermissions(mode: 0o000), contents: (FilePermissions(mode: 0o644), FilePermissions(mode: 0o000)))
        let r = c.apply(to: [root.appendingPathComponent("d", isDirectory: true)])
        XCTAssertEqual(r.failures, []); XCTAssertEqual(r.changed, 4)
        for d in ["d", "d/s", "d/s/t"] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(d).path) }
        XCTAssertEqual(mode(deep), 0o644)
    }

    func testMissingFileIsReported() { XCTAssertEqual(PermissionChange(mode: .init(mode: 0o644)).apply(to: [root.appendingPathComponent("brak")]).failures.count, 1) }

    // MARK: Cofnij

    func testUndoRenameAndMove() throws {
        let old = try makeFile("a/x.txt", "X"); let b = try makeDir("b")
        let renamed = root.appendingPathComponent("a/y.txt"), moved = b.appendingPathComponent("y.txt")
        try SafeRename.move(old, to: renamed); let step1 = try XCTUnwrap(UndoStep.capture("nazwa", [(old, renamed)]))
        try SafeRename.move(renamed, to: moved); let step2 = try XCTUnwrap(UndoStep.capture("przeniesienie", [(renamed, moved)]))
        XCTAssertEqual(step2.run().restored, [renamed]); XCTAssertEqual(step1.run().restored, [old]); XCTAssertEqual(read(old), "X"); XCTAssertEqual(names(b), [])
    }

    func testUndoNeverOverwritesOccupiedPlace() throws {
        let old = try makeFile("a/x.txt", "X"); let new = root.appendingPathComponent("a/y.txt")
        try SafeRename.move(old, to: new); let step = try XCTUnwrap(UndoStep.capture("n", [(old, new)]))
        try makeFile("a/x.txt", "KTOŚ INNY")
        let r = step.run()
        XCTAssertEqual(r.restored, []); XCTAssertEqual(r.failures.count, 1); XCTAssertEqual(read(old), "KTOŚ INNY"); XCTAssertEqual(read(new), "X")
    }

    func testUndoRefusesReplacedFileAndMissingFolder() throws {
        let old = try makeFile("a/x.txt", "X"); let new = try makeDir("b").appendingPathComponent("x.txt")
        try SafeRename.move(old, to: new); let step = try XCTUnwrap(UndoStep.capture("n", [(old, new)]))
        let away = root.appendingPathComponent("gdzie indziej.txt"); try SafeRename.move(new, to: away); try makeFile("b/x.txt", "INNY")
        XCTAssertEqual(step.run().restored, []); XCTAssertEqual(read(new), "INNY"); XCTAssertFalse(exists(old))
        try FileManager.default.removeItem(at: new); try SafeRename.move(away, to: new)
        try FileManager.default.removeItem(at: root.appendingPathComponent("a"))
        let r = step.run(); XCTAssertEqual(r.restored, []); XCTAssertTrue(r.failures[0].contains("już nie istnieje")); XCTAssertEqual(read(new), "X")
    }

    func testUndoSwappedNamesInBatch() throws {
        let a = try makeFile("a.txt", "A"), b = try makeFile("b.txt", "B"); let c = root.appendingPathComponent("c.txt")
        try SafeRename.move(b, to: c); try SafeRename.move(a, to: b)     // b→c, a→b
        let r = try XCTUnwrap(UndoStep.capture("n", [(b, c), (a, b)])).run()
        XCTAssertEqual(r.failures, []); XCTAssertEqual(read(a), "A"); XCTAssertEqual(read(b), "B")
    }

    func testCaptureIgnoresRemoteAndUnchanged() throws {
        let f = try makeFile("x"); let r = RemoteLocation(connectionID: UUID(), path: RemotePath(parsing: "/x")).url
        XCTAssertNil(UndoStep.capture("n", [(f, f), (r, f), (f, r)]))
    }

    // MARK: SHA-256

    func testChecksumAndParsing() async throws {
        let f = try makeFile("a b.txt", "abc"); let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let hash = try await Checksums.sha256(f); XCTAssertEqual(hash, abc)
        let zero = String(repeating: "0", count: 64)
        let list = Checksums.parse("# komentarz\n\(abc.uppercased())  a b.txt\n\(zero) *inny.bin\r\nSHA256 (z (1).iso) = \(abc)\n\(abc)\nśmieć\n\(abc)x zły\n")
        XCTAssertEqual(list, [.init(hash: abc, name: "a b.txt"), .init(hash: zero, name: "inny.bin"), .init(hash: abc, name: "z (1).iso"), .init(hash: abc, name: nil)])
        let sums = try makeFile("a b.txt.sha256", "")
        var s = try await Checksums.verify(list[0], nextTo: sums); XCTAssertEqual(s, .ok)
        s = try await Checksums.verify(list[3], nextTo: sums); XCTAssertEqual(s, .ok, "sam skrót: nazwa z nazwy pliku sum")
        s = try await Checksums.verify(.init(hash: zero, name: "a b.txt"), nextTo: sums); XCTAssertEqual(s, .mismatch)
        s = try await Checksums.verify(list[1], nextTo: sums); XCTAssertEqual(s, .missing)
        for evil in ["../poza.txt", "/etc/hosts", "x/../../y"] { s = try await Checksums.verify(.init(hash: abc, name: evil), nextTo: sums); XCTAssertEqual(s, .invalidName, evil) }
    }

    // MARK: Import serwerów

    func testFileZillaImportNeverContainsPassword() throws {
        let secret = Data("tajneHaslo123".utf8).base64EncodedString()
        let xml = """
        <?xml version="1.0"?><FileZilla3><Servers><Folder>Klienci<Server><Host>ftp.przyklad.pl</Host><Port>21</Port><Protocol>0</Protocol><Logontype>1</Logontype>
        <User>ola</User><Pass encoding="base64">\(secret)</Pass><Name>Strona &amp; sklep</Name><RemoteDir>1 0 4 home 3 ola</RemoteDir></Server></Folder>
        <Server><Host>s.przyklad.pl</Host><Port>2222</Port><Protocol>1</Protocol><Logontype>5</Logontype><User>jan</User><Keyfile>/k/id.ppk</Keyfile></Server>
        <Server><Host>stary.pl</Host><Port>21</Port><Protocol>6</Protocol><Logontype>0</Logontype><Name>Stary</Name></Server>
        <Server><Host>s3</Host><Protocol>7</Protocol><Name>S3</Name></Server></Servers></FileZilla3>
        """
        let r = ServerImport.parse(Data(xml.utf8))
        XCTAssertEqual(r.servers.map(\.profile.name), ["Strona & sklep", "s.przyklad.pl", "Stary"]); XCTAssertEqual(r.skipped.count, 1)
        let a = r.servers[0].profile
        XCTAssertEqual(a.proto, .ftps); XCTAssertEqual(a.username, "ola"); XCTAssertEqual(a.initialPath, "/home/ola"); XCTAssertEqual(a.port, 21)
        XCTAssertEqual(r.servers[1].profile.auth, .privateKey); XCTAssertEqual(r.servers[1].profile.port, 2222); XCTAssertTrue(r.servers[1].notes.contains { $0.contains(".ppk") })
        XCTAssertEqual(r.servers[2].profile.auth, .anonymous); XCTAssertFalse(r.servers[2].profile.allowInsecure, "import nigdy sam nie zgadza się na brak szyfrowania")
        let dump = String(reflecting: r) + String(decoding: try JSONEncoder().encode(r.servers.map(\.profile)), as: UTF8.self)
        XCTAssertFalse(dump.contains(secret)); XCTAssertFalse(dump.contains("tajneHaslo123"))
        XCTAssertTrue(ServerImport.isDuplicate(a, of: [a]))
    }

    func testSSHConfigImport() {
        let r = ServerImport.parse(Data("""
        # komentarz
        Host www sklep
            HostName %h.przyklad.pl
            Port 2200
        Host *.tajne !x
            User nikt
        Host baza
            HostName=10.0.0.5
            IdentityFile "~/.ssh/id ed"
            User root
        Host przeskok
            ProxyJump www
        Include inny
        Host *
            User ola
        """.utf8), userName: "mac")
        XCTAssertEqual(r.servers.map(\.profile.host), ["www.przyklad.pl", "sklep.przyklad.pl", "10.0.0.5"])
        XCTAssertEqual(r.servers.map(\.profile.username), ["ola", "ola", "root"]); XCTAssertEqual(r.servers[0].profile.port, 2200); XCTAssertEqual(r.servers[2].profile.port, 22)
        XCTAssertEqual(r.servers[2].profile.keyFilePath, "~/.ssh/id ed"); XCTAssertEqual(r.servers[0].profile.auth, .password); XCTAssertEqual(r.skipped.count, 2)
        XCTAssertEqual(ServerImport.parse(Data("Host a\n".utf8), userName: "mac").servers.first?.profile.username, "mac")
    }

    func testBrokenImportFilesDoNotCrash() {
        for t in ["", "<?xml", "<FileZilla3><Server><Host>x", "Host", "Host =", "\u{0}\u{1}"] { _ = ServerImport.parse(Data(t.utf8)) }
        XCTAssertEqual(ServerImport.remoteDir("1 0 99 abc"), ""); XCTAssertEqual(ServerImport.remoteDir("śmieć"), "")
    }
}
