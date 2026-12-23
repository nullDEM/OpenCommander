import AppKit
import Observation
import OpenCommanderCore
import OpenCommanderRemote

@MainActor @Observable
final class AppState {
    let tabsLeft: PanelTabs
    let tabsRight: PanelTabs
    let operations: OperationCenter
    let connections: ConnectionManager
    /// Pytania o zaufanie do klucza serwera i o hasło (po odpowiedzi znikają, kolejne czekają w kolejce).
    let hostKeyPrompts = PromptQueue<HostKeyInfo, Bool>()
    let credentialPrompts = PromptQueue<CredentialPrompt, String?>()
    var pendingRemoteDelete: RemoteDeleteRequest?
    let prefs = Preferences()
    /// Zmiany nazw i przeniesienia, które można cofnąć (tylko w tej sesji).
    var undoSteps: [UndoStep] = []
    /// Pliki obiecane Finderowi: odpowiedź po zakończeniu pobierania.
    @ObservationIgnored var promises: [UUID: (Error?) -> Void] = [:]
    @ObservationIgnored let journal = TempJournal.default
    /// Rozmiary folderów liczone na żywo w panelach lokalnych (menu Widok). Włączone na prośbę właściciela.
    var liveFolderSizes: Bool = UserDefaults.standard.object(forKey: AppState.liveSizesKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(liveFolderSizes, forKey: Self.liveSizesKey)
            for tab in allTabs { tab.liveFolderSizes = liveFolderSizes }
        }
    }
    static let liveSizesKey = "OpenCommander.liveFolderSizes"
    /// Panel, w którym pasek ścieżki jest w trybie wpisywania (⌘L, dwuklik w ścieżkę).
    var editingPathSide: PanelSide?
    /// Trwa praca na archiwum (pakowanie / rozpakowywanie) — opis do paska operacji.
    var archiveActivity: String?
    /// Panele pokazujące siatkę miniatur zamiast listy.
    var iconViewSides: Set<PanelSide> = Set((UserDefaults.standard.stringArray(forKey: AppState.iconViewKey) ?? []).compactMap(PanelSide.init(rawValue:))) {
        didSet { UserDefaults.standard.set(iconViewSides.map(\.rawValue), forKey: Self.iconViewKey) }
    }
    static let iconViewKey = "OpenCommander.iconViewSides"
    /// Zakładka panelu bocznego: informacje albo podgląd na żywo.
    var inspectorTab: InspectorTab = .info
    /// Pasek klawiszy funkcyjnych na dole okna.
    var showFunctionKeys: Bool = UserDefaults.standard.object(forKey: AppState.functionKeysKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showFunctionKeys, forKey: Self.functionKeysKey) }
    }
    static let functionKeysKey = "OpenCommander.functionKeyBar"
    /// Motyw (menu Motyw): tryb wyglądu i kolor akcentu z ustawień macOS. Wygląd jasny/ciemny obejmuje całą aplikację:
    /// okna, arkusze i menu.
    private static let storedTheme = AppTheme.loadStored()
    var appearanceMode: AppearanceMode = AppState.storedTheme.mode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: AppTheme.modeKey)
            NSApp.appearance = appearanceMode.appearance
        }
    }
    var accentChoice: AccentChoice = AppState.storedTheme.choice {
        didSet { UserDefaults.standard.set(accentChoice.rawValue, forKey: AppTheme.accentKey) }
    }
    var theme: AppTheme {
        get { AppTheme(mode: appearanceMode, choice: accentChoice) }
        set { appearanceMode = newValue.mode; accentChoice = newValue.choice }
    }
    /// Liquid Glass (menu Widok); działa tylko na macOS 26 i nowszym. Wyłączone wraca płaski wygląd z motywu.
    var useGlass: Bool = UserDefaults.standard.object(forKey: AppState.glassKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(useGlass, forKey: Self.glassKey) }
    }
    static let glassKey = "OpenCommander.liquidGlass"
    /// Czy interfejs rysuje szkło teraz: system je ma i użytkownik go nie wyłączył.
    var glassOn: Bool { LiquidGlass.isSupported && useGlass }
    /// Paski w kolumnie Rozmiar (największy widoczny element = pełny pasek).
    var showSizeBars: Bool = UserDefaults.standard.object(forKey: AppState.sizeBarsKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSizeBars, forKey: Self.sizeBarsKey) }
    }
    static let sizeBarsKey = "OpenCommander.sizeBars"
    /// Zajętość woluminów (klucz: `VolumeInfo.id`), czytana w tle.
    private(set) var volumeUsage: [String: VolumeUsage] = [:]
    @ObservationIgnored private var usageReads: Set<String> = []
    /// Program terminala (identyfikator pakietu) dla „Otwórz w Terminalu”.
    var terminalApp: String = UserDefaults.standard.string(forKey: AppState.terminalKey) ?? "com.apple.Terminal" {
        didSet { UserDefaults.standard.set(terminalApp, forKey: Self.terminalKey) }
    }
    static let terminalKey = "OpenCommander.terminalApp"
    @ObservationIgnored var keyMonitor: Any?
    /// Pliki z serwerów otwarte na tym Macu (kopie robocze) i te, których kopia zmieniła się od pobrania/wysłania.
    var openedRemoteFiles: [RemoteOpenedFile] = [] { didSet { if openedRemoteFiles != oldValue { saveOpenedRemoteFiles() } } }
    var modifiedRemoteFiles: Set<UUID> = []
    var pendingSendBack: SendBackRequest?
    var pendingCloseRemote: RemoteOpenedFile?
    @ObservationIgnored var pendingOpens: [UUID: PendingRemoteOpen] = [:]
    @ObservationIgnored var pendingSendBacks: [UUID: (fileID: UUID, stamp: FileStamp)] = [:]
    @ObservationIgnored var remoteWatchTask: Task<Void, Never>?
    @ObservationIgnored var openedFilesSave: Task<Void, Never>?
    /// Ile plików z folderu przesyłać naraz (1 = po kolei). Każdy dodatkowy plik SFTP/FTP to osobne połączenie.
    var parallelTransfers: Int = AppState.storedParallelTransfers {
        didSet { UserDefaults.standard.set(parallelTransfers, forKey: "OpenCommander.parallelTransfers") }
    }
    nonisolated static var storedParallelTransfers: Int {
        let v = UserDefaults.standard.integer(forKey: "OpenCommander.parallelTransfers")
        return v == 0 ? 3 : min(max(v, 1), 4)
    }

    var active: PanelSide = .left
    /// Który panel jest ukryty (najwyżej jeden). Ukryty panel zachowuje karty i lokalizację; wraca w tym samym stanie.
    private(set) var panelVisibility: PanelVisibility { didSet { if panelVisibility != oldValue { persist() } } }
    private(set) var showHidden: Bool
    var operationsExpanded: Bool { didSet { persist() } }
    var sheet: ActiveSheet?
    var pendingTrash: [FileEntry] = []
    var alertMessage: String?
    private(set) var volumes: [VolumeInfo] = [] { didSet { refreshVolumeUsage() } }
    @ObservationIgnored private var volumesRead: Task<Void, Never>?
    @ObservationIgnored private var volumesReadAgain = false
    /// Woluminy, które właśnie są wysuwane (spinner w pasku bocznym).
    private(set) var ejecting: Set<String> = []
    private(set) var workspaces: [Workspace]
    private(set) var favorites: [URL]
    private(set) var recents: [URL]
    var showInspector: Bool { didSet { persist() } }
    /// Zwiększany przez ⌘F — aktywny panel pokazuje i fokusuje pasek filtra.
    private(set) var filterFocusToken = 0
    @ObservationIgnored private var lastRecorded: [PanelSide: String] = [:]
    /// Ulubione, które istnieją na dysku. Sprawdzane w tle: `fileExists` na odłączonym udziale sieciowym potrafi zawiesić wątek.
    private(set) var availableFavorites: Set<String> = []
    @ObservationIgnored private var availabilityTask: Task<Void, Never>?

    @ObservationIgnored private let store = SettingsStore()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let s = store.load()
        let connections = ConnectionManager()
        RemoteModule.install(in: connections)
        self.connections = connections
        operations = OperationCenter(journal: journal, remote: RemoteTransferEngine(
            providerFor: { id in try await connections.provider(for: id) },
            workerProviderFor: { id in try await connections.makeWorkerProvider(for: id) },
            parallelism: { AppState.storedParallelTransfers },
            partials: PartialTransfers.shared,
            onInterruption: { id in await connections.noteFailure(id, NetworkError.connectionLost) },
            journal: journal))
        showHidden = s.showHidden
        operationsExpanded = s.operationsExpanded
        favorites = s.favorites.map(Self.normalized)
        availableFavorites = Set(s.favorites.map { Self.normalized($0).path })   // do czasu sprawdzenia w tle zakładamy, że istnieją
        recents = s.recents.map(Self.normalized)
        showInspector = s.inspectorVisible
        let visibility = PanelVisibility(hidden: s.hiddenPanel)
        panelVisibility = visibility
        active = visibility.resolvedActive(s.activePanel)   // ukryty panel nie może być aktywny
        workspaces = s.workspaces
        // Fabryka kart potrzebuje `self` (ukryte pliki, powiadomienia o zmianach), który nie jest jeszcze gotowy —
        // dlatego słaba referencja ustawiana na końcu inicjalizacji.
        let box = WeakBox<AppState>()
        let initialHidden = s.showHidden
        func factory(_ side: PanelSide) -> (PanelSettings) -> PanelState {
            { settings in
                let p = PanelState(side: side,
                                   location: URL(fileURLWithPath: settings.path, isDirectory: true),
                                   sortKey: settings.sortKey, sortAscending: settings.sortAscending,
                                   showHidden: box.value?.showHidden ?? initialHidden)
                p.recoversMissingFolder = true   // istnienie folderu sprawdza ładowanie, poza wątkiem głównym
                p.remoteLister = { loc in try await connections.listing(loc) }
                p.onStateChange = { [weak p] in if let p, let state = box.value { state.panelChanged(p) } }
                return p
            }
        }
        tabsLeft = PanelTabs(side: .left, settings: s.leftTabs.isEmpty ? [s.left] : s.leftTabs,
                             activeIndex: s.leftActiveTab, factory: factory(.left))
        tabsRight = PanelTabs(side: .right, settings: s.rightTabs.isEmpty ? [s.right] : s.rightTabs,
                              activeIndex: s.rightActiveTab, factory: factory(.right))
        box.value = self
        let hostKeys = hostKeyPrompts, credentials = credentialPrompts
        connections.hostKeyPrompt = { info in await hostKeys.ask(info) }
        connections.credentialPrompt = { profile, kind in await credentials.ask(CredentialPrompt(profile: profile, kind: kind)) }
        operations.onJobFinished = { [weak self] job in self?.jobFinished(job) }
        operations.onQuestion = { [weak self] job, conflict in if self?.prefs.notifications == true { Notifier.shared.question(job, conflict) } }
        AppBridge.state = self
        restoreOpenedRemoteFiles()
        reportLeftovers(journal.sweep())
        Self.expirePartialTransfers()
        refreshFavoriteAvailability()
        refreshVolumes()
        connections.onEndpointChanged = { [weak self] id in self?.leaveServer(id) }

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVolumes(); self?.refreshFavoriteAvailability() }
            })
        }
    }

    /// Informuje o sprzątaniu po poprzedniej sesji (zamknięcie lub awaria w trakcie operacji).
    private func reportLeftovers(_ r: TempJournal.SweepResult) {
        guard !r.isEmpty else { return }
        var lines: [String] = [tr("Poprzednia sesja została przerwana w trakcie operacji na plikach.")]
        if r.removed > 0 { lines.append(tr("Usunięto niedokończone kopie tymczasowe: \(r.removed). Oryginały nie były ruszane.")) }
        if r.restored > 0 { lines.append(tr("Przywrócono elementy, które były w trakcie przenoszenia: \(r.restored).")) }
        if !r.leftBehind.isEmpty {
            lines.append(tr("Nie można było automatycznie przywrócić (pliki zostały na miejscu, nic nie skasowano):"))
            lines += r.leftBehind
        }
        alertMessage = lines.joined(separator: "\n")
    }

    /// Lista woluminów w tle, najwyżej jeden odczyt naraz: nieodpowiadający dysk sieciowy nie może zatrzymać okna.
    func refreshVolumes() {
        guard volumesRead == nil else { volumesReadAgain = true; return }
        volumesRead = Task {
            repeat {
                volumesReadAgain = false
                volumes = await Task.detached(priority: .userInitiated) { Locations.mountedVolumes() }.value
            } while volumesReadAgain
            volumesRead = nil
        }
    }

    /// Każdy wolumin osobno i najwyżej jeden odczyt naraz: nieodpowiadający dysk sieciowy nie blokuje pozostałych.
    func refreshVolumeUsage() {
        let ids = Set(volumes.map(\.id))
        for id in volumeUsage.keys where !ids.contains(id) { volumeUsage[id] = nil }
        for v in volumes where usageReads.insert(v.id).inserted {
            Task {
                let usage = await Task.detached(priority: .utility) { VolumeUsage.read(at: v.url) }.value
                usageReads.remove(v.id)
                if volumes.contains(where: { $0.id == v.id }), volumeUsage[v.id] != usage { volumeUsage[v.id] = usage }
            }
        }
    }

    // MARK: - Połączenia zdalne

    /// Łączy (jeśli trzeba) i otwiera katalog początkowy serwera w aktywnym panelu.
    func openConnection(_ id: UUID) {
        let panel = activePanel
        Task {
            do {
                let loc = try await connections.initialLocation(for: id)
                panel.navigate(to: loc.url)
            } catch let e as NetworkError where e == .cancelled || e == .hostKeyRejected {
                return
            } catch {
                alertMessage = ConnectionManager.networkError(error, secrets: []).localizedDescription
            }
        }
    }

    func disconnect(_ id: UUID) {
        Task {
            await connections.disconnect(id)
            leaveServer(id)
        }
    }

    /// Panele pokazujące ten serwer wracają do katalogu domowego (lista z serwera przestała być aktualna).
    private func leaveServer(_ id: UUID) {
        for panel in allTabs where panel.location.remoteLocation?.connectionID == id { panel.navigate(to: Locations.home) }
    }

    /// Zapis edytowanego połączenia. Zmiana serwera lub konta w trakcie transferu skierowałaby resztę zadania w inne miejsce.
    func saveConnection(_ profile: ConnectionProfile, password: String, passphrase: String, remember: Bool) throws {
        if let old = connections.profile(profile.id), !old.sameEndpoint(as: profile), operations.jobs.contains(where: { job in
            !job.state.isFinished && (job.operation.sources + [job.operation.destination].compactMap { $0 }).contains { $0.remoteLocation?.connectionID == profile.id }
        }) {
            throw NetworkError.other(tr("Na tym połączeniu trwa transfer. Poczekaj na jego koniec albo go anuluj, a potem zmień adres lub logowanie."))
        }
        try connections.save(profile, password: password, passphrase: passphrase, rememberPassword: remember)
    }

    func removeConnection(_ id: UUID, deleteSecrets: Bool) {
        Task {
            for panel in allTabs where panel.location.remoteLocation?.connectionID == id { panel.navigate(to: Locations.home) }
            await connections.remove(id, deleteSecrets: deleteSecrets)
        }
    }

    func serverName(of url: URL) -> String? {
        url.remoteLocation.flatMap { connections.profile($0.connectionID)?.name }
    }

    func serverProfile(of url: URL) -> ConnectionProfile? {
        url.remoteLocation.flatMap { connections.profile($0.connectionID) }
    }

    var anyPanelRemote: Bool { left.isRemote || right.isRemote }

    // MARK: - Pomocnicze

    func tabs(_ side: PanelSide) -> PanelTabs { side == .left ? tabsLeft : tabsRight }
    func panel(_ side: PanelSide) -> PanelState { tabs(side).active }
    var left: PanelState { tabsLeft.active }
    var right: PanelState { tabsRight.active }
    var allTabs: [PanelState] { tabsLeft.tabs + tabsRight.tabs }
    var activeTabs: PanelTabs { tabs(active) }
    var activePanel: PanelState { panel(active) }
    var otherPanel: PanelState { panel(active.other) }
    var isBusyWithDialog: Bool {
        sheet != nil || !pendingTrash.isEmpty || operations.pendingConflict != nil
            || hostKeyPrompts.current != nil || credentialPrompts.current != nil || pendingRemoteDelete != nil
    }

    /// Przełącza aktywny panel (Tab); przy ukrytym panelu nie ma dokąd — aktywny zostaje widoczny.
    func switchPanel() {
        guard !panelVisibility.isSinglePanel else { return }
        active = active.other
    }

    // MARK: - Ukrywanie panelu

    /// Czy drugi (niż aktywny) panel jest widoczny — tylko wtedy kopiowanie i przenoszenie „do drugiego panelu” ma sens.
    var isOtherPanelVisible: Bool { panelVisibility.isVisible(active.other) }

    /// Pokazuje lub ukrywa panel. Nie da się ukryć obu: gdy jeden jest ukryty, ukrycie drugiego jest ignorowane.
    /// Ukrycie aktywnego panelu przenosi aktywność na widoczny.
    func setPanelVisible(_ side: PanelSide, _ visible: Bool) {
        guard panelVisibility.setVisible(visible, side: side) else { return }
        active = panelVisibility.resolvedActive(active)
    }

    func togglePanel(_ side: PanelSide) { setPanelVisible(side, !panelVisibility.isVisible(side)) }

    /// Otwiera wolumin z paska bocznego: dyski zawsze w prawym panelu, a gdy jest ukryty — w widocznym.
    func openVolume(_ url: URL) {
        let side = panelVisibility.visibleSide(preferring: .right)
        active = side
        panel(side).navigate(to: url)
    }

    func persist() {
        func ps(_ p: PanelState) -> PanelSettings {
            PanelSettings(path: p.location.isFileURL ? p.location.path : NSHomeDirectory(), sortKey: p.sortKey, sortAscending: p.sortAscending)
        }
        store.save(AppSettings(left: ps(left), right: ps(right), showHidden: showHidden,
                               activePanel: active, operationsExpanded: operationsExpanded,
                               favorites: favorites.map(\.path), recents: recents.map(\.path),
                               inspectorVisible: showInspector,
                               leftTabs: tabsLeft.snapshot, rightTabs: tabsRight.snapshot,
                               leftActiveTab: tabsLeft.activeIndex, rightActiveTab: tabsRight.activeIndex,
                               workspaces: workspaces, hiddenPanel: panelVisibility.hidden))
    }

    // MARK: - Karty

    func newTab() { if activeTabs.addTab() == nil { alertMessage = tr("Osiągnięto limit \(PanelTabs.maxTabs) kart w panelu.") }; persist() }

    func openInNewTab(_ url: URL) {
        guard url.isFileURL else { return }   // karty zdalne nie są obsługiwane — `url.path` zdalnego adresu byłby ścieżką lokalną
        let p = activePanel
        if activeTabs.addTab(from: PanelSettings(path: url.path, sortKey: p.sortKey, sortAscending: p.sortAscending)) == nil {
            alertMessage = tr("Osiągnięto limit \(PanelTabs.maxTabs) kart w panelu.")
        }
        persist()
    }

    func selectTab(_ side: PanelSide, _ index: Int) { active = side; tabs(side).select(index); persist() }
    func closeTab(_ side: PanelSide, _ index: Int) { tabs(side).closeTab(at: index); persist() }
    func nextTab() { activeTabs.selectNext(); persist() }
    func previousTab() { activeTabs.selectPrevious(); persist() }

    /// ⌘W: zamyka kartę; gdy to ostatnia karta panelu — zamyka okno (jak w innych aplikacjach z kartami).
    func closeActiveTabOrWindow() {
        if activeTabs.tabs.count > 1 { closeTab(active, activeTabs.activeIndex) } else { NSApp.keyWindow?.performClose(nil) }
    }

    func closeOtherTabs(_ side: PanelSide, keeping index: Int) {
        let t = tabs(side)
        guard t.tabs.indices.contains(index) else { return }
        let keep = t.tabs[index].id
        while let i = t.tabs.firstIndex(where: { $0.id != keep }) { t.closeTab(at: i) }
        persist()
    }

    func tabTitle(_ p: PanelState) -> String {
        if let r = p.location.remoteLocation {
            let server = connections.profile(r.connectionID)?.name ?? tr("serwer")
            return r.path.isRoot ? server : "\(server): \(r.path.lastComponent ?? "")"
        }
        return p.location.path == "/" ? Locations.rootVolumeName() : p.location.lastPathComponent
    }

    // MARK: - Przestrzenie robocze

    func requestSaveWorkspace() { sheet = .saveWorkspace }

    /// Zwraca komunikat błędu albo `nil`. Nie nadpisuje istniejącej przestrzeni o tej samej nazwie.
    func saveWorkspace(named name: String) -> String? {
        do { try Workspaces.validate(name: name, in: workspaces) } catch { return error.localizedDescription }
        workspaces.append(Workspace(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                    left: tabsLeft.snapshot, leftActive: tabsLeft.activeIndex,
                                    right: tabsRight.snapshot, rightActive: tabsRight.activeIndex, activePanel: active))
        persist()
        return nil
    }

    func applyWorkspace(_ w: Workspace) {
        tabsLeft.replaceAll(with: w.left, activeIndex: w.leftActive)
        tabsRight.replaceAll(with: w.right, activeIndex: w.rightActive)
        active = panelVisibility.resolvedActive(w.activePanel)   // przestrzeń mogła zapamiętać panel, który teraz jest ukryty
        persist()
    }

    func deleteWorkspace(_ w: Workspace) { workspaces.removeAll { $0.id == w.id }; persist() }

    /// Zapamiętuje ostatnie lokalizacje (tylko faktyczne zmiany folderu) i zapisuje ustawienia.
    private func panelChanged(_ panel: PanelState) {
        let path = panel.location.path
        if panel.isRemote { persist(); return }
        if lastRecorded[panel.side] != path {
            lastRecorded[panel.side] = path
            recents = LocationHistory.promoting(path, in: recents.map(\.path)).map(Self.normalized)
        }
        persist()
    }

    // MARK: - Ulubione

    /// Jedna postać ścieżki (np. `/private/tmp` → `/tmp`), żeby ta sama lokalizacja nie dublowała się na listach.
    private static func normalized(_ path: String) -> URL {
        URL(fileURLWithPath: PathSpelling.standardizedPath(path), isDirectory: true)  // bez `stat` na wątku głównym
    }

    func refreshFavoriteAvailability() {
        let paths = favorites.map(\.path)
        availabilityTask?.cancel()
        availabilityTask = Task { [weak self] in
            let existing = await Task.detached(priority: .utility) {
                Set(paths.filter { FileManager.default.fileExists(atPath: $0) })
            }.value
            guard !Task.isCancelled else { return }
            self?.availableFavorites = existing
        }
    }

    func isFavorite(_ url: URL) -> Bool { let path = PathSpelling.standardizedPath(url.path); return favorites.contains { $0.path == path } }

    func addFavorite(_ url: URL) {
        guard !isFavorite(url) else { return }
        favorites.append(Self.normalized(url.path)); persist(); refreshFavoriteAvailability()
    }

    func removeFavorite(_ url: URL) {
        let path = PathSpelling.standardizedPath(url.path)
        favorites.removeAll { $0.path == path }; persist(); refreshFavoriteAvailability()
    }

    func toggleFavoriteForActivePanel() {
        guard !activePanel.isRemote else { return }
        let url = activePanel.location
        if isFavorite(url) { removeFavorite(url) } else { addFavorite(url) }
    }

    func requestFilter() { filterFocusToken += 1 }

    // MARK: - Menu kontekstowe

    /// Akcje z menu kontekstowego działają na klikniętych elementach: jeśli prawy klik trafił poza zaznaczenie,
    /// zaznaczenie zamienia się na ten element (jak w Finderze).
    func select(_ ids: Set<FileEntry.ID>, in panel: PanelState) {
        active = panel.side
        if !ids.isEmpty && !ids.isSubset(of: panel.selection) { panel.selection = ids }
    }

    func applications(toOpen url: URL) -> [URL] { NSWorkspace.shared.urlsForApplications(toOpen: url) }

    func open(_ url: URL, with app: URL) {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func setShowHidden(_ value: Bool) {
        showHidden = value
        for tab in allTabs { tab.setShowHidden(value) }
        persist()
    }

    func refreshAll() { left.reload(); right.reload(); refreshVolumes(); refreshFavoriteAvailability() } // karty w tle odświeżają się przy wyborze

    private func jobFinished(_ job: OperationCenter.Job) {
        OperationHistory.shared.record(OperationHistory.entry(for: job.operation, state: job.state, report: job.report))
        if let open = pendingOpens.removeValue(forKey: job.id) { remoteOpenFinished(job, open) }
        if let sent = pendingSendBacks.removeValue(forKey: job.id) { sendBackFinished(job, fileID: sent.fileID, stamp: sent.stamp) }
        promiseFinished(job)
        backupFinished(job)
        recordUndo(for: job)
        if prefs.notifications { Notifier.shared.finished(job) }
        refreshAll()
        // Błędy mają być widoczne bez szukania — rozwiń obszar operacji.
        if job.state == .failed || job.state == .completedWithIssues { operationsExpanded = true }
    }

    // MARK: - Nawigacja

    func open(_ entries: [FileEntry], in panel: PanelState) {
        if entries.count == 1, let e = entries.first, e.isNavigable {
            panel.navigate(to: e.url)
            return
        }
        if entries.count == 1, let e = entries.first, !panel.isRemote, isBrowsableArchive(e) {
            sheet = .archive(e.url)   // archiwum jak folder: podgląd zawartości i bezpieczne rozpakowanie
            return
        }
        if panel.isRemote {
            openRemote(entries.filter { !$0.isNavigable }, editor: false)
            return
        }
        for e in entries where !e.isNavigable { NSWorkspace.shared.open(e.url) }
    }

    func openSelection() {
        let p = activePanel
        open(p.selectedEntries, in: p)
    }

    func chooseFolder() {
        let p = activePanel
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.allowsMultipleSelection = false
        dialog.directoryURL = p.location
        dialog.prompt = tr("Wybierz")
        dialog.message = tr("Wybierz folder do wyświetlenia w panelu")
        if dialog.runModal() == .OK, let url = dialog.url { p.navigate(to: url) }
    }

    func revealInFinder() {
        guard !activePanel.isRemote else { return }
        let urls = activePanel.selectedEntries.map(\.url)
        if urls.isEmpty { NSWorkspace.shared.open(activePanel.location) } else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    /// Schowek plików: zapisuje zaznaczone elementy jako adresy plików (Finder też je wklei).
    func copyFilesToClipboard() {
        guard !activePanel.isRemote else { return }
        let urls = activePanel.selectedEntries.map(\.url)
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }

    var canPasteFiles: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// Wkleja (kopiuje) pliki ze schowka do folderu aktywnego panelu. Nic nie jest nadpisywane — konflikty obsługuje silnik.
    func pasteFilesFromClipboard() {
        let urls = (NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                     options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { return }
        enqueue(FileOperation(kind: .copy, sources: urls, destination: activePanel.location))
    }

    /// Gdy pole tekstowe (np. filtr) ma fokus, ⌘C/⌘V działają na tekst, nie na pliki.
    var textFieldHasFocus: Bool { NSApp.keyWindow?.firstResponder is NSText }

    func copyPathToPasteboard() {
        let paths = activePanel.selectedEntries.map { $0.url.remoteLocation?.path.string ?? $0.url.path }
        let here = activePanel.location.remoteLocation?.path.string ?? activePanel.location.path
        let text = paths.isEmpty ? here : paths.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Wysuwanie

    /// Wolumin wysuwalny, na którym leży folder aktywnego panelu.
    var ejectableVolumeOfActivePanel: VolumeInfo? {
        guard !activePanel.isRemote else { return nil }
        return VolumeEjector.volume(containing: activePanel.location, in: volumes).flatMap { $0.canEject ? $0 : nil }
    }

    func ejectActivePanelVolume() {
        if let v = ejectableVolumeOfActivePanel { eject(v) }
    }

    func eject(_ volume: VolumeInfo) {
        guard volume.canEject, !ejecting.contains(volume.id) else { return }
        // Nie wysuwamy woluminu, na którym pracuje kolejka operacji.
        let busy = operations.jobs.contains { job in
            guard !job.state.isFinished else { return false }
            let paths = job.operation.sources.map(\.path) + (job.operation.destination.map { [$0.path] } ?? [])
            return paths.contains { VolumeEjector.isInside($0, volume: volume.url.path) }
        }
        if busy {
            alertMessage = tr("Na woluminie „\(volume.name)” trwa operacja z kolejki. Poczekaj na jej zakończenie albo ją anuluj, a potem wysuń wolumin.")
            return
        }
        ejecting.insert(volume.id)
        Task {
            do {
                try await VolumeEjector.eject(volume)
                // Panele pokazujące wysunięty wolumin wracają do katalogu domowego.
                for panel in allTabs where VolumeEjector.isInside(panel.location.path, volume: volume.url.path) {
                    panel.navigate(to: Locations.home)
                }
            } catch {
                alertMessage = error.localizedDescription
            }
            ejecting.remove(volume.id)
            refreshVolumes()
        }
    }

    // MARK: - Operacje

    /// Kopiowanie do tego samego folderu jest dozwolone (powstaje „… kopia”); przeniesienie — nie ma sensu.
    /// Kopiowanie: lokalne ↔ zdalne (upload/pobieranie). Serwer → serwer nie jest obsługiwany.
    var canCopy: Bool { !activePanel.selection.isEmpty && isOtherPanelVisible && !(activePanel.isRemote && otherPanel.isRemote) }
    /// Przenoszenie tylko lokalnie — między lokalnym a zdalnym wyłącznie kopiowanie (żadne źródło nie jest usuwane).
    var canMove: Bool { !activePanel.selection.isEmpty && isOtherPanelVisible && !anyPanelRemote && activePanel.location != otherPanel.location }

    func transferSelection(_ kind: OperationKind) {
        let sources = activePanel.selectedEntries.map(\.url)
        guard !sources.isEmpty, kind == .copy ? canCopy : canMove else { return }
        enqueue(FileOperation(kind: kind, sources: sources, destination: otherPanel.location))
    }

    /// Upuszczenie elementów na panel (z drugiego panelu lub z Findera). Nic nie jest nadpisywane — konflikty obsługuje silnik.
    func handleDrop(_ urls: [URL], onto panel: PanelState, optionHeld: Bool) {
        if panel.isRemote || urls.contains(where: { !$0.isFileURL }) {
            // Z udziałem serwera wyłącznie kopia; serwer → serwer odrzuca silnik z czytelnym komunikatem.
            let sources = urls.filter { $0 != panel.location && $0.deletingLastPathComponent() != panel.location }
            guard !sources.isEmpty else { return }
            if panel.isRemote && sources.contains(where: { !$0.isFileURL }) {
                alertMessage = tr("Kopiowanie bezpośrednio między serwerami nie jest obsługiwane. Pobierz pliki na dysk, a potem wyślij.")
                return
            }
            enqueue(FileOperation(kind: .copy, sources: sources, destination: panel.location))
            return
        }
        let sources = DropPlanner.effectiveSources(urls, destination: panel.location)
        guard !sources.isEmpty else { return }
        let kind = DropPlanner.kind(sources: sources, destination: panel.location, optionHeld: optionHeld)
        operations.enqueue(FileOperation(kind: kind, sources: sources, destination: panel.location))
        operationsExpanded = true
    }

    func requestTrash() {
        let entries = activePanel.selectedEntries
        guard !entries.isEmpty else { return }
        if let loc = activePanel.location.remoteLocation {
            // Na serwerze nie ma Kosza aplikacji — usunięcie może być nieodwracalne, więc pytamy osobno i jasno.
            pendingRemoteDelete = RemoteDeleteRequest(entries: entries,
                                                      serverName: connections.profile(loc.connectionID)?.name ?? tr("serwer"),
                                                      path: loc.path.string)
        } else {
            pendingTrash = entries
        }
    }

    func confirmRemoteDelete() {
        guard let req = pendingRemoteDelete else { return }
        pendingRemoteDelete = nil
        operations.enqueue(FileOperation(kind: .delete, sources: req.entries.map(\.url)))
        operationsExpanded = true
    }

    func confirmTrash() {
        let urls = pendingTrash.map(\.url)
        pendingTrash = []
        guard !urls.isEmpty else { return }
        operations.enqueue(FileOperation(kind: .trash, sources: urls))
        operationsExpanded = true
    }

    func requestNewFolder() { sheet = .newFolder }

    // MARK: - Narzędzia (etap 3)

    func requestBatchRename() {
        guard !activePanel.isRemote else { return }
        let entries = activePanel.selectedEntries
        if !entries.isEmpty { sheet = .batchRename(entries) }
    }
    /// Dwa foldery na tym Macu albo folder na Macu i na serwerze (nie dwa serwery).
    var canCompare: Bool { !(left.isRemote && right.isRemote) && !panelVisibility.isSinglePanel && left.location != right.location }
    func requestCompare() { if canCompare { sheet = .compareFolders } }
    func requestDuplicates() { if !activePanel.isRemote { sheet = .duplicates(activePanel.location) } }

    func applyBatchRename(_ items: [BatchRenameItem]) async -> BatchRename.Outcome {
        let panel = activePanel
        let journal = self.journal
        let outcome = await Task.detached { BatchRename.apply(items, journal: journal) }.value
        panel.reload(selecting: outcome.newURLs)
        recordUndo(tr("zmiana nazw: \(Polish.items(outcome.renamed))"), outcome.moves)
        return outcome
    }

    /// Kopiuje pozycje porównania; pozycje grupowane są według folderu nadrzędnego, więc zachowują strukturę.
    func copyDifferences(_ items: [ComparisonItem], from: URL, to: URL) {
        let grouped = Dictionary(grouping: items) { ($0.relativePath as NSString).deletingLastPathComponent }
        for (parent, group) in grouped.sorted(by: { $0.key < $1.key }) {
            let sources = group.map { FolderSync.child(from, $0.relativePath) }
            let dest = parent.isEmpty ? to : FolderSync.child(to, parent, isDirectory: true)
            enqueue(FileOperation(kind: .copy, sources: sources, destination: dest))
        }
    }

    func trashURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        operations.enqueue(FileOperation(kind: .trash, sources: urls))
        operationsExpanded = true
    }

    func requestRename() {
        if activePanel.selectedEntries.count == 1, let e = activePanel.selectedEntries.first { sheet = .rename(e) }
    }

    /// Zwraca komunikat błędu albo `nil` po sukcesie.
    func createFolder(named name: String) async -> String? {
        let panel = activePanel
        let parent = panel.location
        if let loc = parent.remoteLocation {
            do {
                let child = try loc.appending(name)
                let provider = try await connections.provider(for: loc.connectionID)
                if try await provider.stat(child.path) != nil { return OperationError.nameExists(name).localizedDescription }
                try await provider.makeDirectory(child.path)
                panel.reload(selecting: [child.url])
                return nil
            } catch {
                connections.noteFailure(loc.connectionID, error)
                return ConnectionManager.networkError(error, secrets: []).localizedDescription
            }
        }
        do {
            let url = try await Task.detached { try FileService.createFolder(named: name, in: parent) }.value
            panel.reload(selecting: [url])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func rename(_ entry: FileEntry, to name: String) async -> String? {
        let panel = activePanel
        if let from = entry.url.remoteLocation {
            do {
                let to = try from.parent.appending(name)
                let provider = try await connections.provider(for: from.connectionID)
                if to.path != from.path, try await provider.stat(to.path) != nil { return OperationError.nameExists(name).localizedDescription }
                try await provider.rename(from.path, to: to.path)
                panel.reload(selecting: [to.url])
                return nil
            } catch {
                connections.noteFailure(from.connectionID, error)
                return ConnectionManager.networkError(error, secrets: []).localizedDescription
            }
        }
        do {
            let journal = self.journal
            let url = try await Task.detached { try FileService.rename(entry.url, to: name, journal: journal) }.value
            recordUndo(tr("zmiana nazwy „\(entry.name)”"), [(entry.url, url)])
            panel.reload(selecting: [url])
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
