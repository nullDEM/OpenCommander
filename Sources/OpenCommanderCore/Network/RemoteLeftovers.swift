import Foundation

/// Szukanie na serwerze własnych plików tymczasowych po przerwanych wysyłkach (np. po zerwanym połączeniu albo awarii).
/// Tylko odczyt; usuwa je osobna, potwierdzana operacja.
public enum RemoteLeftovers {
    public struct Item: Identifiable, Equatable, Sendable {
        public let path: RemotePath
        public let size: Int64?
        public let modified: Date?
        /// Zapasowa kopia pliku zastępowanego w chwili przerwania — może być JEDYNĄ poprzednią wersją.
        public let isPreviousVersion: Bool
        public var id: String { path.string }

        /// Świeży plik może należeć do trwającej wysyłki (także z innego komputera).
        public func isRecent(now: Date = Date()) -> Bool { modified.map { now.timeIntervalSince($0) < 24 * 3600 } ?? true }
        public var isSafeToSuggest: Bool { !isPreviousVersion && !isRecent() }
    }

    public struct Result: Equatable, Sendable {
        public var items: [Item] = []
        public var folders = 0
        public var unreadable = 0
        public var truncated = false
        public init() {}
    }

    public static let maxFolders = 20_000

    public static func scan(_ provider: any FileProvider, root: RemotePath, recursive: Bool, maxFolders: Int = maxFolders,
                            progress: @Sendable (Int) -> Void = { _ in }) async throws -> Result {
        var out = Result()
        var queue = [root]
        while let dir = queue.popLast() {
            try Task.checkCancellation()
            if out.folders >= maxFolders { out.truncated = true; break }
            out.folders += 1
            progress(out.folders)
            let entries: [RemoteEntry]
            do { entries = try await provider.list(dir) } catch {
                if dir == root || error is CancellationError || (error as? NetworkError) == .cancelled || RemoteTransferEngine.isInterruption(error) { throw error }
                out.unreadable += 1; continue
            }
            for e in entries {
                guard let path = try? dir.appending(e.name) else { continue }
                if e.kind == .file, e.name.hasPrefix(TempJournal.tempPrefix) {
                    out.items.append(Item(path: path, size: e.size, modified: e.modified,
                                          isPreviousVersion: e.name.hasPrefix(TempJournal.tempPrefix + "old-")))
                } else if e.kind == .directory, recursive { queue.append(path) }
            }
        }
        out.items.sort { $0.path.string < $1.path.string }
        return out
    }
}
