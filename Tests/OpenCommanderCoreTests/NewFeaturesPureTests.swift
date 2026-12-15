import CoreGraphics
import Foundation
import Testing
@testable import OpenCommanderCore

struct FuzzyMatchTests {
    @Test func subsequenceRequiredAndPrefixWins() {
        #expect(FuzzyMatch.score("dok", "Dokumenty") != nil)
        #expect(FuzzyMatch.score("dkm", "Dokumenty") != nil)
        #expect(FuzzyMatch.score("xyz", "Dokumenty") == nil)
        #expect(FuzzyMatch.score("lodz", "Łódź zdjęcia") != nil, "bez diakrytyków i wielkości liter")
        let prefix = FuzzyMatch.score("pob", "Pobrane")!, inside = FuzzyMatch.score("pob", "Zapobiegawcze")!
        #expect(prefix > inside)
        let wordStart = FuzzyMatch.score("nf", "Nowy folder")!, scattered = FuzzyMatch.score("nf", "Konfiguracja")!
        #expect(wordStart > scattered)
    }
}

struct TreemapTests {
    @Test func areasAreProportionalAndInsideTheRectangle() {
        let values: [Double] = [50, 25, 12, 8, 5, 0]
        let rect = CGRect(x: 10, y: 20, width: 400, height: 300)
        let rects = Treemap.layout(values, in: rect)
        #expect(rects.count == values.count)
        #expect(rects[5] == .zero, "zero nie dostaje miejsca")
        let total = values.reduce(0, +)
        for (v, r) in zip(values, rects) where v > 0 {
            let expected = Double(rect.width * rect.height) * v / total
            #expect(abs(Double(r.width * r.height) - expected) < 1, "pole proporcjonalne do wartości")
            #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(r), "w granicach")
        }
        for i in rects.indices where values[i] > 0 {
            for j in rects.indices where j > i && values[j] > 0 {
                #expect(rects[i].intersection(rects[j]).width * rects[i].intersection(rects[j]).height < 0.5, "bez nakładania")
            }
        }
    }

    @Test func emptyInputGivesEmptyRects() {
        #expect(Treemap.layout([], in: CGRect(x: 0, y: 0, width: 10, height: 10)).isEmpty)
        #expect(Treemap.layout([0, 0], in: CGRect(x: 0, y: 0, width: 10, height: 10)) == [.zero, .zero])
    }
}

struct TextDiffTests {
    @Test func marksAddedAndRemovedLines() throws {
        let lines = try #require(TextDiff.lines("a\nb\nc\nd\n", "a\nB\nc\nd\ne\n"))
        #expect(lines.map(\.kind) == [.same, .removed, .added, .same, .same, .added]
                || lines.map(\.kind) == [.same, .added, .removed, .same, .same, .added])
        #expect(lines.filter { $0.kind == .added }.map(\.text).sorted() == ["B", "e"])
        #expect(lines.filter { $0.kind == .removed }.map(\.text) == ["b"])
    }

    @Test func identicalTextsHaveNoChanges() throws {
        let lines = try #require(TextDiff.lines("x\ny", "x\ny"))
        #expect(lines.allSatisfy { $0.kind == .same })
    }

    @Test func tooLongTextIsNotCompared() {
        let big = Array(repeating: "l", count: TextDiff.maxLines + 1).joined(separator: "\n")
        #expect(TextDiff.lines(big, "x") == nil)
    }
}

struct FolderSyncPlanTests {
    let old = Date(timeIntervalSince1970: 1_000_000), new = Date(timeIntervalSince1970: 2_000_000)

    func diff(_ items: [ComparisonItem], truncated: Bool = false) -> FolderDiff {
        var d = FolderDiff(); d.items = items; d.truncated = truncated; return d
    }
    func item(_ p: String, _ s: ComparisonItem.State, l: Date? = nil, r: Date? = nil, ls: Int64? = 1, rs: Int64? = 1) -> ComparisonItem {
        ComparisonItem(relativePath: p, state: s, isDirectory: false,
                       leftSize: s == .onlyRight ? nil : ls, rightSize: s == .onlyLeft ? nil : rs, leftDate: l, rightDate: r)
    }

    var sample: FolderDiff {
        diff([item("tylkoL.txt", .onlyLeft), item("tylkoP.txt", .onlyRight),
              item("nowszyL.txt", .differs, l: new, r: old), item("nowszyP.txt", .differs, l: old, r: new),
              item("remis.txt", .differs, l: old, r: old, ls: 1, rs: 2), item("folderVsPlik", .differs, l: old, r: new, ls: nil, rs: 5)])
    }

