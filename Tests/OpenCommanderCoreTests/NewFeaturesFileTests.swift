import Foundation
import XCTest
@testable import OpenCommanderCore

final class PathCompletionTests: TempDirTestCase {
    func testExpandsHomeAbsoluteAndRelative() {
        let home = URL(fileURLWithPath: "/Users/ktos", isDirectory: true)
        XCTAssertEqual(PathCompletion.expand("~/Dokumenty", relativeTo: root, home: home)?.path, "/Users/ktos/Dokumenty")
        XCTAssertEqual(PathCompletion.expand("/tmp/../etc", relativeTo: root, home: home)?.path, "/etc")
        XCTAssertEqual(PathCompletion.expand("a/b", relativeTo: root, home: home)?.path, root.path + "/a/b")
        XCTAssertNil(PathCompletion.expand("  ", relativeTo: root, home: home))
    }

    func testResolvesThroughKnownPlaceName() throws {
        let place = try makeDir("projekty/acme-web/src")
        let acme = place.deletingLastPathComponent()
        XCTAssertEqual(PathCompletion.resolve("acme-web/src", relativeTo: root, places: [acme])?.path, place.path)
        XCTAssertEqual(PathCompletion.resolve("ACME-WEB", relativeTo: root, places: [acme])?.path, acme.path, "bez wielkości liter")
        XCTAssertNil(PathCompletion.resolve("acme-web/nie-ma", relativeTo: root, places: [acme]))
    }

    func testSuggestsSubfoldersPrefixFirstAndSkipsFilesAndHidden() throws {
        try makeDir("Dokumenty"); try makeDir("Dom"); try makeDir("Moje dokumenty"); try makeDir(".ukryty")
        try makeFile("Dokument.txt")
        let s = PathCompletion.suggestions(for: "do", relativeTo: root, places: []).map(\.lastPathComponent)
        XCTAssertEqual(s, ["Dokumenty", "Dom", "Moje dokumenty"])
        XCTAssertEqual(PathCompletion.suggestions(for: ".u", relativeTo: root, places: []).map(\.lastPathComponent), [".ukryty"])
        XCTAssertEqual(PathCompletion.suggestions(for: "Dokumenty/", relativeTo: root, places: []), [])
    }
}

final class DiskUsageTests: TempDirTestCase {
    func testSizesLargestFilesAndLinksNotFollowed() async throws {
        try makeFile("a/duży.bin", String(repeating: "x", count: 5000))
        try makeFile("a/b/średni.bin", String(repeating: "x", count: 2000))
        try makeFile("mały.txt", "abc")
        let outside = try makeFile("_poza/olbrzym.bin", String(repeating: "x", count: 90000))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("a/link"), withDestinationURL: outside.deletingLastPathComponent())
        let scanRoot = root.appendingPathComponent("a")
        try FileManager.default.moveItem(at: root.appendingPathComponent("mały.txt"), to: scanRoot.appendingPathComponent("mały.txt"))
        let result = try await DiskUsage.scan(scanRoot)
        XCTAssertEqual(result.root.size, 7003, "dowiązanie nie jest śledzone")
        XCTAssertEqual(result.root.children.first?.name, "duży.bin", "dzieci malejąco")
        XCTAssertEqual(result.largestFiles.map(\.url.lastPathComponent).prefix(3), ["duży.bin", "średni.bin", "mały.txt"])
        XCTAssertEqual(result.root.children.first { $0.name == "b" }?.size, 2000)
    }

    func testManySmallFilesAreAggregated() async throws {
        for i in 0..<(DiskUsage.keptChildren + 10) { try makeFile("d/p\(i).txt", String(repeating: "x", count: i + 1)) }
        let result = try await DiskUsage.scan(root.appendingPathComponent("d"))
        XCTAssertEqual(result.root.children.count, DiskUsage.keptChildren + 1)
        XCTAssertTrue(result.root.children.last!.isAggregate)
        XCTAssertEqual(result.root.size, result.root.children.reduce(0) { $0 + $1.size }, "suma bez strat")
    }
}

final class ArchiveToolTests: TempDirTestCase {
    func testCompressThenExtractRoundTripWithoutOverwriting() async throws {
        let folder = try makeDir("dane")
        try makeFile("dane/a.txt", "A"); try makeFile("dane/pod/b.txt", "B")
        try makeFile("dane.zip", "STARE ARCHIWUM")   // zajęta nazwa archiwum
        let zip = try await ArchiveTool.compress([folder], into: root)
        XCTAssertEqual(zip.lastPathComponent, "dane 2.zip")
        XCTAssertEqual(read(root.appendingPathComponent("dane.zip")), "STARE ARCHIWUM")
        let list = try await ArchiveTool.list(zip)
        XCTAssertTrue(list.contains { $0.path == "dane/pod/b.txt" && $0.size == 1 })
        let out = try makeDir("wyjście")
        try makeFile("wyjście/dane/stary.txt", "STARY")   // zajęta nazwa — nie może zostać nadpisana
        let result = try await ArchiveTool.extract(zip, into: out)
        XCTAssertEqual(result.lastPathComponent, "dane 2")
        XCTAssertEqual(read(result.appendingPathComponent("pod/b.txt")), "B")
        XCTAssertEqual(read(out.appendingPathComponent("dane/stary.txt")), "STARY")
        XCTAssertFalse(names(out).contains { $0.hasPrefix(TempJournal.tempPrefix) }, "bez śmieci tymczasowych")
    }

