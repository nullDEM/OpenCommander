import Foundation

/// Tagi Findera (kolorowe etykiety): odczyt poza wątkiem głównym i zmiana na żądanie użytkownika
/// (pomysł za Strata Files, MIT). Zmiana tagu zmienia wyłącznie metadane pliku, nie jego zawartość.
public enum FileTags {
    /// Tagi wskazanych plików (tylko niepuste), według ścieżki. Przerwanie przez `isCancelled`.
    public static func read(_ urls: [URL], isCancelled: () -> Bool = { Task.isCancelled }) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (i, url) in urls.enumerated() {
            if i % 256 == 0, isCancelled() { break }
            if let tags = try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames, !tags.isEmpty { out[url.path] = tags }
        }
        return out
    }

    public static func tags(of url: URL) -> [String] {
        (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
    }

    public static func set(_ tags: [String], on url: URL) throws {
        try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    /// Przełącza tag: gdy mają go wszystkie wskazane elementy — zdejmuje, inaczej dodaje tam, gdzie go brak.
    /// Zwraca `true`, gdy tag został dodany.
    @discardableResult
    public static func toggle(_ tag: String, on urls: [URL]) throws -> Bool {
        let current = urls.map { tags(of: $0) }
        let allHave = !urls.isEmpty && current.allSatisfy { $0.contains(tag) }
        for (url, list) in zip(urls, current) {
            if allHave { try set(list.filter { $0 != tag }, on: url) }
            else if !list.contains(tag) { try set(list + [tag], on: url) }
        }
        return !allHave
    }
}
