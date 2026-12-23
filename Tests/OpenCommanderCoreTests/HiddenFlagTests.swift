import XCTest
@testable import OpenCommanderCore

final class HiddenFlagTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("oc-hidden-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testClearRemovesHiddenFlagFromFileAndFolder() throws {
        let file = dir.appendingPathComponent("a.txt"), folder = dir.appendingPathComponent("f", isDirectory: true)
        try "x".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for url in [file, folder] {
            XCTAssertEqual(chflags(url.path, UInt32(UF_HIDDEN)), 0)
            XCTAssertTrue(HiddenFlag.isSet(at: url))
            XCTAssertTrue(HiddenFlag.clear(at: url))
            XCTAssertFalse(HiddenFlag.isSet(at: url), "\(url.lastPathComponent) nadal ukryty")
        }
    }

    func testClearKeepsOtherFlagsAndIgnoresUnflaggedAndMissing() throws {
        let file = dir.appendingPathComponent("b.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertFalse(HiddenFlag.clear(at: file), "bez flagi nic do zrobienia")
        XCTAssertEqual(chflags(file.path, UInt32(UF_HIDDEN | UF_NODUMP)), 0)
        HiddenFlag.clear(at: file)
        var info = stat(); XCTAssertEqual(lstat(file.path, &info), 0)
        XCTAssertEqual(info.st_flags & UInt32(UF_NODUMP), UInt32(UF_NODUMP), "inne flagi zostają")
        XCTAssertFalse(HiddenFlag.clear(at: dir.appendingPathComponent("nie-ma")))
    }

    func testClearDoesNotFollowSymlink() throws {
        let target = dir.appendingPathComponent("t.txt"), link = dir.appendingPathComponent("l")
        try "x".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertEqual(chflags(target.path, UInt32(UF_HIDDEN)), 0)
        HiddenFlag.clear(at: link)
        XCTAssertTrue(HiddenFlag.isSet(at: target), "dowiązanie nie może odkrywać swojego celu")
    }
}
