import Foundation
import Testing
@testable import OpenCommanderCore

/// Listowanie wsadowe (`getattrlistbulk`) musi dawać dokładnie to samo, co listowanie przez `FileManager`.
final class BulkDirectoryReaderTests {
    let root: URL

    deinit { try? FileManager.default.removeItem(at: root) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("oc-bulk-\(UUID().uuidString)")
        let fm = FileManager.default
        for dir in ["Folder", "Pakiet.app/Contents", "folder.z.kropką", ".ukryty folder", "Ukryty flagą"] {
            try fm.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        for name in ["a.txt", "obraz.PNG", "Łódź żółć.md", "bez rozszerzenia", "wykonywalny", ".DS_Store", ".env",
                     "dziwne.rozszerzenieXYZ", "archiwum.tar.gz", "ukryty plik.txt"] {
            try Data(repeating: 7, count: name.utf8.count * 3).write(to: root.appendingPathComponent(name))
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("wykonywalny").path)
        for name in ["ukryty plik.txt", "Ukryty flagą"] {
            var url = root.appendingPathComponent(name)
            var values = URLResourceValues(); values.isHidden = true
            try url.setResourceValues(values)
        }
        try fm.createSymbolicLink(at: root.appendingPathComponent("link do folderu"), withDestinationURL: root.appendingPathComponent("Folder"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("link do pakietu"), withDestinationURL: root.appendingPathComponent("Pakiet.app"))
        try fm.createSymbolicLink(atPath: root.appendingPathComponent("zerwany link").path, withDestinationPath: "/nie/istnieje")
    }

    private func signature(_ e: FileEntry) -> String {
        [e.url.absoluteString, e.name, "\(e.isDirectory)", "\(e.isSymbolicLink)", "\(e.isPackage)", "\(e.isHidden)",
         e.size.map(String.init) ?? "-", "\(e.modificationDate?.timeIntervalSinceReferenceDate ?? -1)", e.kind,
         e.contentType?.identifier ?? "-"].joined(separator: "|")
    }

    @Test(arguments: [false, true])
    func bulkMatchesFoundation(showHidden: Bool) throws {
        let bulk = try DirectoryLister.listSync(root, showHidden: showHidden).map(signature).sorted()
        let reference = try DirectoryLister.listSyncFoundation(root, showHidden: showHidden).map(signature).sorted()
        #expect(bulk == reference)
        #expect(bulk.count == (showHidden ? 18 : 13))
    }

    @Test func readerReportsPlainEntriesAndDefersTheRest() throws {
        let raws = try #require(BulkDirectoryReader.read(root, isCancelled: { false }))
        let byName = Dictionary(uniqueKeysWithValues: raws.map { ($0.name, $0) })
        #expect(byName["a.txt"]?.contentType == .plainText)
        #expect(byName["a.txt"]?.size == Int64("a.txt".utf8.count * 3))
        #expect(byName["wykonywalny"]?.contentType == .unixExecutable)
        #expect(byName["bez rozszerzenia"]?.contentType == .data)
        #expect(byName["Folder"]?.contentType == .folder)
        #expect(byName["ukryty plik.txt"]?.hidden == true)
        // Typ ustala pełny odczyt: pakiety/foldery z kropką, nazwy z kropką na początku, dowiązania.
        for name in ["Pakiet.app", "folder.z.kropką", ".DS_Store", ".ukryty folder", "link do folderu", "zerwany link"] {
            #expect(byName[name]?.needsFullRead == true, "\(name)")
        }
    }

    @Test func missingFolderFallsBackToTheUsualError() {
        let missing = root.appendingPathComponent("nie ma")
        #expect(BulkDirectoryReader.read(missing, isCancelled: { false }) == nil)
        #expect(throws: OperationError.self) { try DirectoryLister.listSync(missing, showHidden: false) }
    }

    @Test func cancelledReadStopsEarly() {
        #expect(BulkDirectoryReader.read(root, isCancelled: { true })?.isEmpty == true)
    }

    @Test func rootAndFirmlinkParentsUseFoundation() {
        #expect(BulkDirectoryReader.firmlinkParents.contains("/"))
        #expect(BulkDirectoryReader.read(URL(fileURLWithPath: "/"), isCancelled: { false }) == nil)
    }
}
