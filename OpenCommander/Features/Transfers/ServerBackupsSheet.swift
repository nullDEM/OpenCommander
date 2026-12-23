import SwiftUI
import AppKit
import OpenCommanderCore

/// Zapisane kopie „folder na serwerze → folder z datą na tym Macu”.
struct ServerBackupsSheet: View {
    let state: AppState
    @Bindable var prefs: Preferences
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var folder: URL?

    private var source: RemoteLocation? { [state.activePanel, state.otherPanel].lazy.compactMap(\.location.remoteLocation).first }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kopie serwera").font(.headline)
            Text("Każda kopia trafia do nowego folderu z datą. Pliki bez zmian (ten sam rozmiar i data) są brane z poprzedniej udanej kopii, więc pobierane są tylko zmiany. Starych kopii aplikacja nigdy nie usuwa.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if prefs.backups.isEmpty {
                Text("Nie ma jeszcze żadnej kopii.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90)
            } else {
                List { ForEach(prefs.backups) { row($0) } }.frame(minHeight: 150)
            }
            GroupBox("Nowa kopia") {
                if let source {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow { Text("Z serwera"); Text(verbatim: "\(state.connections.profile(source.connectionID)?.name ?? "?"): \(source.path.string)").lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                        GridRow { Text("Nazwa"); TextField("Nazwa", text: $name, prompt: Text(verbatim: suggestedName(source))).labelsHidden() }
                        GridRow {
                            Text("Do folderu")
                            HStack {
                                Text(verbatim: folder?.path ?? "—").lineLimit(1).truncationMode(.middle).foregroundStyle(folder == nil ? .secondary : .primary)
                                Spacer()
                                Button("Wybierz…") { choose() }
                            }
                        }
                    }
                    HStack { Spacer(); Button("Dodaj") { add(source) }.disabled(folder == nil) }
                } else {
                    Text("Otwórz w panelu folder na serwerze, który chcesz kopiować, i wróć tutaj.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack { Spacer(); Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 620)
        .connectionPrompts(state, topLevel: false)
    }

    private func row(_ b: ServerBackup) -> some View {
        let running = state.operations.jobs.contains { $0.operation.backupID == b.id && !$0.state.isFinished }
        let server = state.connections.profile(b.connectionID)?.name
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: b.name)
                Text(verbatim: "\(server ?? tr("usunięte połączenie")): \(b.remotePath) → \(b.folder)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Group {
                    if let last = b.lastRun { Text(verbatim: last.formatted(date: .abbreviated, time: .shortened) + " · " + (b.lastResult ?? "")) } else { Text("Jeszcze nie wykonano") }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if running { ProgressView().controlSize(.small) }
            Button("Wykonaj teraz") { state.runBackup(b) }.disabled(running || server == nil)
            Menu {
                Button("Pokaż w Finderze") { NSWorkspace.shared.open(URL(fileURLWithPath: b.lastSnapshot ?? b.folder, isDirectory: true)) }
                Button("Usuń z listy (kopie zostają na dysku)") { prefs.backups.removeAll { $0.id == b.id } }
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Więcej")
        }
        .padding(.vertical, 2)
    }

    private func suggestedName(_ s: RemoteLocation) -> String { s.path.lastComponent ?? state.connections.profile(s.connectionID)?.name ?? tr("serwer") }

    private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        if p.runModal() == .OK { folder = p.url }
    }

    private func add(_ s: RemoteLocation) {
        guard let folder else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        prefs.backups.append(ServerBackup(name: n.isEmpty ? suggestedName(s) : n, connectionID: s.connectionID, remotePath: s.path.string, folder: folder.path))
        name = ""; self.folder = nil
    }
}
