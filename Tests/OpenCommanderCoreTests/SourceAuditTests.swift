import Foundation
import Testing

/// Audyty źródeł (pomysł za Strata Files, MIT: `audit-destructive.py`, `audit-main-thread.py`; kod napisany od nowa).
///
/// 1. **Operacje niszczące:** każda funkcja w `Sources/` i `OpenCommander/`, która zmienia pliki (usuwa, przenosi,
///    zmienia nazwę, nadpisuje, tworzy, zmienia atrybuty, wysuwa wolumin, uruchamia proces) — lokalnie lub na serwerze —
///    musi być wymieniona w `DESTRUCTIVE_ACTIONS.md` (i w polskim oryginale), a każda tam wymieniona musi istnieć.
///    Każda musi też być objęta mutacją z `Tests/mutations.json` albo opisana w sekcji „Not mutated, and why”.
/// 2. **Wątek główny:** kod interfejsu nie może wołać API, które pytają dysk przy samym budowaniu ścieżki.
struct SourceAuditTests {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Wywołania zmieniające pliki. Metody serwera (`.delete(` itd.) liczą się tylko jako wywołanie na obiekcie
    /// (`provider.delete(`), nie jako przypadek wyliczenia (`case .rename(let e)`, `sheet = .rename(e)`).
    static let destructive = try! NSRegularExpression(pattern: [
        #"removeItem\("#, #"moveItem\("#, #"trashItem\("#, #"\.recycle\("#, #"replaceItemAt"#, #"copyItem\("#,
        #"SafeRename\.move\("#, #"renamex_np\("#, #"\bunlink\("#, #"\brmdir\("#, #"\bcopyfile\("#, #"setAttributes\("#,
        #"createDirectory\("#, #"Process\(\)"#, #"NSAppleScript"#, #"createFile\("#, #"setResourceValues?\("#,
        #"unmountAndEjectDevice"#, #"[\w)?]\.write\(to:"#, #"\w\??\.(delete|rename|makeDirectory|upload|trash)\("#,
    ].joined(separator: "|"))

