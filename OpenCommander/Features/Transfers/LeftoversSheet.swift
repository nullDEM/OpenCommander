import SwiftUI
import OpenCommanderCore

/// Własne pliki tymczasowe, które zostały na serwerze po przerwanych wysyłkach. Usuwanie dopiero po potwierdzeniu.
struct LeftoversSheet: View {
    let state: AppState
    let root: URL
    @Environment(\.dismiss) private var dismiss
    @State private var recursive = true
    @State private var result: RemoteLeftovers.Result?
    @State private var folders = 0
    @State private var error: String?
    @State private var chosen: Set<String> = []
    @State private var confirming = false

    private var location: RemoteLocation? { root.remoteLocation }
    private var server: String { state.serverName(for: root) }
    private var items: [RemoteLeftovers.Item] { result?.items ?? [] }
    private var selected: [RemoteLeftovers.Item] { items.filter { chosen.contains($0.id) } }
    private func resumable(_ i: RemoteLeftovers.Item) -> Bool {
        PartialTransfers.shared.entries.contains { $0.direction == .upload && $0.part == i.path.string && $0.connectionID == location?.connectionID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Resztki po przerwanych wysyłkach").font(.headline)
            Text(verbatim: "\(server) · \(location?.path.string ?? "")").font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Toggle("Szukaj także w podfolderach", isOn: $recursive)
            ZStack {
                List {
                    ForEach(items) { i in
                        Toggle(isOn: Binding(get: { chosen.contains(i.id) }, set: { if $0 { chosen.insert(i.id) } else { chosen.remove(i.id) } })) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text(verbatim: i.path.string).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(verbatim: i.size.map { ProgressFormat.bytes($0) } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                                }
                                if let note = note(i) { Text(note).font(.caption).foregroundStyle(.orange) }
                            }
                        }
                    }
                }
                if result == nil, error == nil { ProgressView { Text("Przeszukano folderów: \(folders)") } }
                else if let error { Text(verbatim: error).foregroundStyle(.red).padding() }
                else if items.isEmpty { Text("Nie ma żadnych resztek.").foregroundStyle(.secondary) }
            }
            .frame(minHeight: 200)
            if let r = result, r.unreadable > 0 || r.truncated {
                Text("Wynik może być niepełny: części folderów nie dało się odczytać albo jest ich za dużo.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Usuń zaznaczone z serwera…", role: .destructive) { confirming = true }.disabled(selected.isEmpty)
            }
        }
        .padding(20).frame(width: 640, height: 440)
        .connectionPrompts(state, topLevel: false)
        .task(id: recursive) { await scan() }
        .confirmationDialog("Trwale usunąć zaznaczone pliki z serwera?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Usuń z serwera", role: .destructive) {
                if let id = location?.connectionID { state.deleteLeftovers(selected, connectionID: id) }
                dismiss()
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Serwer: \(server)\nFolder: \(location?.path.string ?? "")\nElementy: \(Polish.items(selected.count)) (\(ProgressFormat.bytes(selected.compactMap(\.size).reduce(0, +))))\n\nTo NIE jest Kosz — usunięcia nie da się cofnąć.")
        }
    }

    private func note(_ i: RemoteLeftovers.Item) -> LocalizedStringKey? {
        if i.isPreviousVersion { return "Poprzednia wersja zastępowanego pliku — może być jedyną kopią. Sprawdź, zanim usuniesz." }
        if resumable(i) { return "Tę wysyłkę można jeszcze wznowić." }
        if i.isRecent() { return "Plik jest świeży lub bez daty — może należeć do trwającej wysyłki." }
        return nil
    }

    private func scan() async {
        result = nil; error = nil; chosen = []; folders = 0
        guard let location else { return }
        do {
            let provider = try await state.connections.provider(for: location.connectionID)
            let r = try await RemoteLeftovers.scan(provider, root: location.path, recursive: recursive) { n in
                if n % 10 == 0 { Task { @MainActor in folders = n } }
            }
            result = r
            chosen = Set(r.items.filter { $0.isSafeToSuggest && !resumable($0) }.map(\.id))
        } catch {
            if Task.isCancelled { return }
            state.connections.noteFailure(location.connectionID, error)
            self.error = ConnectionManager.networkError(error, secrets: []).localizedDescription
        }
    }
}