    func testMultipleItemsGoToArchiveAndFolder() async throws {
        let a = try makeFile("src/a.txt", "A"), b = try makeFile("src/b.txt", "B")
        let zip = try await ArchiveTool.compress([a, b], into: root)
        XCTAssertEqual(zip.lastPathComponent, "Archiwum.zip")
        let result = try await ArchiveTool.extract(zip, into: try makeDir("out"))
        XCTAssertEqual(result.lastPathComponent, "Archiwum")
        XCTAssertEqual(names(result), ["a.txt", "b.txt"])
    }

    func testTraversalEntriesNeverLeaveTheTarget() async throws {
        // Złośliwe archiwum: wpis „../../../ofiara.txt” (z folderu tymczasowego w cel/glebiej prowadzi wprost do ofiary).
        try makeFile("zrodlo/ofiara.txt", "ZŁO")
        let evil = root.appendingPathComponent("zle.tar")
        _ = try await ArchiveTool.run("/usr/bin/tar", ["-cPf", evil.path, "-s", ",^,../../../,", "ofiara.txt"],
                                      cwd: root.appendingPathComponent("zrodlo"))
        let victim = try makeFile("ofiara.txt", "MOJE")
        let target = try makeDir("cel/glebiej")
        do { _ = try await ArchiveTool.extract(evil, into: target) } catch {}
        XCTAssertEqual(read(victim), "MOJE", "plik poza celem nietknięty")
        XCTAssertFalse(names(target).contains { $0.hasPrefix(TempJournal.tempPrefix) })
    }

    func testMixedFoldersAreRefused() async throws {
        let a = try makeFile("x/a.txt"), b = try makeFile("y/b.txt")
        do { _ = try await ArchiveTool.compress([a, b], into: root); XCTFail("powinno odmówić") }
        catch { XCTAssertEqual(error as? ArchiveTool.Failure, .mixedFolders) }
    }
}

final class TrashAndPutBackTests: TempDirTestCase {
    func testPutBackRestoresAndNeverOverwrites() throws {
        let ledger = TrashLedger(fileURL: root.appendingPathComponent("ledger.json"))
        let original = try makeFile("dok/raport.txt", "R")
        let inTrash = try makeDir("kosz").appendingPathComponent("raport.txt")
        try FileManager.default.moveItem(at: original, to: inTrash)
        ledger.record(trashed: inTrash, original: original)
        // Zapis trwa po ponownym otwarciu rejestru.
        XCTAssertEqual(TrashLedger(fileURL: root.appendingPathComponent("ledger.json")).original(of: inTrash)?.path, original.path)

        try makeFile("dok/raport.txt", "NOWY")   // ktoś zajął nazwę
        XCTAssertThrowsError(try PutBack.run(inTrash, ledger: ledger)) { XCTAssertEqual($0 as? PutBack.Failure, .occupied("raport.txt")) }
        XCTAssertEqual(read(original), "NOWY"); XCTAssertEqual(read(inTrash), "R")

        try FileManager.default.removeItem(at: root.appendingPathComponent("dok"))   // folder nadrzędny też zniknął
        XCTAssertEqual(try PutBack.run(inTrash, ledger: ledger).path, original.path)
        XCTAssertEqual(read(original), "R")
        XCTAssertNil(ledger.original(of: inTrash))
    }

    func testUnknownItemIsRefused() throws {
        let ledger = TrashLedger(fileURL: root.appendingPathComponent("ledger.json"))
        let f = try makeFile("kosz/obcy.txt")
        XCTAssertThrowsError(try PutBack.run(f, ledger: ledger)) { XCTAssertEqual($0 as? PutBack.Failure, .unknownOrigin("obcy.txt")) }
        XCTAssertTrue(exists(f))
    }

    func testPruneForgetsItemsNoLongerInTrash() throws {
        let ledger = TrashLedger(fileURL: root.appendingPathComponent("ledger.json"))
        let gone = root.appendingPathComponent("kosz/zniknął.txt")
        ledger.record(trashed: gone, original: root.appendingPathComponent("x.txt"))
        ledger.prune()
        XCTAssertNil(ledger.original(of: gone))
    }
}

final class FileTagsTests: TempDirTestCase {
    func testToggleAddsThenRemovesOnlyThatTag() throws {
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        try FileTags.set(["Praca"], on: a)
        XCTAssertTrue(try FileTags.toggle("Czerwony", on: [a, b]))
        XCTAssertEqual(Set(FileTags.tags(of: a)), ["Praca", "Czerwony"])
        XCTAssertEqual(FileTags.tags(of: b), ["Czerwony"])
        XCTAssertFalse(try FileTags.toggle("Czerwony", on: [a, b]))
        XCTAssertEqual(FileTags.tags(of: a), ["Praca"])
        XCTAssertEqual(FileTags.read([a, b]), [a.path: ["Praca"]])
    }

