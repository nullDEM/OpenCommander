import Foundation

/// Import listy serwerów z FileZilli (`sitemanager.xml`) i z `~/.ssh/config`. Pliki są tylko czytane.
/// Hasła z FileZilli są pomijane już w parserze — nigdy nie trafiają do wyniku ani do profilu.
public enum ServerImport {
    public struct Candidate: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public var profile: ConnectionProfile
        /// Uwagi dla użytkownika (np. co zmieniono względem oryginału).
        public var notes: [String] = []
        public static func == (a: Candidate, b: Candidate) -> Bool { a.id == b.id }
    }
    public struct Result: Sendable {
        public var servers: [Candidate] = []
        public var skipped: [String] = []
    }

    public static func parse(_ data: Data, userName: String = NSUserName()) -> Result {
        let head = String(decoding: data.prefix(512), as: UTF8.self)
        return head.contains("<FileZilla") || head.contains("<?xml") ? fileZilla(data) : sshConfig(String(decoding: data, as: UTF8.self), userName: userName)
    }

    /// Czy taki serwer jest już na liście (adres, port, użytkownik i protokół).
    public static func isDuplicate(_ p: ConnectionProfile, of existing: [ConnectionProfile]) -> Bool {
        existing.contains { $0.proto == p.proto && $0.host.lowercased() == p.host.lowercased() && $0.port == p.port && $0.username == p.username }
    }

    // MARK: FileZilla

    public static func fileZilla(_ data: Data) -> Result {
        let d = FileZillaReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = d
        parser.parse()
        var out = Result()
        for s in d.servers {
            let host = s["Host"] ?? "", name = s["Name"] ?? host
            guard !host.isEmpty else { out.skipped.append(tr("„\(name)”: brak adresu serwera")); continue }
            var notes: [String] = []
            var p = ConnectionProfile(name: name.isEmpty ? host : name, proto: .sftp, host: host, username: s["User"] ?? "", initialPath: remoteDir(s["RemoteDir"]))
            switch s["Protocol"] ?? "0" {
            case "1": p.proto = .sftp
            case "3": p.proto = .ftps; p.ftpsMode = .implicit
            case "4", "0": p.proto = .ftps
            case "6":
                p.proto = .ftps
                notes.append(tr("W FileZilli bez szyfrowania. Ustawiono FTPS — jeśli serwer go nie obsługuje, zmień protokół w edycji połączenia."))
            default: out.skipped.append(tr("„\(name)”: nieobsługiwany protokół")); continue
            }
            p.port = s["Port"].flatMap(Int.init) ?? ConnectionProfile.defaultPort(p.proto, ftpsMode: p.ftpsMode)
            switch s["Logontype"] ?? "1" {
            case "0" where p.proto != .sftp: p.auth = .anonymous
            case "5":
                p.auth = .privateKey; p.keyFilePath = s["Keyfile"]
                if (s["Keyfile"] ?? "").lowercased().hasSuffix(".ppk") { notes.append(tr("Klucz w formacie PuTTY (.ppk) trzeba przekonwertować na OpenSSH.")) }
            default: p.auth = .password; notes.append(tr("Hasło nie jest importowane — aplikacja zapyta przy łączeniu."))
            }
            append(p, notes, to: &out)
        }
        if parser.parserError != nil && d.servers.isEmpty { out.skipped.append(tr("plik nie jest poprawnym XML")) }
        return out
    }

    /// `1 0 4 home 3 ola` → `/home/ola` (typ, długość prefiksu, potem pary długość–nazwa).
    static func remoteDir(_ s: String?) -> String {
        guard let s, s.hasPrefix("1 0 ") else { return "" }
        var rest = s.dropFirst(4), out = ""
        while let space = rest.firstIndex(of: " "), let n = Int(rest[..<space]), n > 0 {
            let start = rest.index(after: space)
            guard let end = rest.index(start, offsetBy: n, limitedBy: rest.endIndex) else { return "" }
            out += "/" + rest[start..<end]
            rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
        }
        return out
    }

    private static func append(_ p: ConnectionProfile, _ notes: [String], to out: inout Result) {
        if let problem = p.validationError() { out.skipped.append("„\(p.name)”: \(problem)") } else { out.servers.append(Candidate(profile: p, notes: notes)) }
    }

    private final class FileZillaReader: NSObject, XMLParserDelegate {
        /// Tylko te pola są w ogóle zbierane — bez `Pass`.
        static let wanted: Set<String> = ["Host", "Port", "Protocol", "Logontype", "User", "Name", "RemoteDir", "Keyfile"]
        var servers: [[String: String]] = []
        private var current: [String: String]?
        private var field: String?

        func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if e == "Server" { current = [:]; field = nil } else { field = current != nil && Self.wanted.contains(e) ? e : nil }
        }
        func parser(_ parser: XMLParser, foundCharacters s: String) { if let field { current?[field, default: ""] += s } }
        func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            field = nil
            if e == "Server", let c = current { servers.append(c.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }); current = nil }
        }
    }

    // MARK: ~/.ssh/config

    public static func sshConfig(_ text: String, userName: String) -> Result {
        var out = Result()
        var blocks: [(patterns: [String], options: [String: String])] = [(["*"], [:])]   // wiersze przed pierwszym `Host`
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let cut = line.firstIndex(where: { $0 == " " || $0 == "\t" || $0 == "=" }) else { continue }
            let key = line[..<cut].lowercased()
            let value = line[cut...].trimmingCharacters(in: CharacterSet(charactersIn: " \t=")).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            switch key {
            case "host": blocks.append((value.split(whereSeparator: \.isWhitespace).map(String.init), [:]))
            case "match": blocks.append(([], [:])); out.skipped.append(tr("blok „Match” nie jest obsługiwany"))
            case "include": out.skipped.append(tr("„Include \(value)” nie jest wczytywane — wybierz ten plik osobno"))
            default: if blocks[blocks.count - 1].options[key] == nil { blocks[blocks.count - 1].options[key] = value }   // jak w ssh: wygrywa pierwsza wartość
            }
        }
        for b in blocks.dropFirst() {
            for alias in b.patterns where !alias.contains(where: { "*?!".contains($0) }) {
                func option(_ k: String) -> String? {
                    for x in blocks where x.patterns.contains(where: { !$0.hasPrefix("!") && NamePatterns($0).matches(alias, isDirectory: false) })
                        && !x.patterns.contains(where: { $0.hasPrefix("!") && NamePatterns(String($0.dropFirst())).matches(alias, isDirectory: false) }) {
                        if let v = x.options[k] { return v }
                    }
                    return nil
                }
                if option("proxyjump").map({ $0.lowercased() != "none" }) == true || option("proxycommand") != nil {
                    out.skipped.append(tr("„\(alias)”: połączenie przez serwer pośredni (ProxyJump) nie jest obsługiwane")); continue
                }
                let host = (option("hostname") ?? alias).replacingOccurrences(of: "%h", with: alias)
                var p = ConnectionProfile(name: alias, proto: .sftp, host: host, port: option("port").flatMap(Int.init), username: option("user") ?? userName, initialPath: "")
                var notes: [String] = []
                if let key = option("identityfile") { p.auth = .privateKey; p.keyFilePath = key }
                else { notes.append(tr("Brak klucza w konfiguracji — ustawiono logowanie hasłem.")) }
                append(p, notes, to: &out)
            }
        }
        return out
    }
}
