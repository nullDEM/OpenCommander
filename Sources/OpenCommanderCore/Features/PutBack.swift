import Foundation

/// „Odłóż z powrotem”: przenosi element z Kosza na pierwotne miejsce. Nigdy nie nadpisuje — gdy coś zajęło tę nazwę,
/// odmawia (`SafeRename`); brakujący folder nadrzędny jest odtwarzany (tylko foldery, bez plików).
public enum PutBack {
    public enum Failure: Error, LocalizedError, Equatable {
        case unknownOrigin(String)
        case occupied(String)
        public var errorDescription: String? {
            switch self {
            case .unknownOrigin(let n): return tr("Nie wiadomo, skąd pochodzi „\(n)” — przenieś go z Kosza ręcznie (np. w Finderze: Odłóż z powrotem).")
            case .occupied(let n): return tr("W pierwotnym miejscu jest już element o nazwie „\(n)” — nic nie zostało nadpisane.")
            }
        }
    }

    @discardableResult
    public static func run(_ trashed: URL, ledger: TrashLedger) throws -> URL {
        guard let original = ledger.original(of: trashed) else { throw Failure.unknownOrigin(trashed.lastPathComponent) }
        let parent = original.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        do {
            try SafeRename.move(trashed, to: original)
        } catch {
            if OperationError.map(error, item: original.lastPathComponent) == .nameExists(original.lastPathComponent) {
                throw Failure.occupied(original.lastPathComponent)
            }
            throw OperationError.map(error, item: trashed.lastPathComponent)
        }
        ledger.forget(trashed)
        return original
    }

    /// Folder Kosza użytkownika na dysku startowym.
    public static var userTrash: URL? { FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first }
}
