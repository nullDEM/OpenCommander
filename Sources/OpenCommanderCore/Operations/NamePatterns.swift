import Darwin
import Foundation

/// Lista wzorców nazw (`*.jpg`, `node_modules`, `cache/`) — do pomijania plików w transferach i do zaznaczania.
/// Dopasowanie do samej nazwy, bez rozróżniania wielkości liter; ukośnik na końcu oznacza „tylko foldery”.
public struct NamePatterns: Equatable, Sendable {
    private struct Pattern: Equatable, Sendable { let glob: String; let foldersOnly: Bool }
    private let patterns: [Pattern]

    public static let none = NamePatterns("")
    public var isEmpty: Bool { patterns.isEmpty }

    /// Wzorce rozdzielone nowym wierszem, przecinkiem lub średnikiem.
    public init(_ text: String) {
        patterns = text.components(separatedBy: CharacterSet(charactersIn: "\n\r,;")).compactMap { raw in
            var p = raw.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
            let foldersOnly = p.hasSuffix("/")
            while p.hasSuffix("/") { p.removeLast() }
            return p.isEmpty ? nil : Pattern(glob: p, foldersOnly: foldersOnly)
        }
    }

    public func matches(_ name: String, isDirectory: Bool) -> Bool {
        guard !patterns.isEmpty else { return false }
        let n = name.precomposedStringWithCanonicalMapping
        return patterns.contains { (!$0.foldersOnly || isDirectory) && fnmatch($0.glob, n, FNM_CASEFOLD) == 0 }
    }
}
