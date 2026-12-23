import SwiftUI
import AppKit
import OpenCommanderCore

/// Menu kontekstowe tabeli plików: dla zaznaczenia (otwórz, kopiuj, przenieś, usuń…) albo dla pustego miejsca.
struct PanelContextMenu: View {
    let panel: PanelState
    let state: AppState
    let ids: Set<FileEntry.ID>
    @Binding var quickLookURL: URL?

    var body: some View {
        let entries = panel.visibleEntries.filter { ids.contains($0.id) }
        if entries.isEmpty {
            Button("Nowy folder") { state.active = panel.side; state.requestNewFolder() }
            Button("Odśwież") { panel.reload() }
            if !panel.isRemote { Button("Otwórz w Terminalu") { state.active = panel.side; panel.selection = []; state.openTerminal() } }
            if !panel.isRemote {
                Button("Mapa zajętości tego folderu…") { state.active = panel.side; panel.selection = []; state.requestDiskUsage() }
            }
            if panel.isRemote { Button("Znajdź resztki na serwerze…") { state.active = panel.side; state.requestLeftovers() } }
            Button(state.showHidden ? "Ukryj pliki ukryte" : "Pokaż pliki ukryte") { state.setShowHidden(!state.showHidden) }
        } else {
            selectionItems(entries)
        }
    }

    @ViewBuilder
    private func selectionItems(_ entries: [FileEntry]) -> some View {
        if state.isTrash(panel) {
            Button("Odłóż z powrotem") { state.putBack(entries) }
                .disabled(!entries.allSatisfy { state.canPutBack($0) })
                .help("Działa dla elementów wyrzuconych z OpenCommandera; pozostałe odłóż w Finderze.")
            Divider()
        }
        Button(panel.isRemote && entries.contains(where: { !$0.isDirectory }) ? "Otwórz (pobierz kopię)" : "Otwórz") {
            state.select(ids, in: panel); state.open(entries, in: panel)
        }
        if !panel.isRemote, entries.count == 1, !entries[0].isNavigable {
            OpenWithMenu(state: state, url: entries[0].url)
        }
        if !panel.isRemote {
            Button("Szybki podgląd") { state.select(ids, in: panel); quickLookURL = entries.first?.url }
            Divider()
            Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting(entries.map(\.url)) }
        } else {
            Divider()
        }
        Button("Kopiuj ścieżkę") { state.select(ids, in: panel); state.copyPathToPasteboard() }
        Menu("Kopiuj ścieżkę jako") {
            ForEach(PathFormat.allCases) { f in Button(f.title) { state.select(ids, in: panel); state.copyPaths(f) } }
        }
        if !panel.isRemote, entries.count == 1, entries[0].isNavigable {
            Button("Otwórz w Terminalu") { state.select(ids, in: panel); state.openTerminal() }
        }
        if entries.contains(where: { !$0.isDirectory }) {
            Button(panel.isRemote ? "Edytuj kopię (F4)" : "Edytuj (F4)") { state.select(ids, in: panel); state.editSelection() }
        }
        if entries.count == 1, state.canFinishDownload(entries[0]) {
            Button("Dokończ pobieranie z serwera") { state.finishDownload(entries[0]) }
        }
        Button("Uprawnienia…") { state.select(ids, in: panel); state.requestPermissions() }
            .disabled(entries.allSatisfy(\.isSymbolicLink))
        if !panel.isRemote, entries.contains(where: { !$0.isDirectory }) {
            Button("Sumy kontrolne SHA-256…") { state.select(ids, in: panel); state.requestChecksums() }
        }
        Button("Informacje") { state.select(ids, in: panel); state.showInspector = true }
        if entries.count == 1, entries[0].isNavigable, !panel.isRemote {
            Button("Otwórz w nowej karcie") { state.select(ids, in: panel); state.openInNewTab(entries[0].url) }
            if state.isFavorite(entries[0].url) {
                Button("Usuń z ulubionych") { state.removeFavorite(entries[0].url) }
            } else {
                Button("Dodaj do ulubionych") { state.addFavorite(entries[0].url) }
            }
        }
        if !panel.isRemote {
            Divider()
            if entries.count == 1, ArchiveTool.isArchive(entries[0].url) {
                Button("Przeglądaj archiwum…") { state.sheet = .archive(entries[0].url) }
                Button("Rozpakuj tutaj") { state.select(ids, in: panel); state.extractSelection(toOtherPanel: false) }
                Button("Rozpakuj do drugiego panelu") { state.select(ids, in: panel); state.extractSelection(toOtherPanel: true) }
                    .disabled(!state.panelVisibility.isVisible(panel.side.other) || state.panel(panel.side.other).isRemote)
            }
            Button("Spakuj do ZIP") { state.select(ids, in: panel); state.compressSelection() }
            if entries.count == 1, entries[0].isDirectory, !entries[0].isSymbolicLink {
                Button("Mapa zajętości…") { state.select(ids, in: panel); state.requestDiskUsage() }
            }
            Menu("Tagi") {
                ForEach(AppState.standardTags, id: \.name) { tag in
                    let has = entries.allSatisfy { (panel.tags[$0.id] ?? []).contains(tag.name) }
                    Button { state.toggleTag(tag.name, on: entries, in: panel) } label: {
                        Label { Text(tag.name) } icon: { Image(nsImage: TagDot.image(tag.color, checked: has)) }
                    }
                }
            }
        }
        Divider()
        Button(copyTitle) { state.select(ids, in: panel); state.transferSelection(.copy) }
            .disabled(!state.canCopy)
        Button("Przenieś do drugiego panelu") { state.select(ids, in: panel); state.transferSelection(.move) }
            .disabled(!state.panelVisibility.isVisible(panel.side.other) || state.anyPanelRemote || panel.location == state.panel(panel.side.other).location)
        if entries.count == 1 { Button("Zmień nazwę…") { state.select(ids, in: panel); state.requestRename() } }
        Divider()
        Button(panel.isRemote ? "Usuń z serwera…" : "Przenieś do Kosza", role: .destructive) { state.select(ids, in: panel); state.requestTrash() }
    }

    private var copyTitle: String {
        if panel.isRemote { tr("Pobierz do drugiego panelu") }
        else if state.panel(panel.side.other).isRemote { tr("Wyślij na serwer (drugi panel)") }
        else { tr("Kopiuj do drugiego panelu") }
    }
}
