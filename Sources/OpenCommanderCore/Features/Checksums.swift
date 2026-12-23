import Foundation

/// Sumy SHA-256: liczenie i sprawdzanie z plikiem sum (`shasum`, `sha256sum` albo format BSD).
public enum Checksums {
    public static func sha256(_ url: URL) async throws -> String {
        let stop = StopFlag()
        let task = Task.detached(priority: .userInitiated) { try DuplicateFinder.hash(url, stop: stop) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel(); stop.set() }
    }

    public struct Expected: Equatable, Sendable { public let hash: String; public let name: String? }

    public static func isHash(_ s: String) -> Bool { s.count == 64 && s.allSatisfy { $0.isASCII && $0.isHexDigit } }

    /// Wiersze „skrót  nazwa”, „skrót *nazwa”, „SHA256 (nazwa) = skrót” albo sam skrót. Pozostałe są pomijane.
    public static func parse(_ text: String) -> [Expected] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if isHash(line) { return Expected(hash: line.lowercased(), name: nil) }
            if line.uppercased().hasPrefix("SHA256 ("), let close = line.range(of: ") = ", options: .backwards) {
                let hash = String(line[close.upperBound...])
                let name = String(line[line.index(line.startIndex, offsetBy: 8)..<close.lowerBound])
                return isHash(hash) ? Expected(hash: hash.lowercased(), name: name) : nil
            }
            let hash = String(line.prefix(64))
            guard isHash(hash), line.dropFirst(64).first?.isWhitespace == true else { return nil }
            var name = line.dropFirst(65)
            if let f = name.first, f == " " || f == "*" { name = name.dropFirst() }
            return name.isEmpty ? nil : Expected(hash: hash.lowercased(), name: String(name))
        }
    }

    public enum Status: Equatable, Sendable { case ok, mismatch, missing, invalidName }

    /// Plik sum jest niezaufany: nazwa nie może wyjść poza folder, w którym leży.
    public static func file(named name: String, nextTo sums: URL) -> URL? {
        let parts = name.hasPrefix("./") ? String(name.dropFirst(2)) : name
        guard !parts.hasPrefix("/"), !parts.split(separator: "/").contains("..") , !parts.isEmpty else { return nil }
        return sums.deletingLastPathComponent().appendingPathComponent(parts, isDirectory: false)
    }

    public static func verify(_ e: Expected, nextTo sums: URL) async throws -> Status {
        // Sam skrót bez nazwy: plik nazywa się jak plik sum bez rozszerzenia („obraz.iso.sha256” → „obraz.iso”).
        guard let url = file(named: e.name ?? sums.deletingPathExtension().lastPathComponent, nextTo: sums) else { return .invalidName }
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        return try await sha256(url) == e.hash ? .ok : .mismatch
    }
}
