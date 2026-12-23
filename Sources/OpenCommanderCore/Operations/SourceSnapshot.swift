import Darwin
import Foundation

/// Stan źródła sprzed kopiowania. Przy przenoszeniu między woluminami usuwamy **tylko to, co było w nim na początku**
/// i się nie zmieniło: plik dopisany lub zmieniony w trakcie kopiowania mógł nie trafić do kopii.
struct SourceSnapshot: Equatable {
    struct Item: Equatable {
        let isDirectory: Bool
        let size: Int64
        let seconds: Int
        let nanoseconds: Int
    }
    /// Ścieżka względem źródła (`""` — samo źródło) → stan. Data folderu się nie liczy: zmiany w folderze widać po jego zawartości.
    private(set) var items: [String: Item] = [:]

    /// `nil`, gdy choć jednego elementu nie da się odczytać. Dowiązania nie są rozwijane.
    static func capture(_ root: URL) -> SourceSnapshot? {
        var out = SourceSnapshot()
        var queue = [""]
        while let relative = queue.popLast() {
            let path = relative.isEmpty ? root.path : root.path + "/" + relative
            guard let item = item(path) else { return nil }
            out.items[relative] = item
            guard item.isDirectory else { continue }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
            queue += names.map { relative.isEmpty ? $0 : relative + "/" + $0 }
        }
        return out
    }

    private static func item(_ path: String) -> Item? {
        var i = stat()
        guard lstat(path, &i) == 0 else { return nil }
        let dir = i.st_mode & S_IFMT == S_IFDIR
        return Item(isDirectory: dir, size: dir ? 0 : Int64(i.st_size),
                    seconds: dir ? 0 : i.st_mtimespec.tv_sec, nanoseconds: dir ? 0 : i.st_mtimespec.tv_nsec)
    }

    /// Ustawienia widoku Findera powstają same przy przeglądaniu folderu — ich zmiana nie jest zmianą danych.
    private var relevant: [String: Item] { items.filter { !($0.key as NSString).lastPathComponent.elementsEqual(".DS_Store") } }

    func isUnchanged(at root: URL) -> Bool { Self.capture(root)?.relevant == relevant }

    /// Usuwa ze źródła wyłącznie elementy z tego stanu, od najgłębszych. Folder, w którym w ostatniej chwili pojawiło się
    /// coś nowego, zostaje (`rmdir` nie usuwa niepustego folderu) i zgłaszany jest błąd. Gdy część już zniknęła: `Partial`.
    func removeOriginal(at root: URL) throws {
        var removed = 0
        do { try removeItems(at: root, removed: &removed) } catch {
            if removed == 0 { throw error }
            throw Partial(reason: error is Changed ? tr("część plików zmieniła się w trakcie i ich nowe wersje są tylko w dawnym miejscu") : error.localizedDescription)
        }
    }

    private func removeItems(at root: URL, removed: inout Int) throws {
        for relative in items.keys.sorted(by: >) {   // dziecko („a/b”) zawsze przed rodzicem („a”)
            let path = relative.isEmpty ? root.path : root.path + "/" + relative
            guard let expected = items[relative] else { continue }
            guard let now = Self.item(path) else { if errno == ENOENT { continue }; throw Self.error(path) }
            if expected.isDirectory {
                // `.DS_Store` mógł powstać w trakcie; bez niego `rmdir` uznałby folder za niepusty.
                if items[relative.isEmpty ? ".DS_Store" : relative + "/.DS_Store"] == nil { unlink(path + "/.DS_Store") }
                guard rmdir(path) == 0 else { throw Self.error(path) }
                removed += 1
            } else {
                guard now == expected || (path as NSString).lastPathComponent == ".DS_Store" else { throw Changed() }
                guard unlink(path) == 0 else { throw Self.error(path) }
                removed += 1
            }
        }
    }

    struct Changed: LocalizedError {
        var errorDescription: String? { tr("oryginał zmienił się w trakcie przenoszenia, więc został na miejscu (nowe lub zmienione pliki mogły nie trafić do kopii)") }
    }

    /// Usuwanie przerwało się w połowie: w dawnym miejscu została tylko reszta oryginału.
    struct Partial: Error { let reason: String }

    private static func error(_ path: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
    }
}
