import Foundation
import Testing
@testable import OpenCommanderCore

/// Angielskie teksty interfejsu (`en.lproj`): każdy stały tekst z `tr("…")` ma tłumaczenie, a wstawki się zgadzają —
/// inna liczba lub typ wstawek oznaczałby błędny tekst albo awarię przy formatowaniu. Pełną listę kluczy (także z widoków
/// SwiftUI) sprawdza `Tools/i18n/check.py`.
struct LocalizationTests {
    private static let repo = URL(fileURLWithPath: #filePath, isDirectory: false).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func table() throws -> [String: String] {
        let data = try Data(contentsOf: repo.appendingPathComponent("OpenCommander/en.lproj/Localizable.strings"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    private static func placeholders(_ s: String) throws -> [String] {
        let r = try NSRegularExpression(pattern: #"%(?:\d+\$)?(lld|@|d)"#)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range(at: 1), in: s)!]) }
    }

    @Test func placeholdersMatch() throws {
        let table = try Self.table()
        #expect(table.count > 900)
        for (key, value) in table {
            #expect(!value.isEmpty, "\(key)")
            #expect(try Self.placeholders(key).sorted() == Self.placeholders(value).sorted(), "\(key)")
            #expect(key.hasPrefix(" ") == value.hasPrefix(" ") && key.hasSuffix(" ") == value.hasSuffix(" "), "\(key)")
        }
    }

    @Test func everyFixedTextIsTranslated() throws {
        let table = try Self.table()
        let call = try NSRegularExpression(pattern: #"\btr\("((?:[^"\\]|\\n)*)"\)"#)
        var missing: [String] = []
        for dir in ["Sources", "OpenCommander"] {
            let files = FileManager.default.enumerator(at: Self.repo.appendingPathComponent(dir), includingPropertiesForKeys: nil)
            for case let file as URL in try #require(files) where file.pathExtension == "swift" {
                let source = try String(contentsOf: file, encoding: .utf8)
                for m in call.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                    let key = source[Range(m.range(at: 1), in: source)!].replacingOccurrences(of: "\\n", with: "\n")
                    if key.rangeOfCharacter(from: .letters) != nil, table[key] == nil { missing.append("\(file.lastPathComponent): \(key)") }
                }
            }
        }
        #expect(missing.isEmpty, "bez angielskiego tłumaczenia: \(missing)")
    }

    /// Bez pakietu aplikacji (testy, narzędzia) zostaje polski tekst, a liczby są bez separatorów tysięcy (porty, kody).
    @Test func polishIsTheFallback() {
        #expect(tr("Anuluj") == "Anuluj")
        #expect(tr("port \(22222)") == "port 22222")
        #expect(!AppLanguage.isEnglish)
    }
}