    @MainActor
    func testTagFilterInPanelUsesCurrentListEvenWithSubfolderSearch() async throws {
        let a = try makeFile("a.txt"); try makeFile("b.txt"); try makeFile("pod/a-glebiej.txt")
        try FileTags.set(["Praca"], on: a)
        let panel = PanelState(side: .left, location: root)
        panel.reload(); await panel.waitUntilIdle()
        for _ in 0..<30 { if !panel.tags.isEmpty { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(panel.searchSubfolders)
        panel.filterText = "tag:praca"
        XCTAssertFalse(panel.isRecursiveSearch)
        XCTAssertEqual(panel.visibleEntries.map(\.name), ["a.txt"])
        XCTAssertEqual(read(a), "x", "zawartość bez zmian")
    }
}

final class PauseAndPolicyTests: TempDirTestCase {
    func testPausedJobWaitsAndResumes() async throws {
        let a = try makeFile("src/a.txt", "A"), b = try makeFile("src/b.txt", "B")
        let dest = try makeDir("dest")
        let gate = PauseGate(); gate.pause()
        let engine = FileOperationEngine(trasher: FakeTrasher(bin: bin))
        let task = Task { await engine.run(FileOperation(kind: .copy, sources: [a, b], destination: dest), pause: gate) }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(names(dest), [], "wstrzymane: nic nie skopiowano")
        gate.resume()
        let report = await task.value
        XCTAssertEqual(report.completedCount, 2)
        XCTAssertEqual(names(dest), ["a.txt", "b.txt"])
    }

    func testCancelWhilePausedStopsWithoutChanges() async throws {
        let a = try makeFile("src/a.txt", "A"); let dest = try makeDir("dest")
        let gate = PauseGate(); gate.pause()
        let engine = FileOperationEngine(trasher: FakeTrasher(bin: bin))
        let task = Task { await engine.run(FileOperation(kind: .move, sources: [a], destination: dest), pause: gate) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let report = await task.value
        XCTAssertEqual(report.cancelledCount, 1)
        XCTAssertTrue(exists(a)); XCTAssertEqual(names(dest), [])
    }

    @MainActor
    func testCenterPauseAndResume() async throws {
        let a = try makeFile("src/a.txt", "A"); let dest = try makeDir("dest")
        let center = OperationCenter(trasher: FakeTrasher(bin: bin))
        let op = FileOperation(kind: .copy, sources: [a], destination: dest)
        center.enqueue(op)
        center.pause(op.id)
        XCTAssertTrue(center.jobs[0].isPaused)
        try await Task.sleep(for: .milliseconds(300))
        center.resume(op.id)
        await center.waitUntilIdle()
        XCTAssertEqual(center.jobs[0].state, .completed)
        XCTAssertEqual(read(dest.appendingPathComponent("a.txt")), "A")
    }

    func testReplacePolicySendsOldVersionToTrashWithoutAsking() async throws {
        let src = try makeFile("src/a.txt", "NOWY"); let dest = try makeDir("dest"); try makeFile("dest/a.txt", "STARY")
        let trasher = FakeTrasher(bin: bin)
        let engine = FileOperationEngine(trasher: trasher)
        let report = await engine.run(FileOperation(kind: .copy, sources: [src], destination: dest, conflictPolicy: .replace),
                                      conflictHandler: { _ in XCTFail("nie powinno pytać"); return ConflictDecision(.skip) })
        XCTAssertEqual(report.completedCount, 1)
        XCTAssertEqual(read(dest.appendingPathComponent("a.txt")), "NOWY")
        XCTAssertEqual(trasher.trashed.map(\.lastPathComponent), ["a.txt"], "stara wersja w Koszu")
    }
}

@MainActor
final class LiveFolderSizeTests: TempDirTestCase {
    func testFolderSizesAppearWhenEnabledAndDisappearWhenDisabled() async throws {
        try makeFile("duży/a.bin", String(repeating: "x", count: 3000))
        try makeFile("duży/pod/b.bin", String(repeating: "x", count: 1000))
        try makeFile("mały/c.bin", "xy")
        let panel = PanelState(side: .left, location: root, sortKey: .size, sortAscending: false)
        panel.reload(); await panel.waitUntilIdle()
        XCTAssertTrue(panel.folderSizes.isEmpty, "domyślnie wyłączone")
        panel.liveFolderSizes = true
        for _ in 0..<50 { if !panel.isMeasuringFolders && panel.folderSizes.count >= 2 { break }; try await Task.sleep(for: .milliseconds(100)) }
        let byName = Dictionary(uniqueKeysWithValues: panel.entries.map { ($0.name, panel.folderSizes[$0.id]) })
        XCTAssertEqual(byName["duży"], 4000); XCTAssertEqual(byName["mały"], 2)
        for _ in 0..<20 { if panel.entries.first?.name == "duży" { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(panel.entries.first?.name, "duży", "sortowanie po rozmiarze uwzględnia foldery")
        panel.liveFolderSizes = false
        XCTAssertTrue(panel.folderSizes.isEmpty)
    }
}
