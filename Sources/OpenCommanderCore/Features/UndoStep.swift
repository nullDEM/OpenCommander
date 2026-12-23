import Darwin
import Foundation

/// Cofnięcie zmiany nazwy lub przeniesienia na tym samym woluminie. To nie jest ogólne „cofnij wszystko”: element wraca
/// tylko wtedy, gdy to nadal ten sam plik, a jego dawne miejsce jest wolne. Nic nigdy nie jest nadpisywane.
public struct UndoStep: Identifiable, Equatable, Sendable {
    public struct Move: Equatable, Sendable {
        public let original: URL
        public let current: URL
        let device: Int32
        let inode: UInt64
    }
    public let id = UUID()
    public let title: String
    public let moves: [Move]

    private init(title: String, moves: [Move], isRetry: Bool = false) { self.title = title; self.moves = moves; self.isRetry = isRetry }

    /// Zapamiętuje tożsamość elementów po operacji. `nil`, gdy nie ma czego cofać.
    /// `movedFrom`: urządzenie woluminu sprzed przeniesienia sprawdza się po folderze źródłowym (między dyskami nie cofamy).
    public static func capture(_ title: String, _ pairs: [(from: URL, to: URL)]) -> UndoStep? {
        let moves = pairs.compactMap { p -> Move? in
            guard p.from.isFileURL, p.to.isFileURL, p.from.path != p.to.path, let now = identity(p.to),
                  let home = identity(p.from.deletingLastPathComponent()), home.device == now.device else { return nil }
            return Move(original: p.from, current: p.to, device: now.device, inode: now.inode)
        }
        return moves.isEmpty ? nil : UndoStep(title: title, moves: moves)
    }

    public struct Outcome: Equatable, Sendable {
        public var restored: [URL] = []
        public var failures: [String] = []
        /// Elementy, których nie udało się cofnąć, ale przeszkoda może zniknąć (odłączony dysk, zajęte miejsce).
        public var retry: UndoStep?
    }

    /// Krok ponawiany po nieudanej próbie. Druga porażka go zamyka, żeby nie zasłaniał wcześniejszych.
    public private(set) var isRetry = false

    public func run(journal: TempJournal? = nil) -> Outcome {
        var out = Outcome()
        var left: [Move] = []
        for m in moves.reversed() {
            let name = m.current.lastPathComponent
            let now = Self.identity(m.current)
            guard let now, now.device == m.device, now.inode == m.inode else {
                if now == nil { left.append(m) }   // mógł zniknąć razem z dyskiem; inny plik w tym miejscu to już koniec
                out.failures.append(tr("„\(name)” od tego czasu zniknął albo został zastąpiony innym plikiem.")); continue
            }
            let parent = m.original.deletingLastPathComponent()
            guard Self.identity(parent)?.isDirectory == true else {
                left.append(m)
                out.failures.append(tr("Folder „\(parent.lastPathComponent)” już nie istnieje, więc „\(name)” został na miejscu.")); continue
            }
            do {
                if parent.path == m.current.deletingLastPathComponent().path {
                    try FileService.rename(m.current, to: m.original.lastPathComponent, journal: journal)
                } else {
                    try SafeRename.move(m.current, to: m.original)
                }
                out.restored.append(m.original)
            } catch {
                left.append(m)
                out.failures.append(OperationError.map(error, item: m.original.lastPathComponent).localizedDescription)
            }
        }
        if !left.isEmpty, !isRetry { out.retry = UndoStep(title: title, moves: left.reversed(), isRetry: true) }
        return out
    }

    static func identity(_ url: URL) -> (device: Int32, inode: UInt64, isDirectory: Bool)? {
        var i = stat()
        guard lstat(url.path, &i) == 0 else { return nil }
        return (i.st_dev, i.st_ino, i.st_mode & S_IFMT == S_IFDIR)
    }
}
