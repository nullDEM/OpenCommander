import SwiftUI
import OpenCommanderCore

/// Paleta poleceń (⌘K): polecenia menu i foldery (ulubione, ostatnie, miejsca, woluminy, podfoldery bieżącego folderu)
/// w jednym polu z dopasowaniem rozmytym. Pomysł za Strata Files (MIT).
struct CommandPalette: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var highlighted = 0
    @State private var typedPath: URL?
    @FocusState private var focused: Bool

    struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let shortcut: String
        let enabled: Bool
        let run: @MainActor () -> Void
    }

    private var commands: [Item] {
        let s = state
        let p = s.activePanel
        let hasSel = !p.selection.isEmpty
        func cmd(_ title: String, _ icon: String, _ shortcut: String = "", enabled: Bool = true, _ run: @escaping @MainActor () -> Void) -> Item {
            Item(id: "cmd:" + title, title: title, subtitle: tr("Polecenie"), icon: icon, shortcut: shortcut, enabled: enabled, run: run)
        }
        return [
            cmd(tr("Wpisz ścieżkę…"), "character.cursor.ibeam", "⌘L", enabled: !p.isRemote) { s.beginPathEditing() },
            cmd(tr("Nowy folder"), "folder.badge.plus", "⇧⌘N") { s.requestNewFolder() },
            cmd(tr("Nowa karta"), "plus.square.on.square", "⌘T") { s.newTab() },
            cmd(tr("Kopiuj do drugiego panelu"), "doc.on.doc", "F5", enabled: s.canCopy) { s.transferSelection(.copy) },
            cmd(tr("Przenieś do drugiego panelu"), "arrow.right.doc.on.clipboard", "F6", enabled: s.canMove) { s.transferSelection(.move) },
            cmd(tr("Zmień nazwę…"), "pencil", "F2", enabled: p.selection.count == 1) { s.requestRename() },
            cmd(tr("Zmień nazwy zaznaczonych…"), "pencil.and.list.clipboard", "⇧⌘R", enabled: hasSel) { s.requestBatchRename() },
            cmd(tr("Przenieś do Kosza"), "trash", "⌘⌫", enabled: hasSel) { s.requestTrash() },
            cmd(tr("Spakuj do ZIP"), "doc.zipper", enabled: hasSel && !p.isRemote) { s.compressSelection() },
            cmd(tr("Rozpakuj tutaj"), "shippingbox", enabled: !p.isRemote && p.selectedEntries.contains { ArchiveTool.isArchive($0.url) }) { s.extractSelection(toOtherPanel: false) },
            cmd(tr("Porównaj i synchronizuj foldery…"), "arrow.left.arrow.right", "⇧⌘K", enabled: s.canCompare) { s.requestCompare() },
            cmd(s.undoTitle, "arrow.uturn.backward", "⌘Z", enabled: !s.undoSteps.isEmpty) { s.undo() },
            cmd(tr("Zaznacz według wzorca…"), "text.magnifyingglass", "⇧⌘A") { s.requestPattern() },
            cmd(tr("Odwróć zaznaczenie"), "checklist", "⇧⌘I") { p.invertSelection() },
            cmd(tr("Uprawnienia…"), "lock", enabled: hasSel) { s.requestPermissions() },
            cmd(tr("Sumy kontrolne SHA-256…"), "number", enabled: hasSel && !p.isRemote) { s.requestChecksums() },
            cmd(tr("Kopie serwera…"), "externaldrive.badge.timemachine") { s.sheet = .serverBackups },
            cmd(tr("Znajdź resztki na serwerze…"), "trash.slash", enabled: p.isRemote) { s.requestLeftovers() },
            cmd(tr("Ustawienia transferów…"), "speedometer") { s.sheet = .transferOptions },
            cmd(tr("Importuj serwery (FileZilla, SSH)…"), "square.and.arrow.down") { s.sheet = .importServers },
            cmd(tr("Mapa zajętości dysku…"), "square.grid.3x3.square", enabled: !p.isRemote) { s.requestDiskUsage() },
            cmd(tr("Znajdź duplikaty w tym folderze…"), "square.on.square", enabled: !p.isRemote) { s.requestDuplicates() },
            cmd(tr("Kosz"), "trash.circle") { s.openTrash() },
            cmd(tr("Historia operacji…"), "clock.arrow.circlepath", "⌘Y") { s.sheet = .history },
            cmd(tr("Widok listy"), "list.bullet", "⌘1") { s.setIconView(false) },
            cmd(tr("Widok ikon"), "square.grid.2x2", "⌘2") { s.setIconView(true) },
            cmd(tr("Panel podglądu"), "eye", "F3") { s.togglePreview() },
            cmd(tr("Edytuj w edytorze tekstu"), "square.and.pencil", "F4", enabled: hasSel && !p.isRemote) { s.editSelection() },
            cmd(tr("Otwórz w Terminalu"), "terminal", "⌥⌘T", enabled: !p.isRemote) { s.openTerminal() },
            cmd(tr("Szukaj w treści plików (Spotlight)"), "doc.text.magnifyingglass", enabled: !p.isRemote) { p.contentSearch = true; s.requestFilter() },
            cmd(s.showFunctionKeys ? tr("Ukryj pasek klawiszy F") : tr("Pokaż pasek klawiszy F"), "keyboard") { s.showFunctionKeys.toggle() },
            cmd(s.liveFolderSizes ? tr("Wyłącz rozmiary folderów na żywo") : tr("Włącz rozmiary folderów na żywo"), "ruler") { s.liveFolderSizes.toggle() },
            cmd(s.showInspector ? tr("Ukryj panel informacji") : tr("Pokaż panel informacji"), "info.circle", "⌘I") { s.showInspector.toggle() },
            cmd(s.showHidden ? tr("Ukryj pliki ukryte") : tr("Pokaż pliki ukryte"), "eye", "⇧⌘.") { s.setShowHidden(!s.showHidden) },
            cmd(tr("Filtruj folder"), "line.3.horizontal.decrease.circle", "⌘F") { s.requestFilter() },
            cmd(tr("Odśwież"), "arrow.clockwise", "⌘R") { p.reload() },
            cmd(tr("Folder nadrzędny"), "arrow.up", "⌘↑", enabled: p.canGoUp) { p.goUp() },
            cmd(tr("Pokaż w Finderze"), "magnifyingglass", "⌥⌘R", enabled: !p.isRemote) { s.revealInFinder() },
            cmd(tr("Kopiuj ścieżkę"), "link", "⌥⌘C") { s.copyPathToPasteboard() },
            cmd(tr("Menedżer połączeń…"), "network", "⌥⌘K") { s.sheet = .connections },
            cmd(tr("Przełącz panel"), "rectangle.split.2x1", "⌘`") { s.switchPanel() },
            cmd(s.showSizeBars ? tr("Ukryj paski rozmiaru") : tr("Pokaż paski rozmiaru"), "chart.bar.xaxis") { s.showSizeBars.toggle() },
        ]
        + (LiquidGlass.isSupported ? [cmd(s.useGlass ? tr("Wyłącz szkło (Liquid Glass)") : tr("Włącz szkło (Liquid Glass)"), "drop.halffull") { s.useGlass.toggle() }] : [])
        + AppearanceMode.allCases.map { m in cmd(tr("Wygląd: \(m.title)"), m.symbol, enabled: s.appearanceMode != m) { s.appearanceMode = m } }
        + AccentChoice.allCases.map { a in cmd(tr("Kolor akcentu: \(a.title)"), "paintpalette", enabled: s.accentChoice != a) { s.accentChoice = a } }
    }

    private var folders: [Item] {
        let s = state
        var out: [Item] = []
        var seen = Set<String>()
        func add(_ url: URL, _ kind: String, _ icon: String) {
            guard seen.insert("dir:" + url.path).inserted else { return }
            out.append(Item(id: "dir:" + url.path, title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                            subtitle: kind + " · " + PathEditField.display(url.deletingLastPathComponent()), icon: icon,
                            shortcut: "", enabled: true) { s.activePanel.navigate(to: url) })
        }
        for f in s.favorites { add(f, tr("Ulubione"), "star") }
        for r in s.recents { add(r, tr("Ostatnie"), "clock") }
        for (title, icon, url) in Locations.standard() { _ = title; add(url, tr("Miejsce"), icon) }
        for v in s.volumes { add(v.url, tr("Wolumin"), "externaldrive") }
        if !s.activePanel.isRemote {
            for e in s.activePanel.entries where e.isNavigable { add(e.url, tr("Podfolder"), "folder") }
        }
        return out
    }

    private var results: [Item] {
        var items: [Item] = []
        if let typedPath {
            items.append(Item(id: "path", title: tr("Przejdź do \(PathEditField.display(typedPath))"), subtitle: tr("Ścieżka"), icon: "arrow.right.circle",
                              shortcut: "↩", enabled: true) { [state] in state.activePanel.navigate(to: typedPath) })
        }
        let all = commands + folders
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return items + all.prefix(60) }
        let scored = all.compactMap { item -> (Item, Int)? in
            guard let sc = FuzzyMatch.score(query, item.title) ?? FuzzyMatch.score(query, item.subtitle).map({ $0 / 4 }) else { return nil }
            return (item, sc + (item.id.hasPrefix("cmd:") ? 50 : 0))
        }
        return items + scored.sorted { $0.1 > $1.1 }.prefix(60).map(\.0)
    }

    var body: some View {
        let list = results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Polecenie, folder lub ścieżka…", text: $query)
                    .textFieldStyle(.plain).font(.title3)
                    .focused($focused)
                    .onSubmit { run(list) }
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(list.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                    .accessibilityLabel("Szukaj polecenia lub folderu")
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                            row(item, highlighted: i == highlighted)
                                .onTapGesture { highlighted = i; run(list) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: highlighted) { _, h in if h < list.count { proxy.scrollTo(list[h].id) } }
            }
            .frame(height: 340)
            if list.isEmpty {
                Text("Brak wyników").foregroundStyle(.secondary).padding(.bottom, 10)
            }
        }
        .frame(width: 560)
        .onAppear { focused = true }
        .onChange(of: query) { _, q in
            highlighted = 0
            typedPath = nil
            guard q.hasPrefix("/") || q.hasPrefix("~") else { return }
            let base = state.activePanel.location, places = state.knownPlaces
            Task {
                let url = await Task.detached { PathCompletion.resolve(q, relativeTo: base, places: places) }.value
                if q == query { typedPath = url }
            }
        }
        .onExitCommand { dismiss() }
    }

    private func row(_ item: Item, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon).frame(width: 18).foregroundStyle(item.enabled ? theme.accent : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if !item.shortcut.isEmpty { Text(item.shortcut).font(.caption.monospaced()).foregroundStyle(.secondary) }
        }
        .opacity(item.enabled ? 1 : 0.45)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(highlighted ? theme.accent.opacity(0.2) : Color.clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }

    private func run(_ list: [Item]) {
        guard highlighted < list.count else { return }
        let item = list[highlighted]
        guard item.enabled else { NSSound.beep(); return }
        dismiss()
        // Po zamknięciu palety (polecenie może otworzyć inne okno arkusza).
        DispatchQueue.main.async { item.run() }
    }
}
