import SwiftUI
import OpenCommanderCore

/// Porównanie folderów obu paneli (nazwa, rodzaj, rozmiar, data — bez czytania zawartości) i kopiowanie różnic.
struct CompareSheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var diff: FolderDiff?
    @State private var loading = true
    @State private var failure: String?
    @State private var selection = Set<ComparisonItem.ID>()
    @State private var filter: Filter = .all
    @State private var left = URL(fileURLWithPath: "/", isDirectory: true)
    @State private var right = URL(fileURLWithPath: "/", isDirectory: true)
    @State private var syncMode: SyncMode = .leftToRight
    @State private var showPlan = false
    @State private var confirmSync = false
    @State private var scanned = 0
    @State private var task: Task<Void, Never>?

    private var withServer: Bool { left.isRemoteLocation || right.isRemoteLocation }
    private func path(_ u: URL) -> String { u.remoteLocation.map { "\(state.serverName(for: u)): \($0.path.string)" } ?? u.path }

    private var plan: Result<SyncPlan, Error>? {
        guard let diff else { return nil }
        return Result { try FolderSync.plan(diff, mode: syncMode) }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Wszystkie", onlyLeft = "Tylko lewy", onlyRight = "Tylko prawy", differs = "Różnią się"
        var id: String { rawValue }
    }

    private var shown: [ComparisonItem] {
        guard let diff else { return [] }
        switch filter {
        case .all: return diff.items
        case .onlyLeft: return diff.items.filter { $0.state == .onlyLeft }
        case .onlyRight: return diff.items.filter { $0.state == .onlyRight }
        case .differs: return diff.items.filter { $0.state == .differs }
        }
    }
    private var chosen: [ComparisonItem] { shown.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Porównanie folderów").font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Label(path(left), systemImage: "arrow.left.square").lineLimit(1).truncationMode(.head)
                Label(path(right), systemImage: "arrow.right.square").lineLimit(1).truncationMode(.head)
            }
            .font(.callout).foregroundStyle(.secondary)

            Picker("Pokaż", selection: $filter) {
                ForEach(Filter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()

            ZStack {
                Table(shown, selection: $selection) {
                    TableColumn("Ścieżka") { item in
                        Label(item.relativePath, systemImage: item.isDirectory ? "folder" : "doc")
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .width(min: 160, ideal: 300)
                    TableColumn("Stan") { item in
                        switch item.state {
                        case .onlyLeft: Text("tylko po lewej").foregroundStyle(.blue)
                        case .onlyRight: Text("tylko po prawej").foregroundStyle(.purple)
                        case .differs: Text("różni się").foregroundStyle(.orange)
                        }
                    }
                    .width(min: 90, ideal: 110)
                    TableColumn("Lewy") { Text(describe($0.leftSize, $0.leftDate)).foregroundStyle(.secondary).lineLimit(1) }
                    TableColumn("Prawy") { Text(describe($0.rightSize, $0.rightDate)).foregroundStyle(.secondary).lineLimit(1) }
                }
                if loading { ProgressView { Text(scanned > 0 ? "Porównuję… (folderów: \(scanned))" : "Porównuję…") } }
                else if let failure { Text(failure).foregroundStyle(.red).multilineTextAlignment(.center).padding() }
                else if shown.isEmpty { Text(emptyText).foregroundStyle(.secondary).multilineTextAlignment(.center).padding() }
            }
            .frame(minHeight: 260)

            if let diff {
                Text(tr("Takie same: \(diff.identical) · różnice: \(diff.items.count)")
                     + (diff.skipped > 0 ? tr(" · pominięto \(diff.skipped) (dowiązania lub brak dostępu)") : "")
                     + (diff.truncated ? tr(" · wynik obcięty — zawęź foldery") : ""))
                    .font(.caption).foregroundStyle(.secondary)
                if withServer {
                    Text("Porównanie nie czyta treści plików. Plik o tym samym rozmiarze uznaje za taki sam, chyba że wersja na tym Macu jest nowsza (nowsza data na serwerze: \(diff.serverLater), brak wiarygodnej daty: \(diff.sizeOnly)).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            syncSection
            HStack {
                Button("Kopiuj zaznaczone →") { copy(from: left, to: right, items: chosen.filter { $0.state != .onlyRight }) }
                    .disabled(chosen.filter { $0.state != .onlyRight }.isEmpty)
                    .help("Kopiuje zaznaczone z lewego folderu do prawego. Przy różnicach zapyta o konflikt — nic nie jest nadpisywane bez Twojej decyzji.")
                Button("← Kopiuj zaznaczone") { copy(from: right, to: left, items: chosen.filter { $0.state != .onlyLeft }) }
                    .disabled(chosen.filter { $0.state != .onlyLeft }.isEmpty)
                Spacer()
                Button("Odśwież") { load() }.disabled(loading)
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 520)
        .onAppear {
            left = state.left.location; right = state.right.location
            if left.isRemoteLocation { syncMode = .rightToLeft }   // z serwerem domyślnie wysyłamy zmiany z Maca
            load()
        }
        .onDisappear { task?.cancel() }
        .connectionPrompts(state, topLevel: false)
    }

    /// Synchronizacja całego porównania: plan do obejrzenia przed wykonaniem; nic nie jest kasowane (zastępowane → Kosz).
    @ViewBuilder private var syncSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Picker("Synchronizacja", selection: $syncMode) {
                        ForEach(withServer ? FolderSync.serverModes : SyncMode.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 360)
                    Spacer()
                    Button("Synchronizuj…") { confirmSync = true }
                        .disabled(!canSync)
                }
                switch plan {
                case .some(.success(let p)):
                    Text(summary(p)).font(.caption).foregroundStyle(.secondary)
                    if !p.isEmpty || !p.conflicts.isEmpty {
                        DisclosureGroup("Plan (\(p.changeCount) zmian, \(p.conflicts.count) pominiętych)", isExpanded: $showPlan) {
                            planList(p)
                        }
                        .font(.caption)
                    }
                case .some(.failure(let error)):
                    Text(error.localizedDescription).font(.caption).foregroundStyle(.orange)
                case .none:
                    EmptyView()
                }
            }
        }
        .confirmationDialog("Wykonać synchronizację?", isPresented: $confirmSync, titleVisibility: .visible) {
            Button("Synchronizuj") {
                if case .success(let p)? = plan { state.runSync(p, left: left, right: right); dismiss() }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            if case .success(let p)? = plan { Text(summary(p) + "\n\n" + (replacesOnServer(p) ? tr("Zmienione pliki zastąpią wersje na serwerze. Serwer nie ma Kosza — poprzednich wersji nie da się przywrócić.") + "\n" : "") + tr("Zastępowane wersje i usuwane w trybie lustra elementy trafią do Kosza. Konflikty bez jednoznacznej decyzji zostaną pominięte.")) }
        }
    }

    private func replacesOnServer(_ p: SyncPlan) -> Bool { (right.isRemoteLocation && !p.toRight.isEmpty) || (left.isRemoteLocation && !p.toLeft.isEmpty) }

    private var canSync: Bool {
        guard !loading, case .success(let p)? = plan else { return false }
        return !p.isEmpty
    }

    private func summary(_ p: SyncPlan) -> String {
        var parts: [String] = []
        if !p.toRight.isEmpty { parts.append(tr("→ do prawego: \(p.toRight.count)")) }
        if !p.toLeft.isEmpty { parts.append(tr("← do lewego: \(p.toLeft.count)")) }
        if !p.trashRight.isEmpty { parts.append(tr("do Kosza po prawej: \(p.trashRight.count)")) }
        if !p.trashLeft.isEmpty { parts.append(tr("do Kosza po lewej: \(p.trashLeft.count)")) }
        if !p.conflicts.isEmpty { parts.append(tr("pominięte konflikty: \(p.conflicts.count)")) }
        return parts.isEmpty ? tr("Nic do zrobienia w tym trybie.") : parts.joined(separator: " · ")
    }

    private func planList(_ p: SyncPlan) -> some View {
        let rows: [(String, String, Color)] =
            p.toRight.map { ("→", $0, .blue) } + p.toLeft.map { ("←", $0, .purple) }
            + p.trashRight.map { ("🗑 P", $0, .red) } + p.trashLeft.map { ("🗑 L", $0, .red) }
            + p.conflicts.map { ("⚠︎", "\($0.path) — \($0.reason)", .orange) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rows.prefix(500).enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 6) {
                        Text(r.0).foregroundStyle(r.2).frame(width: 30, alignment: .leading)
                        Text(r.1).lineLimit(1).truncationMode(.middle)
                    }
                }
                if rows.count > 500 { Text("…oraz \(rows.count - 500) kolejnych").foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 140)
    }

    /// „Takie same” tylko wtedy, gdy porównanie objęło wszystko; pominięte elementy oznaczają wynik niepełny.
    private var emptyText: String {
        guard let diff, diff.items.isEmpty else { return tr("Brak pozycji w tym widoku.") }
        if diff.skipped > 0 || diff.truncated { return tr("Nie znaleziono różnic w tym, co udało się porównać — wynik jest niepełny (zob. uwagę poniżej).") }
        return tr("Foldery są takie same.")
    }

    private func describe(_ size: Int64?, _ date: Date?) -> String {
        guard size != nil || date != nil else { return "—" }
        let s = size.map { ProgressFormat.bytes($0) } ?? ""
        let d = date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
        return [s, d].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() {
        task?.cancel()
        loading = true; selection = []; failure = nil; scanned = 0
        let l = left, r = right
        task = Task {
            do {
                if let server = r.remoteLocation ?? l.remoteLocation {
                    let provider = try await state.connections.provider(for: server.connectionID)
                    diff = try await FolderComparison.compareWithServer(left: l, right: r, provider: provider, exclusions: state.prefs.exclusions) { n in
                        Task { @MainActor in scanned = n }
                    }
                } else {
                    diff = try await FolderComparison.compare(left: l, right: r)
                }
            } catch is CancellationError {
                diff = nil
            } catch {
                diff = nil
                if Task.isCancelled { return }
                if let id = (r.remoteLocation ?? l.remoteLocation)?.connectionID { state.connections.noteFailure(id, error) }
                failure = tr("Nie udało się porównać folderów: \(error.localizedDescription)")
            }
            if !Task.isCancelled { loading = false }
        }
    }

    private func copy(from: URL, to: URL, items: [ComparisonItem]) {
        state.copyDifferences(items, from: from, to: to)
        dismiss()
    }
}
