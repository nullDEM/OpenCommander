import SwiftUI
import AppKit
import OpenCommanderCore

/// Pasek nad operacjami: pliki z serwerów otwarte na tym Macu. Zmieniona kopia czeka na jawne „Wyślij na serwer…”.
struct RemoteEditsBar: View {
    let state: AppState
    @State private var showList = false
    @Environment(\.glass) private var glass

    var body: some View {
        let files = state.openedRemoteFiles
        let modified = files.filter { state.modifiedRemoteFiles.contains($0.id) }
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.doc").foregroundStyle(.secondary)
            if modified.count == 1, let f = modified.first {
                Text("Zmieniono kopię „\(f.name)” z serwera").font(.callout)
                Button("Wyślij na serwer…") { state.requestSendBack(f) }.controlSize(.small)
            } else {
                Text(tr("Otwarte z serwerów: \(files.count)") + (modified.isEmpty ? "" : tr(" · zmienione: \(modified.count)")))
                    .font(.callout)
                    .foregroundStyle(modified.isEmpty ? Color.secondary : Color.orange)
            }
            Spacer()
            Button(showList ? "Ukryj" : "Pokaż") { showList.toggle() }
                .buttonStyle(.link).font(.callout)
                .popover(isPresented: $showList, arrowEdge: .top) { RemoteEditsList(state: state) }
        }
        .padding(.horizontal, glass ? 14 : 10).padding(.vertical, glass ? 7 : 5)
        .modifier(RemoteBarSurface(modified: !modified.isEmpty))
    }
}

/// Szklany pasek (pomarańczowy odcień, gdy są niewysłane zmiany) albo płaski pasek z linią u góry.
private struct RemoteBarSurface: ViewModifier {
    @Environment(\.glass) private var glass
    let modified: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if glass {
            content.floatingBar(cornerRadius: 14, tint: modified ? Color.orange.opacity(0.32) : nil)
        } else {
            content
                .background(modified ? Color.orange.opacity(0.08) : Color.clear)
                .overlay(alignment: .top) { Divider() }
        }
    }
}

struct RemoteEditsList: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pliki otwarte z serwerów").font(.headline)
            Text("To kopie robocze na tym Macu. Zmiany trafiają na serwer dopiero po „Wyślij na serwer…” i potwierdzeniu.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(state.openedRemoteFiles) { f in
                let changed = state.modifiedRemoteFiles.contains(f.id)
                HStack(alignment: .top, spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: f.local.path)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.callout).lineLimit(1)
                        Text("\(state.serverName(for: f.remote)) · \(RemoteLocation(url: f.remote)?.path.string ?? "")")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Text(changed ? "Zmieniona — niewysłana" : "Bez zmian")
                            .font(.caption).foregroundStyle(changed ? Color.orange : Color.secondary)
                    }
                    Spacer(minLength: 12)
                    Button("Wyślij…") { state.requestSendBack(f) }.disabled(!changed)
                        .help("Wysyła kopię na miejsce pliku na serwerze (z potwierdzeniem)")
                    Button { state.openLocalCopy(f.local, editor: false) } label: { Image(systemName: "arrow.up.forward.app") }
                        .help("Otwórz kopię").accessibilityLabel("Otwórz kopię")
                    Button { NSWorkspace.shared.activateFileViewerSelecting([f.local]) } label: { Image(systemName: "folder") }
                        .help("Pokaż kopię w Finderze").accessibilityLabel("Pokaż w Finderze")
                    Button { state.closeRemoteFile(f) } label: { Image(systemName: "xmark.circle") }
                        .help("Zakończ: kopia trafi do Kosza").accessibilityLabel("Zakończ pracę z kopią")
                }
                .buttonStyle(.borderless)
                Divider()
            }
        }
        .padding(14).frame(width: 460)
    }
}
