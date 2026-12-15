import Foundation
import Testing
@testable import OpenCommanderCore

/// `SafeRename` nigdy nie nadpisuje: cel, który istnieje (choćby pojawił się w ostatniej chwili), zostaje nietknięty.
final class SafeRenameTests {
    let root: URL
    deinit { try? FileManager.default.removeItem(at: root) }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("oc-saferename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func movesWhenTargetIsFree() throws {
        let a = try write("a.txt", "A")
        let b = root.appendingPathComponent("b.txt")
        try SafeRename.move(a, to: b)
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(try String(contentsOf: b, encoding: .utf8) == "A")
    }

    @Test func refusesExistingFileAndKeepsBoth() throws {
        let a = try write("a.txt", "A")
        let b = try write("b.txt", "B")
        #expect { try SafeRename.move(a, to: b) } throws: { OperationError.map($0, item: "a.txt") == .nameExists("a.txt") }
        #expect(try String(contentsOf: a, encoding: .utf8) == "A")
        #expect(try String(contentsOf: b, encoding: .utf8) == "B")
    }

    @Test func refusesExistingFolderAndEmptyFolder() throws {
        let a = try write("a.txt", "A")
        let folder = root.appendingPathComponent("pusty")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try SafeRename.move(a, to: folder) }
        #expect(FileManager.default.fileExists(atPath: a.path))
        let otherFolder = root.appendingPathComponent("inny")
        try FileManager.default.createDirectory(at: otherFolder, withIntermediateDirectories: false)
        // rename(2) bez RENAME_EXCL zastąpiłby pusty folder — tu odmowa.
        #expect(throws: (any Error).self) { try SafeRename.move(otherFolder, to: folder) }
        #expect(FileManager.default.fileExists(atPath: otherFolder.path))
    }

    @Test func refusesDanglingSymlinkAtTarget() throws {
        let a = try write("a.txt", "A")
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nie/istnieje")
        #expect(throws: (any Error).self) { try SafeRename.move(a, to: link) }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "/nie/istnieje")
    }

    @Test func missingSourceIsReportedAsMissing() {
        let error = #expect(throws: (any Error).self) {
            try SafeRename.move(self.root.appendingPathComponent("brak"), to: self.root.appendingPathComponent("x"))
        }
        #expect(error.map { OperationError.map($0, item: "brak") } == .sourceMissing("brak"))
    }
}