    /// Implementacje operacji serwera (wołają bibliotekę protokołu, której nazw nie wyliczamy).
    static let providerMutation = try! NSRegularExpression(pattern: #"\bfunc\s+(delete|rename|upload|makeDirectory)\("#)

    /// Deklaracja członka typu (wcięcie ≤ 4): funkcja, `init`, `deinit` albo właściwość obliczana.
    static let declaration = try! NSRegularExpression(pattern:
        #"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|internal|fileprivate|nonisolated|static|class|override|convenience|required|mutating|final)\s+)*(?:func\s+([A-Za-z_]\w*)|(init)[?!]?\s*[(<]|(deinit)\b|var\s+`?([A-Za-z_]\w*)`?\s*:[^=]*\{\s*$)"#)

    struct Hit: Hashable { let file: String; let line: Int }

    static func swiftFiles(in folders: [String], excluding: [String] = []) -> [URL] {
        folders.flatMap { folder -> [URL] in
            let base = repo.appendingPathComponent(folder)
            let items = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return items.filter { url in url.pathExtension == "swift" && !excluding.contains { url.path.contains($0) } }
        }
    }

    static func matches(_ regex: NSRegularExpression, _ text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    /// Kod bez komentarza końcowego i z wyczyszczonymi literałami tekstowymi.
    static func code(_ line: String) -> String? {
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { return nil }
        let noComment = line.components(separatedBy: " // ")[0]
        return noComment.replacingOccurrences(of: #""(?:[^"\\]|\\.)*""#, with: "\"\"", options: .regularExpression)
    }

    /// `Plik.funkcja` → miejsca wywołań.
    static func auditDestructive() throws -> [String: [Hit]] {
        var found: [String: [Hit]] = [:]
        for file in swiftFiles(in: ["Sources", "OpenCommander"], excluding: ["/OCBench/"]) {
            let name = file.deletingPathExtension().lastPathComponent
            let isProvider = file.path.contains("/OpenCommanderRemote/")
            var current = "?"
            for (index, raw) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                guard let line = code(raw) else { continue }
                let indent = line.prefix { $0 == " " }.count
                if indent <= 4, let m = matches(declaration, line) {
                    for group in 1...4 where m.range(at: group).location != NSNotFound {
                        current = String(line[Range(m.range(at: group), in: line)!]); break
                    }
                }
                if matches(destructive, line) != nil || (isProvider && matches(providerMutation, line) != nil) {
                    found["\(name).\(current)", default: []].append(Hit(file: file.lastPathComponent, line: index + 1))
                }
            }
        }
        return found
    }

    /// Nazwy `Plik.funkcja` w sekcji dokumentu zaczynającej się nagłówkiem `heading` (do następnego `## `).
    static func names(in document: String, section heading: String) -> Set<String> {
        guard let start = document.range(of: heading) else { return [] }
        let rest = document[start.upperBound...]
        let body = rest.range(of: "\n## ").map { rest[..<$0.lowerBound] } ?? rest
        let regex = try! NSRegularExpression(pattern: #"`([A-Z][\w+]*\.\w+)`"#)
        let text = String(body)
        return Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
            String(text[Range($0.range(at: 1), in: text)!])
        })
    }

    static func document(_ path: String) throws -> String {
        try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func everyDestructiveFunctionIsDocumented() throws {
        let found = try Self.auditDestructive()
        #expect(found["?"] == nil && !found.keys.contains { $0.hasSuffix(".?") }, "wywołanie poza funkcją: \(found.keys.filter { $0.hasSuffix(".?") })")
        // Polski oryginał sprawdzamy, gdy jest (kopia robocza bez `docs/pl` ma tylko plik angielski).
        let polish = "docs/pl/DESTRUCTIVE_ACTIONS.md"
        let hasPolish = FileManager.default.fileExists(atPath: Self.repo.appendingPathComponent(polish).path)
        for path in ["DESTRUCTIVE_ACTIONS.md"] + (hasPolish ? [polish] : []) {
            let documented = Self.names(in: try Self.document(path), section: "## Audit")
                .union(Self.names(in: try Self.document(path), section: "## Audyt"))
            let missing = Set(found.keys).subtracting(documented).sorted()
            let stale = documented.subtracting(found.keys).sorted()
            #expect(missing.isEmpty, "\(path): brak opisu dla \(missing.map { "\($0) (\(found[$0]!.map { "\($0.file):\($0.line)" }.joined(separator: ", ")))" })")
            #expect(stale.isEmpty, "\(path): nieaktualne wpisy (funkcja już nic nie zmienia albo zmieniła nazwę): \(stale)")
        }
    }

    struct Mutation: Decodable {
        let id: String
        let rule: String
        let file: String
        let find: String
        let replace: String
        let tests: String
        let covers: [String]
    }

    static func mutations() throws -> [Mutation] {
        try JSONDecoder().decode([Mutation].self, from: Data(contentsOf: repo.appendingPathComponent("Tests/mutations.json")))
    }

    @Test func everyDestructiveFunctionIsMutatedOrExplained() throws {
        let found = Set(try Self.auditDestructive().keys)
        let covered = Set(try Self.mutations().flatMap(\.covers))
        let explained = Self.names(in: try Self.document("DESTRUCTIVE_ACTIONS.md"), section: "## Not mutated, and why")
        let uncovered = found.subtracting(covered).subtracting(explained).sorted()
        #expect(uncovered.isEmpty, "bez mutacji i bez wyjaśnienia: \(uncovered)")
        #expect(covered.intersection(explained).isEmpty, "jednocześnie mutowane i „bez mutacji”: \(covered.intersection(explained).sorted())")
    }

    /// Mutacja musi trafiać dokładnie w jedno miejsce bieżącego kodu, inaczej narzędzie nic by nie sprawdziło.
    @Test func everyMutationStillMatchesTheCode() throws {
        let list = try Self.mutations()
        #expect(Set(list.map(\.id)).count == list.count, "powtórzony identyfikator mutacji")
        for m in list {
            let source = try String(contentsOf: Self.repo.appendingPathComponent(m.file), encoding: .utf8)
            #expect(source.components(separatedBy: m.find).count == 2, "\(m.id): tekst „find” musi wystąpić w \(m.file) dokładnie raz")
            #expect(m.find != m.replace && !m.tests.isEmpty && !m.rule.isEmpty, "\(m.id): niepełny wpis")
        }
    }

    /// Lista woluminów i szukanie istniejącego folderu czekają na każdy podłączony dysk, także sieciowy: w interfejsie tylko w tle.
    @Test func volumesAreNeverReadOnTheMainThread() throws {
        var problems: [String] = []
        for file in Self.swiftFiles(in: ["OpenCommander"]) {
            for (index, raw) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                guard let line = Self.code(raw), line.contains("Locations.mountedVolumes(") || line.contains("Locations.nearestExistingDirectory(") else { continue }
                if !line.contains("Task.detached") { problems.append("\(file.lastPathComponent):\(index + 1)") }
            }
        }
        #expect(problems.isEmpty, "odczyt woluminów na wątku głównym: \(problems)")
    }

    /// Kod interfejsu (wątek główny) nie pyta dysku przy budowaniu ścieżek: `standardizedFileURL` sprawdza istnienie
    /// skróconej ścieżki, `resolvingSymlinksInPath` czyta dowiązania, a `URL(fileURLWithPath:)` bez `isDirectory:`
    /// robi `stat`. Na zawieszonym woluminie sieciowym każde z nich zatrzymuje okno. Odczyty atrybutów — w tle.
    @Test func mainThreadCodeDoesNotWaitOnTheDisk() throws {
        let forbidden = try NSRegularExpression(pattern:
            #"standardizedFileURL|resolvingSymlinksInPath|URL\(fileURLWithPath: [^()]*(\([^()]*\))?[^()]*\)|attributesOfItem|destinationOfSymbolicLink|contentsOfDirectory"#)
        // Wyjątki: kod, który i tak działa poza wątkiem głównym, z uzasadnieniem.
        let allowed: [String: String] = [
            "InfoPanel.swift": "odczyt w `Task.detached` (`loadDetails`)",
            "ConflictSheet.swift": "`describe` wołane w `Task.detached`",
            "AppState.swift": "`fileExists` w `Task.detached` (dostępność ulubionych)",
            "UIFeatureSelfTest.swift": "samotest Debug: lista plików serwera testowego w `Task.detached`",
            "UIFeatureSelfTest+New.swift": "samotest Debug: lista folderu kopii w `Task.detached`",
        ]
        var problems: [String] = []
        let files = Self.swiftFiles(in: ["OpenCommander"]) + ["Models/PanelState.swift", "Models/PanelTabs.swift"].map {
            Self.repo.appendingPathComponent("Sources/OpenCommanderCore").appendingPathComponent($0)
        }
        for file in files where file.lastPathComponent != "UISelfTest.swift" {  // autotest Debug, dane tymczasowe
            for (index, raw) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                guard let line = Self.code(raw), let m = Self.matches(forbidden, line) else { continue }
                let hit = String(line[Range(m.range, in: line)!])
                if hit.hasPrefix("URL(fileURLWithPath:") && hit.contains("isDirectory:") { continue }
                if allowed[file.lastPathComponent] != nil && !hit.hasPrefix("URL(") && !hit.contains("standardized") { continue }
                problems.append("\(file.lastPathComponent):\(index + 1): \(hit)")
            }
        }
        #expect(problems.isEmpty, "API czekające na dysk w kodzie wątku głównego: \(problems)")
    }
}
