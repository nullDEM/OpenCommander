import XCTest
@testable import OpenCommanderCore

@MainActor
final class WatcherTests: TempDirTestCase {
    func testPanelRefreshesAfterExternalChange() async throws {
        let panel = PanelState(side: .left, location: root)
        panel.reload()
        await panel.waitUntilIdle()
        XCTAssertTrue(panel.entries.isEmpty)

        try Data("x".utf8).write(to: root.appendingPathComponent("nowy.txt"))
        for _ in 0..<40 where panel.entries.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(panel.entries.map(\.name), ["nowy.txt"])

        try FileManager.default.removeItem(at: root.appendingPathComponent("nowy.txt"))
        for _ in 0..<40 where !panel.entries.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(panel.entries.isEmpty)
    }

    func testWatcherOnMissingFolderIsNil() {
        XCTAssertNil(DirectoryWatcher(url: root.appendingPathComponent("brak")) {})
    }
}

final class DropPlannerTests: TempDirTestCase {
    func testSameVolumeMovesAndOptionCopies() throws {
        let a = root.appendingPathComponent("a.txt"); try Data("x".utf8).write(to: a)
        let dest = root.appendingPathComponent("d"); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        XCTAssertEqual(DropPlanner.kind(sources: [a], destination: dest, optionHeld: false), .move)
        XCTAssertEqual(DropPlanner.kind(sources: [a], destination: dest, optionHeld: true), .copy)
    }

    func testItemsAlreadyInDestinationAreDropped() {
        let a = root.appendingPathComponent("a.txt"), b = root.appendingPathComponent("d/b.txt")
        XCTAssertEqual(DropPlanner.effectiveSources([a, b], destination: root.appendingPathComponent("d")), [a])
        XCTAssertEqual(DropPlanner.effectiveSources([root], destination: root), [])
    }
}

@MainActor
final class WatchBeforeReadTests: TempDirTestCase {
    /// Plik dodany w trakcie listowania (po odczycie, przed pokazaniem wyniku) musi się pojawić — obserwator działa
    /// już podczas odczytu. Bez tego zmiana przepadała do następnego zdarzenia w folderze.
    func testChangeDuringFirstReadIsNotLost() async throws {
        let folder = root.appendingPathComponent("nowy folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let panel = PanelState(side: .left, location: root)
        await panel.waitUntilIdle()
        let calls = OSAllocatedCounter()
        panel.localLister = { url, hidden in
            let list = try DirectoryLister.listSync(url, showHidden: hidden)
            if calls.next() == 1, url.lastPathComponent == "nowy folder" {
                try Data("x".utf8).write(to: url.appendingPathComponent("w trakcie.txt"))  // zmiana po odczycie
            }
            return list
        }
        panel.navigate(to: folder)
        await panel.waitUntilIdle()
        for _ in 0..<40 where panel.entries.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(panel.entries.map(\.name), ["w trakcie.txt"])
    }
}

final class OSAllocatedCounter: @unchecked Sendable {
    private let lock = NSLock(); private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
}
