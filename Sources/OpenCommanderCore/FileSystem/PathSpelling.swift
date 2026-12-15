import Foundation

/// Jedna postać ścieżki lokalnej **bez pytania dysku**. `standardizedFileURL` sprawdza na dysku, czy skrócona postać
/// (`/private/var` → `/var`) istnieje, a `URL(fileURLWithPath:)` bez `isDirectory` robi `stat` — na zawieszonym woluminie
/// sieciowym oba potrafią zatrzymać wątek główny. Pomysł za Strata Files (MIT, `PathSpelling`); kod napisany od nowa.
///
/// Zasady: usuwa `.`, puste składniki i końcowy ukośnik, rozwija `..` tekstowo (bez rozwijania dowiązań — tak jak
/// nawigacja „w górę” panelu) i skraca stałe dowiązania systemu `/private/{tmp,var,etc}` do `/tmp`, `/var`, `/etc`.
public enum PathSpelling {
    private static let privateRoots = ["tmp", "var", "etc"]

    public static func standardizedPath(_ path: String) -> String {
        guard path.hasPrefix("/") else { return path }  // ścieżki względne zostawiamy bez zmian
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        if parts.count >= 2, parts[0] == "private", privateRoots.contains(String(parts[1])) { parts.removeFirst() }
        return "/" + parts.joined(separator: "/")
    }

    /// Adres lokalny w jednej postaci; zachowuje informację, czy to folder (bez `stat`). Adresy nieplikowe bez zmian.
    public static func standardized(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let path = standardizedPath(url.path)
        return URL(fileURLWithPath: path, isDirectory: url.hasDirectoryPath || path == "/")
    }
}
