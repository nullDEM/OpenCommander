import Foundation
import Testing
@testable import OpenCommanderCore

struct PathSpellingTests {
    @Test(arguments: [
        ("/tmp/a/../b", "/tmp/b"), ("/private/tmp/x", "/tmp/x"), ("/private/var/folders", "/var/folders"),
        ("/private/etc/hosts", "/etc/hosts"), ("/private", "/private"), ("/private/other", "/private/other"),
        ("//Users///ala/./Dokumenty/", "/Users/ala/Dokumenty"), ("/..", "/"), ("/", "/"), ("/a/b/../../..", "/"),
        ("/Volumes/Dysk Ł/żółć", "/Volumes/Dysk Ł/żółć"),
    ])
    func lexicalForms(input: String, expected: String) {
        #expect(PathSpelling.standardizedPath(input) == expected)
    }

    /// Dla istniejących folderów wynik jest taki sam jak `standardizedFileURL` (który pyta dysk).
    @Test func matchesFoundationForExistingFolders() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("oc-spelling-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let realTmp = "/private" + PathSpelling.standardizedPath(tmp.path)  // /private/var/folders/… gdy istnieje
        for path in [tmp.path + "/a/b/..", tmp.path + "/./a", realTmp + "/a", "/private/tmp", "/Applications/../Users"] {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            #expect(PathSpelling.standardized(url).path == url.standardizedFileURL.path, "\(path)")
        }
    }

    @Test func keepsDirectoryHintAndRemoteURLs() {
        #expect(PathSpelling.standardized(URL(fileURLWithPath: "/tmp/x/", isDirectory: true)).hasDirectoryPath)
        #expect(!PathSpelling.standardized(URL(fileURLWithPath: "/tmp/x.txt", isDirectory: false)).hasDirectoryPath)
        let remote = URL(string: "ocremote://abc/home/../x")!
        #expect(PathSpelling.standardized(remote) == remote)
    }
}
