import Foundation

/// Flaga systemowa „ukryty” (`UF_HIDDEN`) na pliku lub folderze. Plik jest „ukryty” także, gdy jego nazwa zaczyna się od
/// kropki — to osobna sprawa i jej nie ruszamy.
///
/// Pobierany z serwera element ma być widoczny tak jak na serwerze: o ukryciu decyduje wyłącznie kropka w nazwie.
/// Aplikacja nigdzie tej flagi nie ustawia, ale w folderach synchronizowanych z iCloud pojawiała się na całym pobranym
/// drzewie (które w trakcie pobierania leży pod nazwą z kropką), i to z opóźnieniem — dlatego zdejmujemy ją na końcu,
/// z całego drzewa, a nie przy tworzeniu pojedynczych plików. Zmienia tylko metadane elementów, które sami utworzyliśmy.
enum HiddenFlag {
    /// Zdejmuje `UF_HIDDEN` z elementu (bez podążania za dowiązaniem). Brak flagi lub błąd odczytu: nic nie robi.
    @discardableResult
    static func clear(at url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_flags & UInt32(UF_HIDDEN) != 0 else { return false }
        return lchflags(url.path, info.st_flags & ~UInt32(UF_HIDDEN)) == 0
    }

    /// To samo dla elementu i wszystkiego, co jest w środku (dowiązania nie są rozwijane).
    static func clearTree(at url: URL) {
        clear(at: url)
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in walker { clear(at: item) }
    }

    static func isSet(at url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(UF_HIDDEN) != 0
    }
}
