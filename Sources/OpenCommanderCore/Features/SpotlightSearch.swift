import CoreServices
import Foundation

/// Wyszukiwanie przez indeks Spotlight (nazwa i treść plików) w obrębie folderu. Aplikacja sama nie czyta zawartości:
/// pyta indeks systemu. Woluminy bez indeksu (np. sieciowe) zwracają pusty wynik — wtedy zostaje zwykłe szukanie po nazwie.
public enum SpotlightSearch {
    public static let defaultLimit = 2000

    /// Tekst użytkownika jako literał w zapytaniu MDQuery: znaki specjalne poprzedzone `\`, bez możliwości wstrzyknięcia
    /// dodatkowych warunków (cudzysłów kończyłby literał).
    public static func escape(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "\\", "\"", "*", "?", "'": out.append("\\"); out.append(ch)
            case "\n", "\r", "\t": out.append(" ")
            default: out.append(ch)
            }
        }
        return out
    }

    public static func queryString(for text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let q = escape(t)
        return "(kMDItemTextContent == \"*\(q)*\"cdw || kMDItemFSName == \"*\(q)*\"cdw)"
    }

    public static func search(root: URL, text: String, showHidden: Bool, limit: Int = defaultLimit) async throws -> RecursiveSearch.Result {
        let task = Task.detached(priority: .userInitiated) { try searchSync(root: root, text: text, showHidden: showHidden, limit: limit) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    public static func searchSync(root: URL, text: String, showHidden: Bool, limit: Int = defaultLimit) throws -> RecursiveSearch.Result {
        guard let qs = queryString(for: text), let query = MDQueryCreate(kCFAllocatorDefault, qs as CFString, nil, nil) else {
            return RecursiveSearch.Result(entries: [], truncated: false)
        }
        MDQuerySetSearchScope(query, [root.path] as CFArray, 0)
        MDQuerySetMaxCount(query, limit + 1)
        try Task.checkCancellation()
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            return RecursiveSearch.Result(entries: [], truncated: false)
        }
        try Task.checkCancellation()
        let count = MDQueryGetResultCount(query)
        let fm = FileManager()
        var entries: [FileEntry] = []
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for i in 0..<min(count, limit) {
            if i % 200 == 0 { try Task.checkCancellation() }
            guard let raw = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, path.hasPrefix(base) else { continue }
            let rel = path.dropFirst(base.count)
            if !showHidden && rel.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            let url = URL(fileURLWithPath: PathSpelling.standardizedPath(root.path + "/" + rel), isDirectory: false)
            if let e = DirectoryLister.makeEntry(url, fm: fm) { entries.append(e) }
        }
        return RecursiveSearch.Result(entries: entries, truncated: count > limit)
    }
}
