import SwiftUI
import OpenCommanderCore

struct RootView: View {
    @Bindable var state: AppState
    @FocusState private var focus: PanelSide?

    var body: some View {
        NavigationSplitView {
            SidebarView(state: state)
                .navigationSplitViewColumnWidth(min: 150, ideal: 190, max: 260)
        } detail: {
            VStack(spacing: 0) {
                TwoPaneSplit(hidden: state.panelVisibility.hidden) {
                    PanelView(panel: state.left, tabs: state.tabsLeft, state: state, focus: $focus)
                        .id(state.left.id) // nowa karta = świeży stan widoku (filtr, podgląd)
                } right: {
                    PanelView(panel: state.right, tabs: state.tabsRight, state: state, focus: $focus)
                        .id(state.right.id)
                }
                if !state.openedRemoteFiles.isEmpty {
                    RemoteEditsBar(state: state).transition(.move(edge: .bottom).combined(with: .opacity))
                }
                OperationsBar(state: state)
                if state.showFunctionKeys {
                    FunctionKeyBar(state: state).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.standard, value: state.openedRemoteFiles.isEmpty)
            .animation(Motion.standard, value: state.showFunctionKeys)
            .animation(Motion.standard, value: state.operations.jobs.isEmpty)
            .panelBackground()   // w trybie szkła nic: karty paneli leżą na tle okna
            .background(DockProgressObserver(operations: state.operations))
            .inspector(isPresented: $state.showInspector) {
                InspectorContainer(state: state)
                    .inspectorColumnWidth(min: 220, ideal: 300, max: 600)
            }
        }
        .toolbar { MainToolbar(state: state) }
        .onChange(of: focus) { _, new in if let new { state.active = new } }
        .onChange(of: state.active) { _, new in focus = new; state.persist() }
        .onAppear {
            focus = state.active
            NSApp.appearance = state.theme.appearance
            state.installFunctionKeyMonitor()
            #if DEBUG
            if #available(macOS 15.0, *) { UISelfTest.startIfRequested(state); UIFeatureSelfTest.startIfRequested(state); UIScreenshots.startIfRequested(state) }
            #endif
        }
        .sheet(item: $state.sheet) { sheet in
            switch sheet {
            case .newFolder:
                NameSheet(title: tr("Nowy folder"), message: tr("Folder zostanie utworzony w „\(state.activePanel.location.lastPathComponent)”."),
                          initial: tr("Nowy folder"), confirmTitle: tr("Utwórz")) { await state.createFolder(named: $0) }
            case .saveWorkspace:
                NameSheet(title: tr("Zapisz przestrzeń roboczą"),
                          message: tr("Zapamiętane zostaną karty i lokalizacje obu paneli. Nazwa nie może się powtarzać."),
                          initial: tr("Przestrzeń \(state.workspaces.count + 1)"), confirmTitle: tr("Zapisz")) { state.saveWorkspace(named: $0) }
            case .batchRename(let entries):
                BatchRenameSheet(entries: entries, state: state)
            case .compareFolders:
                CompareSheet(state: state)
            case .duplicates(let root):
                DuplicatesSheet(root: root, state: state)
            case .connections:
                ConnectionsManagerSheet(state: state)
            case .editConnection(let profile):
                ConnectionFormSheet(state: state, existing: profile)
            case .trustedHosts:
                TrustedHostsSheet(state: state)
            case .palette:
                CommandPalette(state: state)
            case .diskUsage(let root):
                DiskUsageSheet(root: root, state: state)
            case .archive(let url):
                ArchiveSheet(archive: url, state: state)
            case .history:
                HistorySheet(state: state)
            case .importKnownHosts:
                KnownHostsImportSheet(state: state)
            case .importServers:
                ServerImportSheet(state: state)
            case .transferOptions:
                TransferOptionsSheet(prefs: state.prefs)
            case .serverBackups:
                ServerBackupsSheet(state: state, prefs: state.prefs)
            case .leftovers(let root):
                LeftoversSheet(state: state, root: root)
            case .permissions(let entries):
                PermissionsSheet(state: state, entries: entries)
            case .selectPattern:
                SelectPatternSheet(panel: state.activePanel)
            case .checksums(let files):
                ChecksumSheet(files: files)
            case .rename(let entry):
                NameSheet(title: tr("Zmień nazwę"), message: tr("Nowa nazwa dla „\(entry.name)”."),
                          initial: entry.name, confirmTitle: tr("Zmień")) { await state.rename(entry, to: $0) }
            }
        }
        .connectionPrompts(state, topLevel: true)
        .sheet(item: $state.conflictSheetItem) { pending in
            ConflictSheet(pending: pending, operations: state.operations)
        }
        .confirmationDialog(trashTitle, isPresented: $state.showsTrashDialog, titleVisibility: .visible) {
            Button("Przenieś do Kosza", role: .destructive) { state.confirmTrash() }
            Button("Anuluj", role: .cancel) { state.pendingTrash = [] }
        } message: {
            Text("Elementy trafią do Kosza i będzie można je stamtąd przywrócić (Kosz systemu nie jest opróżniany przez aplikację).")
        }
        .confirmationDialog(remoteDeleteTitle, isPresented: $state.showsRemoteDeleteDialog, titleVisibility: .visible) {
            Button("Usuń z serwera", role: .destructive) { state.confirmRemoteDelete() }
            Button("Anuluj", role: .cancel) { state.pendingRemoteDelete = nil }
        } message: {
            if let r = state.pendingRemoteDelete {
                Text("Serwer: \(r.serverName)\nFolder: \(r.path)\nElementy: \(Polish.items(r.entries.count))\n\nTo NIE jest Kosz — usunięcie na serwerze może być nieodwracalne. Foldery są usuwane razem z zawartością.")
            }
        }
        .confirmationDialog(sendBackTitle, isPresented: $state.showsSendBackDialog, titleVisibility: .visible) {
            if let r = state.pendingSendBack {
                Button(r.serverChanged ? "Wyślij mimo to" : "Wyślij na serwer", role: .destructive) { state.confirmSendBack(r) }
            }
            Button("Anuluj", role: .cancel) { state.pendingSendBack = nil }
        } message: {
            if let r = state.pendingSendBack {
                Text((r.serverChanged ? tr("Uwaga: plik na serwerze zmienił się (albo zniknął) od pobrania — wysłanie nadpisze tamte zmiany.\n\n") : "")
                     + tr("Serwer: \(r.server)\nPlik: \(r.path)\n\nNowa wersja zastąpi plik na serwerze. Na serwerze nie ma Kosza — poprzedniej wersji nie da się potem przywrócić z aplikacji."))
            }
        }
        .confirmationDialog(closeRemoteTitle, isPresented: $state.showsCloseRemoteDialog, titleVisibility: .visible) {
            if let f = state.pendingCloseRemote {
                Button("Zakończ bez wysyłania", role: .destructive) { state.closeRemoteFile(f, confirmed: true) }
            }
            Button("Anuluj", role: .cancel) { state.pendingCloseRemote = nil }
        } message: {
            Text("Zmiany w kopii nie zostały wysłane na serwer. Kopia trafi do Kosza — można ją stamtąd przywrócić.")
        }
        .alert("Błąd", isPresented: $state.showsAlert) {
            Button("OK", role: .cancel) {}
        } message: { Text(state.alertMessage ?? "") }
        // Na końcu, żeby motyw objął także arkusze i okna dialogowe.
        .environment(\.theme, state.theme)
        .environment(\.glass, state.glassOn)
        .environment(\.typeColors, state.prefs.typeColors)
        .tint(state.theme.tint)
    }

    private var sendBackTitle: String {
        guard let r = state.pendingSendBack else { return "" }
        return tr("Wysłać „\(r.file.name)” z powrotem na serwer?")
    }

    private var closeRemoteTitle: String {
        guard let f = state.pendingCloseRemote else { return "" }
        return tr("Zakończyć pracę z „\(f.name)”?")
    }

    private var remoteDeleteTitle: String {
        guard let r = state.pendingRemoteDelete else { return "" }
        return r.entries.count == 1 ? tr("Trwale usunąć „\(r.entries[0].name)” z serwera?") : tr("Trwale usunąć \(Polish.items(r.entries.count)) z serwera?")
    }

    private var trashTitle: String {
        let list = state.pendingTrash
        if list.count == 1 { return tr("Przenieść „\(list[0].name)” do Kosza?") }
        return tr("Przenieść \(Polish.items(list.count)) do Kosza?")
    }
}
