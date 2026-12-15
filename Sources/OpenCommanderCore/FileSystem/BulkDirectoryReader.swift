import Darwin
import Foundation
import UniformTypeIdentifiers

/// Szybkie listowanie folderu przez `getattrlistbulk`: jedno wywołanie systemowe zwraca nazwy, typy, rozmiary, daty
/// i flagi całej partii wpisów (zamiast osobnego zapytania o każdy plik). Pomysł za Strata Files (MIT,
/// github.com/cristipufu/strata-files, `IndexScanner`); kod napisany od nowa.
///
/// Wynik musi być identyczny z `DirectoryLister.makeEntry` (porównanie w testach i w `OCBench`). Dlatego wpisy,
/// których typu nie da się ustalić z samych atrybutów — dowiązania, aliasy, foldery z rozszerzeniem lub bitem pakietu,
/// punkty montowania, gniazda itp. — są oznaczane jako `needsFullRead` i czytane starą ścieżką.
enum BulkDirectoryReader {
    struct Raw {
        let name: String
        let isDirectory: Bool
        let size: Int64
        let modificationDate: Date
        let hidden: Bool
        /// Typ ze zwykłego rozszerzenia (pliki) albo `.folder` (zwykłe foldery); `nil` gdy potrzebny pełny odczyt.
        let contentType: UTType?
        /// Punkt montowania innego woluminu (np. `/Volumes/…`) — skanery drzew nie schodzą do środka.
        var isMountPoint = false
        var needsFullRead: Bool { contentType == nil }
    }

    private static let bufferSize = 256 * 1024

    /// Foldery zawierające firmlinki (z `/usr/share/firmlinks`), w postaci ścieżek, jakie widzi panel.
    static let firmlinkParents: Set<String> = {
        var parents: Set<String> = ["/"]
        if let text = try? String(contentsOfFile: "/usr/share/firmlinks", encoding: .utf8) {
            for line in text.split(separator: "\n") {
                guard let path = line.split(separator: "\t").first, path.hasPrefix("/") else { continue }
                var parent = (String(path) as NSString).deletingLastPathComponent
                // Te same foldery bywają widziane też przez /private (np. /private/var) — dodajemy obie postaci.
                while true {
                    parents.insert(parent)
                    if parent == "/" { break }
                    parent = (parent as NSString).deletingLastPathComponent
                }
            }
        }
        return parents
    }()

    /// Stałe `ATTR_*` są importowane raz jako `Int32`, raz jako `UInt32` — sprowadzamy je do jednego typu.
    private static func bits<T: BinaryInteger>(_ value: T) -> attrgroup_t { attrgroup_t(truncatingIfNeeded: value) }

