import Foundation

/// Synchronizacja dwóch folderów na podstawie porównania (pomysł za Strata Files, MIT). Plan jest czystą funkcją —
/// interfejs pokazuje go przed wykonaniem, a testy sprawdzają go bez dotykania dysku.
///
/// Zasady bezpieczeństwa: nic nie jest kasowane — zastępowany plik i nadmiarowe elementy w trybie lustra trafiają
/// do Kosza; konflikt, którego nie da się rozstrzygnąć (ta sama data, inny rozmiar; folder kontra plik; w trybie
/// jednokierunkowym nowszy plik po stronie docelowej), jest pomijany i pokazywany, a nie nadpisywany.
public enum SyncMode: String, CaseIterable, Identifiable, Sendable {
    /// Lewy → prawy: brakujące i nowsze pliki z lewej trafiają na prawo.
    case leftToRight
    /// Prawy → lewy.
    case rightToLeft
    /// W obie strony: brakujące kopiowane na drugą stronę, przy różnicy wygrywa nowszy plik.
    case bothWays
    /// Lustro lewego: prawy staje się kopią lewego (różniące się zastępowane, nadmiarowe → Kosz).
    case mirrorLeft
    /// Lustro prawego.
    case mirrorRight

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .leftToRight: return tr("Lewy → prawy (uzupełnij)")
        case .rightToLeft: return tr("Prawy → lewy (uzupełnij)")
        case .bothWays: return tr("W obie strony (nowszy wygrywa)")
        case .mirrorLeft: return tr("Lustro: prawy jak lewy")
        case .mirrorRight: return tr("Lustro: lewy jak prawy")
        }
    }
}

public struct SyncPlan: Sendable, Equatable {
    /// Elementy do skopiowania z lewego do prawego (ścieżki względne).
    public var toRight: [String] = []
    public var toLeft: [String] = []
    /// Elementy, które w trybie lustra trafią do Kosza.
    public var trashRight: [String] = []
    public var trashLeft: [String] = []
    /// Pominięte, z powodem — wymagają decyzji użytkownika.
    public var conflicts: [(path: String, reason: String)] = []

    public var isEmpty: Bool { toRight.isEmpty && toLeft.isEmpty && trashRight.isEmpty && trashLeft.isEmpty }
    public var changeCount: Int { toRight.count + toLeft.count + trashRight.count + trashLeft.count }

    public static func == (a: SyncPlan, b: SyncPlan) -> Bool {
        a.toRight == b.toRight && a.toLeft == b.toLeft && a.trashRight == b.trashRight && a.trashLeft == b.trashLeft
            && a.conflicts.map(\.path) == b.conflicts.map(\.path)
    }
}

public enum FolderSync {
    public enum Refusal: Error, Equatable, LocalizedError {
        case truncated
        public var errorDescription: String? {
            tr("Porównanie jest obcięte (za dużo różnic) — synchronizacja na niepełnym obrazie mogłaby pominąć lub zastąpić niewłaściwe pliki. Zawęź foldery.")
        }
    }

