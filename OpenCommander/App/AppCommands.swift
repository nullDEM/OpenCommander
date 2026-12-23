import SwiftUI
import OpenCommanderCore

struct AppCommands: Commands {
    @Bindable var state: AppState
    @Bindable var prefs: Preferences
    @Environment(\.openWindow) private var openWindow
    /// Lista plików na `NSTableView` (macOS 15+). Wyłączenie wraca do tabeli SwiftUI.
    @AppStorage(FileListSetting.key) private var fastFileList = true

    private var fKey: (Int) -> KeyEquivalent = { n in KeyEquivalent(Character(UnicodeScalar(0xF704 + n - 1)!)) }

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Skróty klawiszowe") { openWindow(id: "shortcuts") }
                .keyboardShortcut("/", modifiers: [.command, .shift])
            Divider()
            Button(AppVersion.menuTitle) {}.disabled(true)
        }
        CommandGroup(replacing: .newItem) {
            Button("Nowy folder") { state.requestNewFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog)
            Button("Wybierz folder…") { state.chooseFolder() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(state.undoTitle) { state.undo() }
                .keyboardShortcut("z", modifiers: .command)
            Button("Ponów pisanie") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .pasteboard) {
            Button("Wytnij") { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }
                .keyboardShortcut("x", modifiers: .command)
            Button("Kopiuj") {
                if state.textFieldHasFocus { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
                else { state.copyFilesToClipboard() }
            }
            .keyboardShortcut("c", modifiers: .command)
            Button("Wklej") {
                if state.textFieldHasFocus { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
                else { state.pasteFilesFromClipboard() }
            }
            .keyboardShortcut("v", modifiers: .command)
            Button("Zaznacz wszystko") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
                .keyboardShortcut("a", modifiers: .command)
            Button("Zaznacz według wzorca…") { state.requestPattern() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog)
            Button("Zaznacz pliki z tym samym rozszerzeniem") { state.activePanel.selectSameExtension() }
                .disabled(state.isBusyWithDialog || state.activePanel.selection.isEmpty)
            Button("Odwróć zaznaczenie") { state.activePanel.invertSelection() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Zamknij kartę") { state.closeActiveTabOrWindow() }
                .keyboardShortcut("w", modifiers: .command)
        }
        CommandMenu("Połączenia") {
            Button("Menedżer połączeń…") { state.sheet = .connections }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog)
            Button("Nowe połączenie…") { state.sheet = .editConnection(nil) }
                .disabled(state.isBusyWithDialog)
            if !state.connections.profiles.isEmpty {
                Divider()
                ForEach(state.connections.profiles) { p in
                    Button("Połącz z „\(p.name)”") { state.openConnection(p.id) }.disabled(state.isBusyWithDialog)
                }
            }
            Divider()
            Button("Zaufane serwery SSH…") { state.sheet = .trustedHosts }.disabled(state.isBusyWithDialog)
            Button("Importuj serwery (FileZilla, SSH)…") { state.sheet = .importServers }.disabled(state.isBusyWithDialog)
            Button("Importuj zaufanie z known_hosts…") { state.sheet = .importKnownHosts }.disabled(state.isBusyWithDialog)
            Divider()
            Picker("Równoległe transfery", selection: $state.parallelTransfers) {
                Text("1 (po kolei)").tag(1)
                ForEach(2...4, id: \.self) { Text("\($0) pliki naraz").tag($0) }
            }
            Picker("Limit prędkości", selection: $prefs.speedLimit) {
                ForEach(Preferences.speedChoices, id: \.self) { Text(Preferences.speedTitle($0)).tag($0) }
            }
            Button("Ustawienia transferów…") { state.sheet = .transferOptions }.disabled(state.isBusyWithDialog)
            Divider()
            Button("Kopie serwera…") { state.sheet = .serverBackups }.disabled(state.isBusyWithDialog)
            Button("Znajdź resztki na serwerze…") { state.requestLeftovers() }
                .disabled(state.isBusyWithDialog || !state.activePanel.isRemote)
        }
        CommandMenu("Karty") {
            Button("Nowa karta") { state.newTab() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(state.isBusyWithDialog)
            Button("Następna karta") { state.nextTab() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog || state.activeTabs.tabs.count < 2)
            Button("Poprzednia karta") { state.previousTab() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog || state.activeTabs.tabs.count < 2)
        }
        CommandMenu("Przestrzenie") {
            Button("Zapisz bieżącą przestrzeń…") { state.requestSaveWorkspace() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog)
            if !state.workspaces.isEmpty {
                Divider()
                ForEach(state.workspaces) { w in
                    Button(w.name) { state.applyWorkspace(w) }.disabled(state.isBusyWithDialog)
                }
                Divider()
                Menu("Usuń przestrzeń") {
                    ForEach(state.workspaces) { w in Button(w.name, role: .destructive) { state.deleteWorkspace(w) } }
                }
            }
        }
        CommandMenu("Plik") {
            Button("Otwórz") { state.openSelection() }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(state.isBusyWithDialog || state.activePanel.selection.isEmpty)
            Button("Zmień nazwę…") { state.requestRename() }
                .keyboardShortcut(fKey(2), modifiers: [])
                .disabled(state.isBusyWithDialog || state.activePanel.selection.count != 1)
            Divider()
            Button("Kopiuj do drugiego panelu") { state.transferSelection(.copy) }
                .keyboardShortcut(fKey(5), modifiers: [])
                .disabled(state.isBusyWithDialog || !state.canCopy)
            Button("Przenieś do drugiego panelu") { state.transferSelection(.move) }
                .keyboardShortcut(fKey(6), modifiers: [])
                .disabled(state.isBusyWithDialog || !state.canMove)
            Button("Przenieś do Kosza") { state.requestTrash() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(state.isBusyWithDialog || state.activePanel.selection.isEmpty)
            Divider()
            Button(state.ejectableVolumeOfActivePanel.map { "Wysuń „\($0.name)”" } ?? "Wysuń wolumin") { state.ejectActivePanelVolume() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(state.isBusyWithDialog || state.ejectableVolumeOfActivePanel == nil)
            Button("Pokaż w Finderze") { state.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog)
            Button("Kopiuj ścieżkę") { state.copyPathToPasteboard() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog)
            Menu("Kopiuj ścieżkę jako") {
                ForEach(PathFormat.allCases) { f in Button(f.title) { state.copyPaths(f) } }
            }
            Button("Uprawnienia…") { state.requestPermissions() }
                .disabled(state.isBusyWithDialog || state.activePanel.selection.isEmpty)
            Button("Edytuj") { state.editSelection() }
                .keyboardShortcut(fKey(4), modifiers: [])
                .disabled(state.isBusyWithDialog || state.activePanel.isRemote || state.activePanel.selection.isEmpty)
            Button("Otwórz w Terminalu") { state.openTerminal() }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog || state.activePanel.isRemote)
            Picker("Program terminala", selection: $state.terminalApp) {
                ForEach(state.installedTerminals, id: \.id) { Text($0.name).tag($0.id) }
            }
            Divider()
            Button("Spakuj do ZIP") { state.compressSelection() }
                .disabled(state.activePanel.isRemote || state.activePanel.selection.isEmpty || state.archiveActivity != nil)
            Button("Rozpakuj tutaj") { state.extractSelection(toOtherPanel: false) }
                .disabled(state.activePanel.isRemote || !state.activePanel.selectedEntries.contains { ArchiveTool.isArchive($0.url) })
            if state.isTrash(state.activePanel) {
                Button("Odłóż z powrotem") { state.putBack(state.activePanel.selectedEntries) }
                    .disabled(state.activePanel.selectedEntries.isEmpty)
            }
        }
        CommandMenu("Narzędzia") {
            Button("Paleta poleceń…") { state.requestPalette() }
                .keyboardShortcut("k", modifiers: .command)
            Divider()
            Button("Zmień nazwy zaznaczonych…") { state.requestBatchRename() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog || state.activePanel.selection.isEmpty)
            Button("Porównaj foldery obu paneli…") { state.requestCompare() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(state.isBusyWithDialog || !state.canCompare)
            Button("Znajdź duplikaty w tym folderze…") { state.requestDuplicates() }
            Button("Sumy kontrolne SHA-256…") { state.requestChecksums() }
                .disabled(state.isBusyWithDialog || state.activePanel.isRemote || state.activePanel.selection.isEmpty)
            Button("Historia operacji…") { state.sheet = .history }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(state.isBusyWithDialog)
            Button("Mapa zajętości dysku…") { state.requestDiskUsage() }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(state.activePanel.isRemote)
                .disabled(state.isBusyWithDialog)
        }
        CommandMenu("Widok") {
            Button("Odśwież") { state.activePanel.reload() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(state.isBusyWithDialog)
            Button("Filtruj folder") { state.requestFilter() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(state.isBusyWithDialog)
            Toggle("Panel informacji", isOn: $state.showInspector)
                .keyboardShortcut("i", modifiers: .command)
            Toggle("Pokaż pliki ukryte", isOn: $state.showHiddenFiles)
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Toggle("Rozmiary folderów na żywo", isOn: $state.liveFolderSizes)
            Divider()
            Button("Jako lista") { state.setIconView(false) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Jako ikony") { state.setIconView(true) }
                .keyboardShortcut("2", modifiers: .command)
            Button(state.showInspector && state.inspectorTab == .preview ? "Ukryj podgląd" : "Panel podglądu") { state.togglePreview() }
                .keyboardShortcut(fKey(3), modifiers: [])
            Toggle("Pasek klawiszy F", isOn: $state.showFunctionKeys)
            Toggle("Paski rozmiaru", isOn: $state.showSizeBars)
            Toggle("Kolory typów plików", isOn: $prefs.typeColors)
            Picker("Gęstość listy", selection: $prefs.density) {
                ForEach(ListDensity.allCases) { Text($0.title).tag($0) }
            }
            LanguagePicker(prefs: state.prefs)
            Divider()
            Toggle("Lewy panel", isOn: $state.showsLeftPanel)
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog || !state.panelVisibility.canToggle(.left))
            Toggle("Prawy panel", isOn: $state.showsRightPanel)
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(state.isBusyWithDialog || !state.panelVisibility.canToggle(.right))
            if #available(macOS 15.0, *) {
                Divider()
                Toggle("Szybka lista plików", isOn: $fastFileList)
                    .help("Lista na NSTableView — płynna przy dziesiątkach tysięcy plików. Wyłącz, aby wrócić do tabeli SwiftUI.")
            }
        }
        CommandMenu("Motyw") {
            ThemeMenuContent(state: state)
        }
        CommandMenu("Przejdź") {
            Button("Wpisz ścieżkę…") { state.beginPathEditing() }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(state.activePanel.isRemote || state.isBusyWithDialog)
            Button("Kosz") { state.openTrash() }
            Divider()
            Button("Folder nadrzędny") { state.activePanel.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(state.isBusyWithDialog || !state.activePanel.canGoUp)
            Button("Wstecz") { state.activePanel.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(state.isBusyWithDialog || !state.activePanel.canGoBack)
            Button("Dalej") { state.activePanel.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(state.isBusyWithDialog || !state.activePanel.canGoForward)
            Button(state.isFavorite(state.activePanel.location) ? "Usuń folder z ulubionych" : "Dodaj folder do ulubionych") {
                state.toggleFavoriteForActivePanel()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(state.isBusyWithDialog)
            Divider()
            Button("Przełącz panel") { state.switchPanel() }
                .keyboardShortcut("`", modifiers: .command)
                .disabled(state.panelVisibility.isSinglePanel)
        }
    }
}

/// Język interfejsu; macOS wczytuje tłumaczenia przy starcie, więc zmiana działa po ponownym uruchomieniu.
struct LanguagePicker: View {
    @Bindable var prefs: Preferences
    var body: some View {
        Picker("Język", selection: $prefs.language) {
            ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
        }
        .onChange(of: prefs.language) { _, _ in
            let a = NSAlert()
            a.messageText = tr("Język zmieni się po ponownym uruchomieniu aplikacji.")
            a.runModal()
        }
    }
}