    /// Czyta folder partiami. Zwraca `nil`, gdy `getattrlistbulk` nie zadziałał (np. system plików go nie wspiera) —
    /// wtedy wołający używa zwykłego listowania, które zgłosi ewentualny błąd tak jak dotąd.
    static func read(_ directory: URL, isCancelled: () -> Bool) -> [Raw]? {
        // Foldery z firmlinkami (/, /usr, /System/Library…): `getattrlistbulk` widzi atrapy z woluminu systemowego
        // zamiast folderów z woluminu danych (inne daty) — tam zostaje zwykłe listowanie.
        if firmlinkParents.contains(directory.path) { return nil }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = bits(ATTR_CMN_RETURNED_ATTRS) | bits(ATTR_CMN_NAME) | bits(ATTR_CMN_ERROR)
            | bits(ATTR_CMN_OBJTYPE) | bits(ATTR_CMN_MODTIME) | bits(ATTR_CMN_FNDRINFO) | bits(ATTR_CMN_ACCESSMASK) | bits(ATTR_CMN_FLAGS)
        request.dirattr = bits(ATTR_DIR_MOUNTSTATUS)
        request.fileattr = bits(ATTR_FILE_DATALENGTH)

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }
        var result: [Raw] = []
        var types: [String: UTType?] = [:]   // typ według rozszerzenia: zapytanie do systemu raz na rozszerzenie
        while true {
            if isCancelled() { return result }
            let count = getattrlistbulk(fd, &request, buffer, bufferSize, UInt64(FSOPT_PACK_INVAL_ATTRS))
            if count < 0 { return nil }
            if count == 0 { return result }
            var entry = buffer
            for _ in 0..<count {
                let length = Int(entry.loadUnaligned(as: UInt32.self))
                if let raw = parse(entry, types: &types) { result.append(raw) } else { return nil }
                entry += length
            }
        }
    }

    /// Układ wpisu (z `FSOPT_PACK_INVAL_ATTRS` każde żądane pole jest obecne, w kolejności bitów, wyrównane do 4 B):
    /// długość, zwrócone atrybuty, błąd, nazwa, typ, czas modyfikacji, FinderInfo, prawa dostępu, flagi, [stan montowania], [długość danych].
    private static func parse(_ base: UnsafeMutableRawPointer, types: inout [String: UTType?]) -> Raw? {
        var p = base + MemoryLayout<UInt32>.size
        let returned = p.loadUnaligned(as: attribute_set_t.self)
        p += MemoryLayout<attribute_set_t>.size
        let error = p.loadUnaligned(as: UInt32.self)
        p += MemoryLayout<UInt32>.size
        if error != 0 { return nil }  // wpis, którego nie da się odczytać — niech zwykłe listowanie zdecyduje

        let nameRef = p.loadUnaligned(as: attrreference_t.self)
        let namePtr = (p + Int(nameRef.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
        guard let name = String(validatingCString: namePtr) else { return nil }
        p += MemoryLayout<attrreference_t>.size

        let objType = p.loadUnaligned(as: fsobj_type_t.self)
        p += MemoryLayout<fsobj_type_t>.size
        let mtime = p.loadUnaligned(as: timespec.self)
        p += MemoryLayout<timespec>.size
        let finderInfo = p.loadUnaligned(as: (UInt64, UInt64, UInt64, UInt64).self)
        p += 32
        let mode = p.loadUnaligned(as: UInt32.self)
        p += MemoryLayout<UInt32>.size
        let flags = p.loadUnaligned(as: UInt32.self)
        p += MemoryLayout<UInt32>.size

        guard returned.commonattr & bits(ATTR_CMN_MODTIME) != 0 else { return nil }
        // Ta sama arytmetyka co Foundation (od epoki odniesienia), żeby daty były identyczne co do bitu.
        let date = Date(timeIntervalSinceReferenceDate: TimeInterval(mtime.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate
                        + TimeInterval(mtime.tv_nsec) / 1.0e9)
        let hasMountStatus = returned.dirattr & bits(ATTR_DIR_MOUNTSTATUS) != 0
        // fdFlags: bajty 8–9 FinderInfo, big-endian. kIsAlias = 0x8000, kHasBundle = 0x2000.
        let fdFlags = withUnsafeBytes(of: finderInfo) { UInt16($0[8]) << 8 | UInt16($0[9]) }
        let hidden = flags & UInt32(UF_HIDDEN) != 0 || name.hasPrefix(".")

        switch Int(objType) {
        case Int(VDIR.rawValue):
            // Bez stanu montowania nie wiemy, czy to punkt montowania — wtedy pełny odczyt.
            let mountStatus = hasMountStatus ? p.loadUnaligned(as: UInt32.self) : UInt32(DIR_MNTSTATUS_MNTPOINT)
            let simple = !name.hasPrefix(".") && (name as NSString).pathExtension.isEmpty && fdFlags & 0x2000 == 0 && mountStatus & UInt32(DIR_MNTSTATUS_MNTPOINT) == 0
            var raw = Raw(name: name, isDirectory: true, size: 0, modificationDate: date, hidden: hidden,
                          contentType: simple ? .folder : nil)
            raw.isMountPoint = hasMountStatus && mountStatus & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
            return raw
        case Int(VREG.rawValue):
            if hasMountStatus { p += MemoryLayout<UInt32>.size }  // atrybut folderów — u plików zwykle nieobecny
            guard returned.fileattr & bits(ATTR_FILE_DATALENGTH) != 0 else {
                return Raw(name: name, isDirectory: false, size: 0, modificationDate: date, hidden: hidden, contentType: nil)
            }
            let size = p.loadUnaligned(as: off_t.self)
            let ext = (name as NSString).pathExtension
            var type: UTType?
            if fdFlags & 0x8000 != 0 || name.hasPrefix(".") {
                // Alias Findera albo nazwa z kropką na początku (system traktuje „.DS_Store” jak rozszerzenie): pełny odczyt.
                type = nil
            } else if ext.isEmpty {
                // Bez rozszerzenia system rozpoznaje tylko plik wykonywalny (bit x) albo „dane”.
                type = returned.commonattr & bits(ATTR_CMN_ACCESSMASK) != 0 ? (mode & 0o111 != 0 ? .unixExecutable : .data) : nil
            } else if let cached = types[ext] {
                type = cached
            } else {
                type = UTType(filenameExtension: ext); types[ext] = type
            }
            return Raw(name: name, isDirectory: false, size: Int64(size), modificationDate: date, hidden: hidden,
                       contentType: type)
        default:  // dowiązania, gniazda, FIFO, urządzenia
            return Raw(name: name, isDirectory: false, size: 0, modificationDate: date, hidden: hidden, contentType: nil)
        }
    }
}
