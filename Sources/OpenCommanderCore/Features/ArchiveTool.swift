import Darwin
import Foundation

/// Archiwa: przeglądanie zawartości, rozpakowywanie i pakowanie do ZIP (pomysł za Strata Files, MIT).
/// Korzysta wyłącznie z narzędzi systemu: `bsdtar` (libarchive: ZIP, TAR, GZ/BZ2/XZ, 7z, RAR, ISO, CAB…), `ditto` i `zip`.
///
/// Bezpieczeństwo: `bsdtar` bez `-P` odrzuca ścieżki absolutne i `..` oraz nie zapisuje przez dowiązania prowadzące
/// poza cel; rozpakowanie trafia najpierw do własnego folderu tymczasowego (dziennik `TempJournal`), a do celu
/// przechodzi przez `SafeRename` pod wolną nazwą — nic nie jest nadpisywane. Atrybut kwarantanny archiwum
/// (pobranego z internetu) jest przenoszony na rozpakowane pliki.
public enum ArchiveTool {
    public static let extensions: Set<String> = [
        "zip", "tar", "tgz", "tbz", "tbz2", "txz", "gz", "bz2", "xz", "7z", "rar", "iso", "cab", "jar", "apk", "ipa",
        "whl", "cpio", "xar", "lzma",
    ]

    public static func isArchive(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }

    public struct Entry: Identifiable, Hashable, Sendable {
        public let path: String
        public let isDirectory: Bool
        public let size: Int64?
        public var id: String { path }
    }

    public enum Failure: Error, LocalizedError, Equatable {
        case tool(String)
        case mixedFolders
        public var errorDescription: String? {
            switch self {
            case .tool(let message): return message.isEmpty ? tr("Narzędzie archiwizujące zgłosiło błąd.") : message
            case .mixedFolders: return tr("Do jednego archiwum można spakować tylko elementy z jednego folderu.")
            }
        }
    }

    // MARK: - Przeglądanie

    public static let listLimit = 50_000

    public static func list(_ archive: URL) async throws -> [Entry] {
        let out = try await run("/usr/bin/tar", ["-tvf", archive.path], environment: listingEnvironment)
        var result: [Entry] = []
        for line in out.split(separator: "\n").prefix(listLimit) {
            if let e = parseListing(String(line)) { result.append(e) }
        }
        return result
    }

