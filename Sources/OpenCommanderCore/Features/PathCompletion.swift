import Foundation

/// Wpisywanie ścieżki (pasek „Przejdź do”): rozwinięcie tekstu do adresu i podpowiedzi folderów.
/// Pomysł za Strata Files (MIT): poza pełną ścieżką działa `~/…`, ścieżka względna wobec bieżącego folderu oraz
/// skrót „nazwa-folderu/reszta”, gdzie nazwa pasuje do jednego ze znanych miejsc (ulubione, ostatnie).
/// Funkcje czytające dysk wołaj poza wątkiem głównym.
public enum PathCompletion {
    /// Tekst → adres (bez sprawdzania istnienia). `nil` dla pustego tekstu.
    public static func expand(_ text: String, relativeTo base: URL, home: URL = Locations.home) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let path: String
        if t == "~" { path = home.path }
        else if t.hasPrefix("~/") { path = home.path + "/" + t.dropFirst(2) }
        else if t.hasPrefix("/") { path = t }
        else { path = base.path + "/" + t }
        return URL(fileURLWithPath: PathSpelling.standardizedPath(path), isDirectory: true)
    }

    /// Folder, do którego prowadzi tekst: wprost, a gdy taki nie istnieje — przez nazwę znanego miejsca
    /// (pierwszy człon tekstu porównany z nazwą folderu, bez wielkości liter i diakrytyków).
    public static func resolve(_ text: String, relativeTo base: URL, places: [URL], home: URL = Locations.home) -> URL? {
        guard let direct = expand(text, relativeTo: base, home: home) else { return nil }
        if isDirectory(direct) { return direct }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.hasPrefix("/"), !t.hasPrefix("~") else { return nil }
        let parts = t.split(separator: "/", omittingEmptySubsequences: true)
        guard let first = parts.first else { return nil }
        let key = FileFilter.fold(String(first))
        for place in places where FileFilter.fold(place.lastPathComponent) == key {
            var url = place
            for p in parts.dropFirst() { url = url.appendingPathComponent(String(p), isDirectory: true) }
            let candidate = PathSpelling.standardized(url)
            if isDirectory(candidate) { return candidate }
        }
        return nil
    }

    /// Podpowiedzi: podfoldery folderu z tekstu zaczynające się od wpisanego fragmentu (potem zawierające go),
    /// a dla tekstu bez „/” także pasujące znane miejsca. Ukryte foldery tylko, gdy fragment zaczyna się od kropki.
    public static func suggestions(for text: String, relativeTo base: URL, places: [URL],
                                   home: URL = Locations.home, limit: Int = 12) -> [URL] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var folder: URL
        var fragment: String
        if t.isEmpty {
            folder = base; fragment = ""
        } else if t.hasSuffix("/") || t == "~" {
            guard let u = expand(t, relativeTo: base, home: home) else { return [] }
            folder = u; fragment = ""
        } else {
            guard let u = expand(t, relativeTo: base, home: home) else { return [] }
            folder = u.deletingLastPathComponent(); fragment = u.lastPathComponent
        }
        if !isDirectory(folder), let resolved = resolve(t.hasSuffix("/") ? t : (t as NSString).deletingLastPathComponent,
                                                        relativeTo: base, places: places, home: home) {
            folder = resolved
        }
        let key = FileFilter.fold(fragment)
        var starts: [URL] = [], contains: [URL] = []
        for child in subfolders(of: folder, includeHidden: fragment.hasPrefix(".")) {
            let name = FileFilter.fold(child.lastPathComponent)
            if key.isEmpty || name.hasPrefix(key) { starts.append(child) } else if name.contains(key) { contains.append(child) }
        }
        var result = starts.sorted(by: byName) + contains.sorted(by: byName)
        if !t.contains("/"), !t.hasPrefix("~"), !key.isEmpty {
            let known = places.filter { FileFilter.fold($0.lastPathComponent).contains(key) }
            for p in known where !result.contains(where: { $0.path == p.path }) { result.append(p) }
        }
        return Array(result.prefix(limit))
    }

    static func isDirectory(_ url: URL) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    private static func byName(_ a: URL, _ b: URL) -> Bool {
        a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
    }

    private static func subfolders(of folder: URL, includeHidden: Bool) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                      options: includeHidden ? [] : [.skipsHiddenFiles]) else { return [] }
        return urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isDirectory == true, v.isPackage != true else { return nil }
            return URL(fileURLWithPath: PathSpelling.standardizedPath(folder.path + "/" + u.lastPathComponent), isDirectory: true)
        }
    }
}

/// Dopasowanie „rozmyte” dla palety poleceń: znaki zapytania muszą wystąpić w kandydacie w tej kolejności.
/// Wyższy wynik = lepsze dopasowanie (prefiks, początki słów, ciągłe fragmenty, krótszy tekst).
public enum FuzzyMatch {
    public static func score(_ query: String, _ candidate: String) -> Int? {
        let q = Array(FileFilter.fold(query.trimmingCharacters(in: .whitespaces)))
        guard !q.isEmpty else { return 0 }
        let c = Array(FileFilter.fold(candidate))
        var score = 0, qi = 0, previous = -2
        for (i, ch) in c.enumerated() where qi < q.count && ch == q[qi] {
            var s = 1
            if i == 0 { s += 8 }
            else if !c[i - 1].isLetter && !c[i - 1].isNumber { s += 5 }   // początek słowa
            if previous == i - 1 { s += 4 }                               // ciągłość
            score += s; previous = i; qi += 1
        }
        guard qi == q.count else { return nil }
        if String(c).hasPrefix(String(q)) { score += 15 }
        else if String(c).contains(String(q)) { score += 6 }
        return score * 100 - min(c.count, 99)
    }
}