    @Test func leftToRightNeverOverwritesNewerRight() throws {
        let p = try FolderSync.plan(sample, mode: .leftToRight)
        #expect(p.toRight == ["tylkoL.txt", "nowszyL.txt"])
        #expect(p.toLeft.isEmpty && p.trashLeft.isEmpty && p.trashRight.isEmpty)
        #expect(Set(p.conflicts.map(\.path)) == ["nowszyP.txt", "remis.txt", "folderVsPlik"])
    }

    @Test func bothWaysNewerWins() throws {
        let p = try FolderSync.plan(sample, mode: .bothWays)
        #expect(p.toRight == ["tylkoL.txt", "nowszyL.txt"])
        #expect(p.toLeft == ["tylkoP.txt", "nowszyP.txt"])
        #expect(Set(p.conflicts.map(\.path)) == ["remis.txt", "folderVsPlik"])
    }

    @Test func mirrorReplacesDifferencesAndTrashesExtras() throws {
        let p = try FolderSync.plan(sample, mode: .mirrorLeft)
        #expect(p.toRight == ["tylkoL.txt", "nowszyL.txt", "nowszyP.txt", "remis.txt"])
        #expect(p.trashRight == ["tylkoP.txt"])
        #expect(p.toLeft.isEmpty && p.trashLeft.isEmpty)
        #expect(p.conflicts.map(\.path) == ["folderVsPlik"])
    }

    @Test func truncatedComparisonIsRefused() {
        #expect(throws: FolderSync.Refusal.truncated) { try FolderSync.plan(diff([], truncated: true), mode: .bothWays) }
    }

    @Test func operationsReplaceViaTrashAndKeepStructure() throws {
        var plan = SyncPlan()
        plan.toRight = ["a.txt", "sub/b.txt"]; plan.trashRight = ["zbędny.txt"]
        let l = URL(fileURLWithPath: "/L", isDirectory: true), r = URL(fileURLWithPath: "/R", isDirectory: true)
        let ops = FolderSync.operations(for: plan, left: l, right: r)
        #expect(ops.count == 3)
        #expect(ops[0].destination?.path == "/R" && ops[0].sources.map(\.path) == ["/L/a.txt"] && ops[0].conflictPolicy == .replace)
        #expect(ops[1].destination?.path == "/R/sub" && ops[1].sources.map(\.path) == ["/L/sub/b.txt"])
        #expect(ops[2].kind == .trash && ops[2].sources.map(\.path) == ["/R/zbędny.txt"])
    }
}

struct ArchiveNameTests {
    @Test func baseNameStripsArchiveExtensions() {
        #expect(ArchiveTool.baseName(URL(fileURLWithPath: "/x/projekt.tar.gz")) == "projekt")
        #expect(ArchiveTool.baseName(URL(fileURLWithPath: "/x/zdjęcia.zip")) == "zdjęcia")
        #expect(ArchiveTool.baseName(URL(fileURLWithPath: "/x/raport.v2.zip")) == "raport.v2")
        #expect(ArchiveTool.isArchive(URL(fileURLWithPath: "/x/a.ZIP")))
        #expect(!ArchiveTool.isArchive(URL(fileURLWithPath: "/x/a.txt")))
    }

    @Test func parsesTarListing() throws {
        let file = try #require(ArchiveTool.parseListing("-rw-r--r--  0 dem    staff      12 Dec 14 09:00 folder/plik z spacją.txt"))
        #expect(file.path == "folder/plik z spacją.txt" && file.size == 12 && !file.isDirectory)
        let dir = try #require(ArchiveTool.parseListing("drwxr-xr-x  0 dem    staff       0 Dec 14  2025 folder/"))
        #expect(dir.path == "folder" && dir.isDirectory && dir.size == nil)
    }
}

struct FilterAndSortExtensionsTests {
    func entry(_ name: String, dir: Bool = false, size: Int64? = nil) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/t/" + name), name: name, isDirectory: dir, isSymbolicLink: false, isPackage: false,
                  isHidden: false, size: size, modificationDate: nil, kind: dir ? "Folder" : "Dokument", contentType: nil)
    }

    @Test func tagFilterMatchesTagNames() {
        let a = entry("a.txt"), b = entry("b.txt")
        let tags = [a.id: ["Czerwony", "Praca"]]
        #expect(FileFilter.apply([a, b], text: "tag:praca", tags: tags).map(\.name) == ["a.txt"])
        #expect(FileFilter.apply([a, b], text: "tag:", tags: tags).map(\.name) == ["a.txt"])
        #expect(FileFilter.apply([a, b], text: "b.t", tags: tags).map(\.name) == ["b.txt"])
    }

    @Test func folderSizesTakePartInSizeSort() {
        let small = entry("mały", dir: true), big = entry("duży", dir: true), unknown = entry("nieznany", dir: true)
        let sorted = FileSorter.sorted([small, big, unknown], by: .size, ascending: false,
                                       folderSizes: [small.id: 10, big.id: 1000])
        #expect(sorted.map(\.name) == ["duży", "mały", "nieznany"])
    }
}
