import Foundation
import CryptoKit

/// Odczyt pliku OpenSSH `known_hosts` (tylko odczyt — plik nie jest nigdy zmieniany) do jawnego importu zaufania.
///
/// Obsługiwane: nazwy hostów i `[host]:port`, wiele nazw po przecinku, klucze ssh-ed25519, ssh-rsa, ecdsa-sha2-nistp256/384/521.
/// Pomijane (z powodem): nazwy zahaszowane (`|1|…`), wzorce (`*`, `?`, `!`), znaczniki `@cert-authority` i `@revoked`,
/// inne typy kluczy oraz wiersze uszkodzone.
public enum KnownHosts {
    public static let supportedKeyTypes: Set<String> = ["ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521"]

    public struct Skipped: Equatable, Sendable {
        public let line: Int
        public let reason: String
    }

    public struct ParseResult: Equatable, Sendable {
        public var keys: [HostKeyInfo] = []
        public var skipped: [Skipped] = []
    }

    public static func parse(_ text: String) -> ParseResult {
        var result = ParseResult()
        var seen = Set<String>()
        for (i, raw) in text.components(separatedBy: .newlines).enumerated() {
            let lineNo = i + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            var fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if let marker = fields.first, marker.hasPrefix("@") {
                result.skipped.append(Skipped(line: lineNo, reason: marker == "@revoked"
                    ? tr("klucz oznaczony jako unieważniony (@revoked)") : tr("certyfikaty urzędu (\(marker)) nie są obsługiwane")))
                continue
            }
            guard fields.count >= 3 else { result.skipped.append(Skipped(line: lineNo, reason: tr("niepełny wiersz"))); continue }
            let hostsField = fields.removeFirst(), type = fields.removeFirst(), b64 = fields.removeFirst()
            if hostsField.hasPrefix("|") {
                result.skipped.append(Skipped(line: lineNo, reason: tr("nazwa hosta zahaszowana — nie da się jej odczytać"))); continue
            }
            guard supportedKeyTypes.contains(type) else {
                result.skipped.append(Skipped(line: lineNo, reason: tr("nieobsługiwany typ klucza „\(type)”"))); continue
            }
            guard let blob = Data(base64Encoded: b64), blobKeyType(blob) == type else {
                result.skipped.append(Skipped(line: lineNo, reason: tr("uszkodzony klucz"))); continue
            }
            let fp = fingerprint(blob)
            for name in hostsField.split(separator: ",").map(String.init) {
                guard let (host, port) = hostAndPort(name) else {
                    result.skipped.append(Skipped(line: lineNo, reason: tr("wzorzec „\(name)” — importowane są tylko konkretne nazwy")))
                    continue
                }
                let info = HostKeyInfo(host: host, port: port, keyType: type, fingerprint: fp)
                let key = "\(host.lowercased()):\(port):\(type):\(fp)"
                if seen.insert(key).inserted { result.keys.append(info) }
            }
        }
        return result
    }

    /// Odcisk jak w OpenSSH: „SHA256:” + base64 (bez dopełnienia) skrótu binarnego klucza publicznego.
    public static func fingerprint(_ blob: Data) -> String {
        "SHA256:" + Data(SHA256.hash(data: blob)).base64EncodedString().replacingOccurrences(of: "=", with: "")
    }

    /// Typ zapisany na początku binarnego klucza (łańcuch SSH: 4 bajty długości + tekst).
    static func blobKeyType(_ blob: Data) -> String? {
        let b = [UInt8](blob)
        guard b.count >= 4 else { return nil }
        let n = Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
        guard n > 0, n <= 64, b.count >= 4 + n else { return nil }
        return String(bytes: b[4..<(4 + n)], encoding: .utf8)
    }

    static func hostAndPort(_ s: String) -> (String, Int)? {
        if s.contains("*") || s.contains("?") || s.hasPrefix("!") || s.isEmpty { return nil }
        if s.hasPrefix("[") {
            guard let close = s.firstIndex(of: "]") else { return nil }
            let host = String(s[s.index(after: s.startIndex)..<close])
            let rest = s[s.index(after: close)...]
            guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()), (1...65535).contains(port), !host.isEmpty else { return nil }
            return (host, port)
        }
        return (s, 22)
    }
}

extension TrustedHosts {
    public enum ImportStatus: Equatable, Sendable {
        case new
        case alreadyTrusted
        /// Aplikacja ufa INNEMU kluczowi tego samego typu — nie zastępujemy go importem.
        case conflict(existing: String)
    }

    public func importStatus(of info: HostKeyInfo) -> ImportStatus {
        let k = Self.key(info.host, info.port)
        guard let same = entries.first(where: { Self.key($0.host, $0.port) == k && $0.keyType == info.keyType }) else { return .new }
        return same.fingerprint == info.fingerprint ? .alreadyTrusted : .conflict(existing: same.fingerprint)
    }

    /// Dodaje klucze wybrane jawnie przez użytkownika z `known_hosts`. Host może mieć klucze kilku typów (tak jak w known_hosts);
    /// klucz tego samego typu z innym odciskiem nigdy nie jest zastępowany. Zwraca liczbę dodanych.
    @discardableResult
    public mutating func importKeys(_ keys: [HostKeyInfo], now: Date = Date()) -> Int {
        var added = 0
        for info in keys where importStatus(of: info) == .new {
            entries.append(Entry(host: info.host, port: info.port, keyType: info.keyType, fingerprint: info.fingerprint, trustedAt: now))
            added += 1
        }
        return added
    }
}