    /// Wiersz `bsdtar -tv`: prawa, dowiązania, właściciel, grupa, rozmiar, miesiąc, dzień, godzina|rok, ścieżka.
    /// Aplikacja uruchomiona z Findera nie ma ustawień językowych powłoki, a `tar` zapisuje wtedy polskie litery jako `\305\274`.
    /// Układ dat zostaje angielski, bo na nim opiera się `parseListing`.
    static var listingEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = nil; env["LANG"] = "C"; env["LC_TIME"] = "C"; env["LC_CTYPE"] = "UTF-8"
        return env
    }

    static func parseListing(_ line: String) -> Entry? {
        var fields: [Substring] = []
        var rest = Substring(line)
        for _ in 0..<8 {
            rest = rest.drop { $0 == " " }
            guard let end = rest.firstIndex(of: " ") else { return nil }
            fields.append(rest[..<end]); rest = rest[end...]
        }
        rest = rest.dropFirst()   // jedna spacja przed nazwą
        guard !rest.isEmpty else { return nil }
        var name = String(rest)
        if let arrow = name.range(of: " -> "), fields[0].hasPrefix("l") { name = String(name[..<arrow.lowerBound]) }
        let isDir = fields[0].hasPrefix("d") || name.hasSuffix("/")
        if name.hasSuffix("/") { name.removeLast() }
        return Entry(path: name, isDirectory: isDir, size: isDir ? nil : Int64(fields[4]))
    }

    // MARK: - Rozpakowywanie

    /// Nazwa bez rozszerzeń archiwum: „projekt.tar.gz” → „projekt”.
    public static func baseName(_ archive: URL) -> String {
        var name = archive.lastPathComponent
        for _ in 0..<2 {
            let ext = (name as NSString).pathExtension.lowercased()
            guard !ext.isEmpty, extensions.contains(ext) || ext == "tar" else { break }
            name = (name as NSString).deletingPathExtension
        }
        return name.isEmpty ? tr("Archiwum") : name
    }

    /// Rozpakowuje do `destination`. Jeden element na najwyższym poziomie archiwum trafia wprost (pod wolną nazwą),
    /// wiele — do nowego folderu nazwanego jak archiwum. Zwraca adres wyniku.
    public static func extract(_ archive: URL, into destination: URL, journal: TempJournal? = nil) async throws -> URL {
        let fm = FileManager.default
        let tmp = destination.appendingPathComponent("\(TempJournal.tempPrefix)\(UUID().uuidString)", isDirectory: true)
        journal?.register(.init(tmp: tmp.path, kind: .copy))
        defer { journal?.unregister(tmpPath: tmp.path) }
        do {
            try fm.createDirectory(at: tmp, withIntermediateDirectories: false)
            _ = try await run("/usr/bin/tar", ["-xf", archive.path, "-C", tmp.path])
            let top = try fm.contentsOfDirectory(atPath: tmp.path).filter { $0 != ".DS_Store" && $0 != "__MACOSX" }
            let result: URL
            if top.count == 1 {
                let item = tmp.appendingPathComponent(top[0])
                result = try moveToFreeName(item, in: destination, name: top[0])
                try? fm.removeItem(at: tmp)   // własny folder tymczasowy (najwyżej śmieci systemowe archiwum)
            } else {
                result = try moveToFreeName(tmp, in: destination, name: baseName(archive))
            }
            copyQuarantine(from: archive, to: result)
            return result
        } catch {
            try? fm.removeItem(at: tmp)   // wyłącznie nasz folder tymczasowy
            throw error
        }
    }

    // MARK: - Pakowanie

    /// Pakuje elementy jednego folderu do ZIP w `destination` („nazwa.zip” albo „Archiwum.zip”, pod wolną nazwą).
    public static func compress(_ items: [URL], into destination: URL, journal: TempJournal? = nil) async throws -> URL {
        guard let first = items.first else { throw Failure.tool(tr("Brak elementów do spakowania.")) }
        let parent = first.deletingLastPathComponent().path
        guard items.allSatisfy({ $0.deletingLastPathComponent().path == parent }) else { throw Failure.mixedFolders }
        let fm = FileManager.default
        let tmp = destination.appendingPathComponent("\(TempJournal.tempPrefix)\(UUID().uuidString).zip")
        journal?.register(.init(tmp: tmp.path, kind: .copy))
        defer { journal?.unregister(tmpPath: tmp.path) }
        do {
            if items.count == 1 {
                // `--keepParent` tylko dla folderu: przy pojedynczym pliku dołożyłby do archiwum folder, w którym ten plik leży.
                var isFolder: ObjCBool = false
                fm.fileExists(atPath: first.path, isDirectory: &isFolder)
                _ = try await run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc"] + (isFolder.boolValue ? ["--keepParent"] : []) + [first.path, tmp.path])
            } else {
                _ = try await run("/usr/bin/zip", ["-r", "-y", "-q", tmp.path, "--"] + items.map(\.lastPathComponent),
                                  cwd: URL(fileURLWithPath: parent, isDirectory: true))
            }
            let name = (items.count == 1 ? first.lastPathComponent : tr("Archiwum")) + ".zip"
            return try moveToFreeName(tmp, in: destination, name: name)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    // MARK: - Pomocnicze

    /// „nazwa”, „nazwa 2”, „nazwa 3”… (rozszerzenie zostaje na końcu). Przeniesienie przez `SafeRename`: gdy nazwa
    /// zostanie zajęta w ostatniej chwili, próbujemy następnej zamiast nadpisać.
    static func moveToFreeName(_ item: URL, in folder: URL, name: String) throws -> URL {
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        for n in 1...500 {
            let candidate = n == 1 ? name : (ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            let target = folder.appendingPathComponent(candidate)
            if (try? FileManager.default.attributesOfItem(atPath: target.path)) != nil { continue }
            do { try SafeRename.move(item, to: target); return target }
            catch { if OperationError.map(error, item: candidate) == .nameExists(candidate) { continue }; throw error }
        }
        throw OperationError.nameExists(name)
    }

    static func copyQuarantine(from archive: URL, to result: URL) {
        let key = "com.apple.quarantine"
        let size = getxattr(archive.path, key, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return }
        var value = [UInt8](repeating: 0, count: size)
        guard getxattr(archive.path, key, &value, size, 0, XATTR_NOFOLLOW) == size else { return }
        var paths = [result.path]
        if let walker = FileManager.default.enumerator(atPath: result.path) {
            while let rel = walker.nextObject() as? String { paths.append(result.path + "/" + rel) }
        }
        for path in paths { _ = setxattr(path, key, value, size, 0, XATTR_NOFOLLOW) }
    }

    /// Uruchamia narzędzie systemowe; anulowanie zadania kończy proces. Zwraca standardowe wyjście.
    static func run(_ tool: String, _ args: [String], cwd: URL? = nil, environment: [String: String]? = nil) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        if let cwd { process.currentDirectoryURL = cwd }
        if let environment { process.environment = environment }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    do { try process.run() } catch { cont.resume(throwing: error); return }
                    // Czytanie przed `waitUntilExit`: pełny bufor potoku zablokowałby proces.
                    let errData = DispatchQueue(label: "oc.archive.stderr")
                    var errBytes = Data()
                    errData.async { errBytes = err.fileHandleForReading.readDataToEndOfFile() }
                    let data = out.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    errData.sync {}
                    if process.terminationReason == .uncaughtSignal { cont.resume(throwing: CancellationError()); return }
                    guard process.terminationStatus == 0 else {
                        let message = String(decoding: errBytes, as: UTF8.self)
                            .split(separator: "\n").prefix(3).joined(separator: " ")
                        cont.resume(throwing: Failure.tool(message)); return
                    }
                    cont.resume(returning: String(decoding: data, as: UTF8.self))
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
