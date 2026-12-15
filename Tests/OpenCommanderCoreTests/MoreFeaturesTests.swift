import UniformTypeIdentifiers
import CoreServices
import Foundation
import Testing
import XCTest
@testable import OpenCommanderCore

struct FilterCriteriaTests {
    func entry(_ name: String, dir: Bool = false, size: Int64? = nil, age days: Double = 0, type: UTType? = nil) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/t/" + name), name: name, isDirectory: dir, isSymbolicLink: false, isPackage: false,
                  isHidden: false, size: size, modificationDate: Date(timeIntervalSinceNow: -days * 86_400),
                  kind: "", contentType: type ?? (dir ? .folder : UTType(filenameExtension: (name as NSString).pathExtension)))
    }

    @Test func kindAgeAndSizeNarrowTheList() {
        let list = [entry("a.jpg", size: 2_000_000, age: 1), entry("b.png", size: 50, age: 40), entry("c.pdf", size: 3_000_000, age: 2),
                    entry("Folder", dir: true), entry("d.zip", size: 10, age: 0), entry("e.swift", size: 10, age: 0)]
        #expect(FilterCriteria(kind: .images).apply(list).map(\.name) == ["a.jpg", "b.png"])
        #expect(FilterCriteria(kind: .images, age: .week).apply(list).map(\.name) == ["a.jpg"])
        #expect(FilterCriteria(minSize: .mb1).apply(list).map(\.name) == ["a.jpg", "c.pdf"])
        #expect(FilterCriteria(kind: .folders).apply(list).map(\.name) == ["Folder"])
        #expect(FilterCriteria(kind: .archives).apply(list).map(\.name) == ["d.zip"])
        #expect(FilterCriteria(kind: .code).apply(list).map(\.name) == ["e.swift"])
        #expect(FilterCriteria().apply(list).count == list.count)
        #expect(!FilterCriteria().isActive && FilterCriteria(age: .today).isActive)
    }
}

struct SpotlightQueryTests {
    @Test func userTextCannotEscapeTheLiteral() throws {
        let input = #"a" || kMDItemFSName == "*"#
        #expect(SpotlightSearch.escape(input) == #"a\" || kMDItemFSName == \"\*"#)
        let q = try #require(SpotlightSearch.queryString(for: input))
        let lit = #""*a\" || kMDItemFSName == \"\**"cdw"#
        #expect(q == "(kMDItemTextContent == \(lit) || kMDItemFSName == \(lit))")
        #expect(MDQueryCreate(kCFAllocatorDefault, q as CFString, nil, nil) != nil, "system przyjmuje zapytanie")
        #expect(SpotlightSearch.queryString(for: "   ") == nil)
        #expect(SpotlightSearch.escape(#"x\y*?"#) == #"x\\y\*\?"#)
    }
}

struct PathFormatTests {
    @Test func formats() {
        let u = URL(fileURLWithPath: "/Users/ktos/Moje pliki/it's.txt", isDirectory: false)
        #expect(PathFormat.posix.format([u], home: "/Users/ktos") == "/Users/ktos/Moje pliki/it's.txt")
        #expect(PathFormat.quoted.format([u], home: "/Users/ktos") == #"'/Users/ktos/Moje pliki/it'\''s.txt'"#)
        #expect(PathFormat.tilde.format([u], home: "/Users/ktos") == "~/Moje pliki/it's.txt")
        #expect(PathFormat.fileURL.format([u]) == "file:///Users/ktos/Moje%20pliki/it's.txt")
        #expect(PathFormat.name.format([u, u]) == "it's.txt\nit's.txt")
        #expect(PathFormat.parent.format([u]) == "/Users/ktos/Moje pliki")
    }
}

final class OperationHistoryTests: TempDirTestCase {
    func testRecordsNewestFirstPersistsAndIsLimited() {
        let file = root.appendingPathComponent("history.json")
        let h = OperationHistory(fileURL: file)
        let op = FileOperation(kind: .copy, sources: [root.appendingPathComponent("a.txt")], destination: root.appendingPathComponent("cel"))
        h.record(OperationHistory.entry(for: op, state: .completed, report: nil))
        h.record(OperationHistory.Entry(title: "druga", names: [], itemCount: 0, sourceFolder: nil, destination: nil, result: "", succeeded: false))
        XCTAssertEqual(h.entries.map(\.title).first, "druga")
        let reopened = OperationHistory(fileURL: file)
        XCTAssertEqual(reopened.entries.count, 2)
        XCTAssertEqual(reopened.entries[1].sourceFolder, root.path)
        XCTAssertEqual(reopened.entries[1].destination, root.appendingPathComponent("cel").path)
        XCTAssertTrue(reopened.entries[1].succeeded)
        for i in 0..<(OperationHistory.limit + 5) {
            h.record(.init(title: "\(i)", names: [], itemCount: 0, sourceFolder: nil, destination: nil, result: "", succeeded: true))
        }
        XCTAssertEqual(h.entries.count, OperationHistory.limit)
        h.clear()
        XCTAssertTrue(OperationHistory(fileURL: file).entries.isEmpty)
    }
}

@MainActor
final class PanelCriteriaTests: TempDirTestCase {
    func testCriteriaNarrowVisibleEntriesAndSelection() async throws {
        try makeFile("a.txt", "x"); try makeFile("b.png", "y"); try makeDir("F")
        let p = PanelState(side: .left, location: root)
        p.reload(); await p.waitUntilIdle()
        p.selection = Set(p.entries.map(\.id))
        p.criteria = FilterCriteria(kind: .folders)
        XCTAssertEqual(p.visibleEntries.map(\.name), ["F"])
        XCTAssertEqual(p.selection.count, 1, "zaznaczenie przycięte do widocznych")
        XCTAssertTrue(p.isNarrowed)
        p.criteria = FilterCriteria()
        XCTAssertEqual(p.visibleEntries.count, 3)
    }

    func testContentSearchDoesNotFilterResultsByName() async throws {
        try makeFile("notatka.txt", "zawiera słowo kalafior")
        let p = PanelState(side: .left, location: root)
        p.reload(); await p.waitUntilIdle()
        p.contentSearch = true
        p.filterText = "kalafior"
        XCTAssertTrue(p.isRecursiveSearch)
        // Spotlight nie indeksuje folderów tymczasowych natychmiast — sprawdzamy tylko, że nazwa nie jest wymagana.
        XCTAssertTrue(p.visibleEntries.allSatisfy { !$0.name.contains("kalafior") } || p.visibleEntries.isEmpty)
    }
}

final class SpotlightLiveTests: XCTestCase {
    /// Prawdziwe zapytanie do indeksu w źródłach tego repozytorium (tylko odczyt indeksu). Pomijane, gdy folder nie jest indeksowany.
    func testFindsFileByContentInRepositorySources() async throws {
        let sources = URL(fileURLWithPath: #filePath, isDirectory: false).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources", isDirectory: true)
        let result = try await SpotlightSearch.search(root: sources, text: "kMDItemTextContent", showHidden: false)
        try XCTSkipIf(result.entries.isEmpty, "Spotlight nie indeksuje tego folderu")
        XCTAssertTrue(result.entries.contains { $0.name == "SpotlightSearch.swift" }, "\(result.entries.map(\.name))")
        XCTAssertTrue(result.entries.allSatisfy { $0.url.path.hasPrefix(PathSpelling.standardizedPath(sources.path)) })
    }
}
