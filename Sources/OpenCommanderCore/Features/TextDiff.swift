import Foundation
import UniformTypeIdentifiers

/// Różnice między dwoma plikami tekstowymi, linia po linii (najdłuższy wspólny podciąg). Używane w oknie konfliktu,
/// żeby przed „Zastąp” było widać, czym różnią się wersje. Pomysł za Strata Files (MIT).
public enum TextDiff {
    public enum Kind: Sendable, Equatable { case same, removed, added }
    public struct Line: Sendable, Equatable {
        public let kind: Kind
        public let text: String
    }

    /// Limity: większe pliki nie są porównywane (okno konfliktu ma odpowiadać od razu).
    public static let maxBytes = 512 * 1024
    public static let maxLines = 4000

    public static func lines(_ old: String, _ new: String) -> [Line]? {
        let a = split(old), b = split(new)
        guard a.count <= maxLines, b.count <= maxLines else { return nil }
        // Wspólny początek i koniec poza tablicą LCS (zwykle większość pliku).
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        let am = Array(a[prefix..<(a.count - suffix)]), bm = Array(b[prefix..<(b.count - suffix)])
        let n = am.count, m = bm.count
        var table = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    table[i * (m + 1) + j] = am[i] == bm[j] ? table[(i + 1) * (m + 1) + j + 1] + 1
                        : max(table[(i + 1) * (m + 1) + j], table[i * (m + 1) + j + 1])
                }
            }
        }
        var out = a[..<prefix].map { Line(kind: .same, text: $0) }
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, am[i] == bm[j] { out.append(Line(kind: .same, text: am[i])); i += 1; j += 1 }
            else if j < m, i == n || table[i * (m + 1) + j + 1] >= table[(i + 1) * (m + 1) + j] { out.append(Line(kind: .added, text: bm[j])); j += 1 }
            else { out.append(Line(kind: .removed, text: am[i])); i += 1 }
        }
        out += a[(a.count - suffix)...].map { Line(kind: .same, text: $0) }
        return out
    }

    /// Plik tekstowy w granicach rozmiaru, czytany jako UTF-8 (albo Latin-1, gdy UTF-8 zawiedzie). Poza wątkiem głównym.
    public static func readText(_ url: URL) -> String? {
        guard url.isFileURL,
              let v = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey, .isRegularFileKey]),
              v.isRegularFile == true, (v.fileSize ?? .max) <= maxBytes,
              v.contentType?.conforms(to: .text) == true || v.contentType?.conforms(to: .sourceCode) == true,
              let data = try? Data(contentsOf: url) else { return nil }
        if data.contains(0) { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Skrót do okna konfliktu: różnice tylko wtedy, gdy oba pliki są tekstowe.
    public static func compareFiles(_ old: URL, _ new: URL) -> [Line]? {
        guard let a = readText(old), let b = readText(new) else { return nil }
        return lines(a, b)
    }

    private static func split(_ s: String) -> [String] {
        var parts = s.components(separatedBy: "\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }
}