    public static func plan(_ diff: FolderDiff, mode: SyncMode) throws -> SyncPlan {
        guard !diff.truncated else { throw Refusal.truncated }
        var plan = SyncPlan()
        for item in diff.items {
            let path = item.relativePath
            switch item.state {
            case .onlyLeft:
                switch mode {
                case .leftToRight, .bothWays, .mirrorLeft: plan.toRight.append(path)
                case .mirrorRight: plan.trashLeft.append(path)
                case .rightToLeft: break
                }
            case .onlyRight:
                switch mode {
                case .rightToLeft, .bothWays, .mirrorRight: plan.toLeft.append(path)
                case .mirrorLeft: plan.trashRight.append(path)
                case .leftToRight: break
                }
            case .differs:
                // Folder po jednej stronie, plik po drugiej: rozmiar folderu jest nieznany (nil).
                if item.leftSize == nil || item.rightSize == nil {
                    plan.conflicts.append((path, tr("po jednej stronie folder, po drugiej plik"))); continue
                }
                let newer = newerSide(item)
                let undecided = item.leftDate == nil || item.rightDate == nil ? tr("inny rozmiar, a serwer nie podaje wiarygodnej daty") : tr("ta sama data, inny rozmiar")
                switch mode {
                case .mirrorLeft: plan.toRight.append(path)
                case .mirrorRight: plan.toLeft.append(path)
                case .leftToRight:
                    if newer == .left { plan.toRight.append(path) }
                    else { plan.conflicts.append((path, newer == .right ? tr("po prawej jest nowsza wersja") : undecided)) }
                case .rightToLeft:
                    if newer == .right { plan.toLeft.append(path) }
                    else { plan.conflicts.append((path, newer == .left ? tr("po lewej jest nowsza wersja") : undecided)) }
                case .bothWays:
                    switch newer {
                    case .left: plan.toRight.append(path)
                    case .right: plan.toLeft.append(path)
                    case nil: plan.conflicts.append((path, undecided))
                    }
                }
            }
        }
        return plan
    }

    enum Side { case left, right }

    static func newerSide(_ item: ComparisonItem) -> Side? {
        guard let l = item.leftDate, let r = item.rightDate else { return nil }
        if abs(l.timeIntervalSince(r)) <= FolderComparison.dateTolerance { return nil }
        return l > r ? .left : .right
    }

    /// Tryby dostępne, gdy jedna strona jest na serwerze: tylko uzupełnianie w jednym kierunku. Lustro usuwałoby
    /// pliki z serwera bez Kosza, a „nowszy wygrywa” zależałoby od zegara serwera.
    public static let serverModes: [SyncMode] = [.leftToRight, .rightToLeft]

    /// `base/ścieżka/względna` także dla adresów serwera (`appendingPathComponent` koduje znaki inaczej niż `RemoteLocation`).
    public static func child(_ base: URL, _ relative: String, isDirectory: Bool = false) -> URL {
        guard let server = RemoteLocation(url: base) else { return isDirectory ? base.appendingPathComponent(relative, isDirectory: true) : base.appendingPathComponent(relative) }
        return RemoteLocation(connectionID: server.connectionID, path: RemotePath(parsing: server.path.string + "/" + relative)).url
    }

    /// Operacje realizujące plan: kopie grupowane według folderu nadrzędnego (zachowują strukturę), z decyzją
    /// „zastąp” dla konfliktów nazw (stara wersja → Kosz), oraz przeniesienie nadmiarowych elementów do Kosza.
    public static func operations(for plan: SyncPlan, left: URL, right: URL) -> [FileOperation] {
        func copies(_ paths: [String], from: URL, to: URL) -> [FileOperation] {
            let grouped = Dictionary(grouping: paths) { ($0 as NSString).deletingLastPathComponent }
            return grouped.sorted { $0.key < $1.key }.map { parent, group in
                FileOperation(kind: .copy, sources: group.sorted().map { child(from, $0) },
                              destination: parent.isEmpty ? to : child(to, parent, isDirectory: true),
                              conflictPolicy: .replace)
            }
        }
        var ops = copies(plan.toRight, from: left, to: right) + copies(plan.toLeft, from: right, to: left)
        // Serwer nie ma Kosza: plan z usuwaniem nigdy nie zamienia się tam w operację.
        if !plan.trashRight.isEmpty, !right.isRemoteLocation { ops.append(FileOperation(kind: .trash, sources: plan.trashRight.sorted().map { right.appendingPathComponent($0) })) }
        if !plan.trashLeft.isEmpty, !left.isRemoteLocation { ops.append(FileOperation(kind: .trash, sources: plan.trashLeft.sorted().map { left.appendingPathComponent($0) })) }
        return ops
    }
}
