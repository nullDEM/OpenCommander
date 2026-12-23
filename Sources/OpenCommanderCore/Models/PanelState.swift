import Foundation
import Observation

/// Stan jednego panelu: lokalizacja, historia, zaznaczenie, sortowanie, ładowanie i błąd.
@MainActor @Observable
public final class PanelState: Identifiable {
    public let id = UUID()
    public let side: PanelSide
    public private(set) var location: URL
    public private(set) var entries: [FileEntry] = []
    /// Wpisy widoczne po filtrze. Liczone przy zmianie listy, filtra lub wyników wyszukiwania (nie przy każdym odczycie).
    /// Operacje działają wyłącznie na widocznych — nie na ukrytych filtrem.
    public private(set) var visibleEntries: [FileEntry] = []
    public var selection: Set<FileEntry.ID> = []
    /// Filtr nazwy bieżącego folderu. Czyszczony przy zmianie folderu.
    public var filterText = "" { didSet { if filterText != oldValue { recomputeVisible(); pruneSelectionToVisible(); scheduleSearch() } } }
    /// Gdy włączone, filtr przeszukuje też podfoldery (rekurencyjnie), a nie tylko bieżącą listę.
    public var searchSubfolders = true { didSet { if searchSubfolders != oldValue { scheduleSearch(); recomputeVisible(); pruneSelectionToVisible() } } }
    /// Szukanie w treści plików przez Spotlight (zamiast po nazwie w podfolderach).
    public var contentSearch = false { didSet { if contentSearch != oldValue { scheduleSearch(); recomputeVisible(); pruneSelectionToVisible() } } }
    /// Filtry metadanych (rodzaj, data, rozmiar) nałożone na listę i wyniki wyszukiwania.
    public var criteria = FilterCriteria() { didSet { if criteria != oldValue { recomputeVisible(); pruneSelectionToVisible() } } }
    /// Filtr tekstowy lub filtry metadanych zawężają listę.
    public var isNarrowed: Bool { isFiltering || criteria.isActive }
    public private(set) var isSearching = false
    public private(set) var searchTruncated = false
    @ObservationIgnored private var searchResults: [FileEntry]?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    public private(set) var isLoading = false
    public private(set) var loadError: OperationError?
    public private(set) var sortKey: SortKey
    public private(set) var sortAscending: Bool
    public private(set) var showHidden: Bool
    /// Wolne miejsce na woluminie bieżącego folderu (`nil`, dopóki nieznane).
    public private(set) var freeSpace: Int64?
    /// Tagi Findera elementów bieżącego folderu (tylko lokalnie; czytane w tle po załadowaniu listy).
    public private(set) var tags: [FileEntry.ID: [String]] = [:]
    /// Rozmiary folderów liczone na żywo (gdy włączone `liveFolderSizes`): identyfikator → bajty.
    public private(set) var folderSizes: [FileEntry.ID: Int64] = [:]
    public private(set) var isMeasuringFolders = false
    /// Rozmiary folderów na żywo — włącza użytkownik (menu Widok). Nigdy na serwerach ani woluminach sieciowych.
    public var liveFolderSizes = false {
        didSet {
            guard liveFolderSizes != oldValue else { return }
            if liveFolderSizes { startMetadata() } else { sizeTask?.cancel(); sizeTask = nil; isMeasuringFolders = false; folderSizes = [:]; if sortKey == .size { resortForSizes() } }
        }
    }
    @ObservationIgnored private var tagTask: Task<Void, Never>?
    @ObservationIgnored private var sizeTask: Task<Void, Never>?
    public private(set) var back: [URL] = []
    public private(set) var forward: [URL] = []

    @ObservationIgnored public var onStateChange: (() -> Void)?
    /// Listowanie lokalizacji zdalnych (`ocremote://…`); ustawiane przez aplikację. Bez niego zdalny adres kończy się błędem.
    @ObservationIgnored public var remoteLister: (@Sendable (RemoteLocation) async throws -> [FileEntry])?
    /// Odczyt folderu lokalnego (podmieniany w testach).
    @ObservationIgnored var localLister: @Sendable (URL, Bool) async throws -> [FileEntry] = { try await DirectoryLister.list($0, showHidden: $1) }
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var sortTask: Task<Void, Never>?
    /// Zwiększane przy każdej zmianie kolejności i przy każdym załadowaniu — nieaktualne sortowanie w tle jest wtedy odrzucane.
    @ObservationIgnored private var sortGeneration = 0
    /// Czas systemowy (monotoniczny) ostatniego odświeżenia z obserwatora — zmiana zegara nie rozregulowuje odstępu.
    @ObservationIgnored private var lastWatcherReload: TimeInterval = -.infinity
    @ObservationIgnored private var deferredReload: Task<Void, Never>?
    /// Zdarzenie obserwatora przyszło w trakcie ładowania — po jego zakończeniu odświeżamy jeszcze raz.
    @ObservationIgnored private var needsReload = false
    /// Od tylu wpisów sortujemy w tle (poniżej — od razu, bez przeskoku między wątkami).
    nonisolated static let asyncSortThreshold = 1000
    /// Najkrótszy odstęp między odświeżeniami wywołanymi przez obserwatora folderu (folder z ciągłym ruchem nie zaleje interfejsu).
    static let minWatcherReloadInterval: TimeInterval = 0.5
    @ObservationIgnored private var generation = 0
    /// Folder zapamiętany z poprzedniej sesji mógł zniknąć: pierwsze ładowanie pokaże wtedy najbliższy istniejący.
    @ObservationIgnored public var recoversMissingFolder = false
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var watchedPath: String?

    private enum HistoryMode { case push, back, forward, none }

    /// Lokalne adresy są normalizowane tekstowo (bez pytania dysku — wołane na wątku głównym); zdalne bez zmian.
    static func normalize(_ url: URL) -> URL { PathSpelling.standardized(url) }
    /// Klucz tożsamości lokalizacji: ścieżka lokalna albo pełny adres zdalny (ta sama ścieżka na dwóch serwerach to dwie lokalizacje).
    static func key(_ url: URL) -> String { url.isFileURL ? url.path : url.absoluteString }

    public init(side: PanelSide, location: URL, sortKey: SortKey = .name, sortAscending: Bool = true, showHidden: Bool = false) {
        self.side = side
        self.location = Self.normalize(location)
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.showHidden = showHidden
    }

    // MARK: - Pochodne

    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }
    public var isRemote: Bool { location.isRemoteLocation }
    public var canGoUp: Bool {
        if let r = location.remoteLocation { return !r.path.isRoot }
        return location.path != "/"
    }
    /// Filtr działa na całym drzewie pod bieżącym folderem (wyniki mogą leżeć w podfolderach).
    /// Filtr `tag:` działa na bieżącej liście (tagi znamy tylko dla wpisów tego folderu).
    public var isRecursiveSearch: Bool { (searchSubfolders || contentSearch) && isFiltering && !isRemote && !isTagFilter }
    var isTagFilter: Bool { filterText.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("tag:") }
    public var isFiltering: Bool { !filterText.trimmingCharacters(in: .whitespaces).isEmpty }
    public var selectedEntries: [FileEntry] {
        guard !selection.isEmpty else { return [] }
        return visibleEntries.filter { selection.contains($0.id) }
    }
    /// Podsumowanie zaznaczenia w jednym przejściu po liście (pasek stanu woła je raz na odświeżenie widoku).
    public struct SelectionSummary: Equatable, Sendable {
        public var count = 0
        /// Suma rozmiarów zaznaczonych plików, których rozmiar jest znany (foldery nie są liczone).
        public var knownSize: Int64 = 0
        public var withUnknownSize = 0
    }
    // MARK: Zaznaczanie według wzorca

    /// Dodaje do zaznaczenia (albo z niego usuwa) widoczne elementy pasujące do wzorców. Zwraca liczbę pasujących.
    @discardableResult
    public func select(matching patterns: NamePatterns, adding: Bool = true) -> Int {
        let hits = Set(visibleEntries.filter { patterns.matches($0.name, isDirectory: $0.isNavigable) }.map(\.id))
        if adding { selection.formUnion(hits) } else { selection.subtract(hits) }
        return hits.count
    }

    public func invertSelection() { selection = Set(visibleEntries.map(\.id)).subtracting(selection) }

    /// Zaznacza wszystkie widoczne pliki o takich rozszerzeniach, jakie mają zaznaczone pliki.
    public func selectSameExtension() {
        let wanted = Set(selectedEntries.filter { !$0.isNavigable }.map { ($0.name as NSString).pathExtension.lowercased() })
        guard !wanted.isEmpty else { return }
        selection.formUnion(visibleEntries.filter { !$0.isNavigable && wanted.contains(($0.name as NSString).pathExtension.lowercased()) }.map(\.id))
    }

    public var selectionSummary: SelectionSummary {
        var summary = SelectionSummary()
        guard !selection.isEmpty else { return summary }
        for e in visibleEntries where selection.contains(e.id) {
            summary.count += 1
            if let size = e.size ?? folderSizes[e.id] { summary.knownSize += size } else { summary.withUnknownSize += 1 }
        }
        return summary
    }
    public var knownSelectedSize: Int64 { selectionSummary.knownSize }
    public var selectedWithUnknownSize: Int { selectionSummary.withUnknownSize }

    private func recomputeVisible() {
        let base: [FileEntry]
        if isRecursiveSearch, let results = searchResults {
            // Wyniki Spotlight pasują po treści, nie po nazwie — nie filtrujemy ich ponownie po nazwie.
            base = contentSearch ? results : FileFilter.apply(results, text: filterText, tags: tags)
        } else if isRecursiveSearch && contentSearch {
            base = []
        } else {
            base = FileFilter.apply(entries, text: filterText, tags: tags)
        }
        visibleEntries = criteria.apply(base)
    }

    // MARK: - Nawigacja

    public func navigate(to url: URL) { load(Self.normalize(url), mode: .push, select: nil) }

    public func goBack() {
        guard let target = back.last else { return }
        load(target, mode: .back, select: nil)
    }

    public func goForward() {
        guard let target = forward.last else { return }
        load(target, mode: .forward, select: nil)
    }

    public func goUp() {
        guard canGoUp else { return }
        let child = location
        let parent = location.remoteLocation.map { $0.parent.url } ?? PathSpelling.standardized(location.deletingLastPathComponent())
        load(parent, mode: .push, select: [Self.key(child)])
    }

    /// Odświeża bieżący folder. `select` — ścieżki do zaznaczenia po załadowaniu.
    public func reload(selecting select: [URL]? = nil) {
        load(location, mode: .none, select: select.map { Set($0.map { Self.key(Self.normalize($0)) }) })
    }

    public func setShowHidden(_ value: Bool) {
        guard value != showHidden else { return }
        showHidden = value
        reload()
    }

    public func setSort(key: SortKey, ascending: Bool) {
        sortKey = key
        sortAscending = ascending
        sortGeneration &+= 1
        let generation = sortGeneration
        sortTask?.cancel()
        let sizes = folderSizes
        if entries.count < Self.asyncSortThreshold && (searchResults?.count ?? 0) < Self.asyncSortThreshold {
            entries = FileSorter.sorted(entries, by: key, ascending: ascending, folderSizes: sizes)
            searchResults = searchResults.map { FileSorter.sorted($0, by: key, ascending: ascending) }
            recomputeVisible()
            onStateChange?()
            return
        }
        // Duża lista: sortowanie `localizedStandardCompare` trwa długo, więc nie blokujemy głównego wątku.
        onStateChange?()
        let current = entries, results = searchResults
        sortTask = Task { [weak self] in
            let sortedEntries = await Self.sortedInBackground(current, key: key, ascending: ascending, folderSizes: sizes)
            var sortedResults: [FileEntry]?
            if let results { sortedResults = await Self.sortedInBackground(results, key: key, ascending: ascending) }
            guard let self, generation == self.sortGeneration else { return } // w międzyczasie zmieniono kolejność lub załadowano folder
            self.entries = sortedEntries
            self.searchResults = sortedResults
            self.recomputeVisible()
        }
    }

    /// Porządek sortowania jako komparatory tabeli (`Table(sortOrder:)`). Zapis przechodzi przez `setSort`,
    /// więc kolejność jest stosowana tak samo jak po kliknięciu nagłówka kolumny.
    public var sortComparators: [KeyPathComparator<FileEntry>] {
        get {
            let order: SortOrder = sortAscending ? .forward : .reverse
            switch sortKey {
            case .name: return [KeyPathComparator(\FileEntry.name, order: order)]
            case .size: return [KeyPathComparator(\FileEntry.sortSize, order: order)]
            case .kind: return [KeyPathComparator(\FileEntry.kind, order: order)]
            case .date: return [KeyPathComparator(\FileEntry.sortDate, order: order)]
            }
        }
        set {
            guard let first = newValue.first else { return }
            let key: SortKey
            if first.keyPath == \FileEntry.sortSize { key = .size }
            else if first.keyPath == \FileEntry.kind { key = .kind }
            else if first.keyPath == \FileEntry.sortDate { key = .date }
            else { key = .name }
            setSort(key: key, ascending: first.order == .forward)
        }
    }

    /// Sortuje poza głównym wątkiem (małe listy — od razu).
    nonisolated static func sortedInBackground(_ entries: [FileEntry], key: SortKey, ascending: Bool,
                                               folderSizes: [String: Int64] = [:]) async -> [FileEntry] {
        if entries.count < asyncSortThreshold { return FileSorter.sorted(entries, by: key, ascending: ascending, folderSizes: folderSizes) }
        return await Task.detached(priority: .userInitiated) {
            FileSorter.sorted(entries, by: key, ascending: ascending, folderSizes: folderSizes)
        }.value
    }

    // MARK: - Tagi i rozmiary folderów (w tle)

    /// Po załadowaniu listy: tagi (lokalnie) i — gdy włączone — rozmiary folderów. Poprzednie zadania są przerywane.
    private func startMetadata() {
        tagTask?.cancel(); sizeTask?.cancel()
        guard location.isFileURL else { tags = [:]; folderSizes = [:]; isMeasuringFolders = false; return }
        let list = entries, root = location
        tagTask = Task { [weak self] in
            let urls = list.map(\.url)
            let found = await Task.detached(priority: .utility) { FileTags.read(urls) }.value
            guard let self, !Task.isCancelled, self.location == root else { return }
            if found != self.tags { self.tags = found; if self.filterText.lowercased().hasPrefix("tag:") { self.recomputeVisible() } }
        }
        guard liveFolderSizes else { if !folderSizes.isEmpty { folderSizes = [:] }; isMeasuringFolders = false; return }
        let ids = Set(list.map(\.id))
        let kept = folderSizes.filter { ids.contains($0.key) }
        if kept.count != folderSizes.count { folderSizes = kept }
        let folders = list.filter { $0.isDirectory && !$0.isSymbolicLink }
        guard !folders.isEmpty else { isMeasuringFolders = false; return }
        isMeasuringFolders = true
        sizeTask = Task { [weak self] in
            let local = await Task.detached { Self.isLocalVolume(root) }.value
            guard local else { self?.isMeasuringFolders = false; return }
            var pending: [String: Int64] = [:]
            var lastPublish = ContinuousClock.now
            for folder in folders {
                if Task.isCancelled { return }
                let url = folder.url
                let measured = await Task.detached(priority: .utility) { try? FolderSizer.measureSync(url) }.value
                if Task.isCancelled { return }
                if let measured { pending[folder.id] = measured.bytes }
                if ContinuousClock.now - lastPublish > .milliseconds(300) {
                    guard let self, self.location == root else { return }
                    self.folderSizes.merge(pending) { _, new in new }; pending = [:]
                    lastPublish = .now
                }
            }
            guard let self, self.location == root, !Task.isCancelled else { return }
            self.folderSizes.merge(pending) { _, new in new }
            self.isMeasuringFolders = false
            if self.sortKey == .size { self.resortForSizes() }
        }
    }

    private func resortForSizes() { setSort(key: sortKey, ascending: sortAscending) }

    nonisolated static func isLocalVolume(_ url: URL) -> Bool {
        let v = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsBrowsableKey])
        return v?.volumeIsLocal ?? false
    }

    /// Odświeża tagi po ich zmianie przez użytkownika (menu kontekstowe).
    public func refreshTags() { startMetadataTagsOnly() }

    private func startMetadataTagsOnly() {
        tagTask?.cancel()
        guard location.isFileURL else { return }
        let urls = entries.map(\.url), root = location
        tagTask = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { FileTags.read(urls) }.value
            guard let self, !Task.isCancelled, self.location == root else { return }
            self.tags = found
            self.recomputeVisible()
        }
    }

    /// Czeka na zakończenie bieżącego ładowania i sortowania w tle (testy).
    public func waitUntilIdle() async {
        await loadTask?.value
        await sortTask?.value
    }

    // MARK: - Ładowanie

    private func load(_ target: URL, mode: HistoryMode, select: Set<FileEntry.ID>?) {
        loadTask?.cancel()
        generation &+= 1
        let gen = generation
        if !isLoading { isLoading = true }
        let hidden = showHidden
        // Obserwujemy folder *przed* odczytem: zmiana zrobiona w trakcie listowania nie przepadnie (zdarzenie w trakcie
        // ładowania ustawia `needsReload`, a po zatwierdzeniu wyniku folder jest czytany jeszcze raz). Za Strata Files.
        // Samo otwarcie folderu do obserwacji też potrafi czekać na dysk sieciowy, więc dzieje się poza wątkiem głównym.
        let lister = localLister
        loadTask = Task { [weak self] in
            do {
                if target.isFileURL { await self?.watchIfNeeded(target, generation: gen) }
                let list: [FileEntry]
                if let remote = target.remoteLocation {
                    guard let lister = self?.remoteLister else { throw NetworkError.unsupported(tr("brak obsługi połączeń zdalnych")) }
                    list = try await lister(remote).filter { hidden || !$0.isHidden }
                } else {
                    list = try await lister(target, hidden)
                }
                guard let self, gen == self.generation else { return } // nieaktualny wynik
                let key = self.sortKey, ascending = self.sortAscending
                let sorted = await Self.sortedInBackground(list, key: key, ascending: ascending, folderSizes: self.folderSizes)
                guard gen == self.generation else { return }
                self.commit(target, sorted, sortedBy: (key, ascending), mode, select)
            } catch is CancellationError {
                return
            } catch {
                guard let self, gen == self.generation else { return }
                if self.recoversMissingFolder, target == self.location, target.isFileURL {
                    self.recoversMissingFolder = false
                    let near = await Task.detached { Locations.nearestExistingDirectory(target) }.value
                    guard gen == self.generation else { return }
                    if near.path != target.path { self.location = Self.normalize(near); self.load(self.location, mode: .none, select: nil); return }
                }
                self.isLoading = false
                self.loadError = OperationError.map(error, item: target.lastPathComponent)
                // Nie udało się wejść: obserwujemy z powrotem folder, który panel nadal pokazuje.
                if self.location.isFileURL { await self.watchIfNeeded(self.location, generation: gen) } else { self.stopWatching() }
            }
        }
    }

    private func pruneSelectionToVisible() {
        guard !selection.isEmpty else { return }
        let visible = Set(visibleEntries.map(\.id))
        selection = selection.intersection(visible)
    }

    /// Automatyczne odświeżanie po zmianach w bieżącym folderze (dodanie/usunięcie/zmiana nazwy elementu).
    private func watchIfNeeded(_ url: URL, generation gen: Int) async {
        guard gen == generation, watchedPath != url.path else { return }
        watcher?.stop()
        watcher = nil
        watchedPath = url.path
        let onChange: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.reloadIfIdle() } }
        let new = await Task.detached(priority: .userInitiated) { DirectoryWatcher(url: url, onChange: onChange) }.value
        // W trakcie otwierania panel mógł przejść gdzie indziej albo ktoś inny zaczął obserwować ten sam folder.
        guard watchedPath == url.path, watcher == nil else { new?.stop(); return }
        watcher = new
        if gen != generation { reloadIfIdle() }   // inne odświeżenie zdążyło przeczytać folder, zanim zaczęła się obserwacja
    }

    private func stopWatching() { watcher?.stop(); watcher = nil; watchedPath = nil }

    private func reloadIfIdle() {
        guard watchedPath != nil else { return }  // zdarzenie spóźnione po przejściu na serwer zdalny
        let wait = Self.minWatcherReloadInterval - (ProcessInfo.processInfo.systemUptime - lastWatcherReload)
        if wait > 0 {
            // Za wcześnie po poprzednim odświeżeniu: jedno odroczone odświeżenie zbierze wszystkie zdarzenia z tego czasu.
            guard deferredReload == nil else { return }
            deferredReload = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                self.deferredReload = nil
                self.reloadIfIdle()
            }
            return
        }
        guard !isLoading else { needsReload = true; return }   // nie gubimy zmiany, która przyszła w trakcie listowania
        lastWatcherReload = ProcessInfo.processInfo.systemUptime
        reload()
    }

    private func refreshFreeSpace(for url: URL) {
        Task { [weak self] in
            let space = await Task.detached { Locations.freeSpace(at: url) }.value
            guard let self, self.location == url, self.freeSpace != space else { return }
            self.freeSpace = space
        }
    }

    private func commit(_ target: URL, _ list: [FileEntry], sortedBy: (SortKey, Bool), _ mode: HistoryMode, _ select: Set<FileEntry.ID>?) {
        let changed = Self.key(target) != Self.key(location)
        switch mode {
        case .push where changed:
            back.append(location); forward.removeAll()
        case .back:
            forward.append(location); back.removeLast()
        case .forward:
            back.append(location); forward.removeLast()
        default:
            break
        }
        location = target
        if target.isFileURL {
            refreshFreeSpace(for: target)   // obserwacja trwa od początku ładowania
        } else {
            // Serwer zdalny: bez obserwatora zmian (odświeżanie ręczne/po operacjach) i bez informacji o wolnym miejscu.
            stopWatching(); freeSpace = nil
        }
        recoversMissingFolder = false
        if changed { filterText = "" }
        // Kolejność mogła się zmienić w trakcie ładowania — wtedy sortujemy ponownie (rzadko).
        let ordered = sortedBy == (sortKey, sortAscending) ? list : FileSorter.sorted(list, by: sortKey, ascending: sortAscending, folderSizes: folderSizes)
        sortGeneration &+= 1 // odrzuca sortowanie w tle zlecone przed tym załadowaniem
        let listChanged = ordered != entries
        if listChanged { entries = ordered }  // odświeżenie bez zmian nie przerysowuje tabeli
        if listChanged || changed { recomputeVisible() }
        // Przypisujemy tylko przy zmianie, żeby odświeżenie bez zmian niczego nie unieważniało w widokach.
        if loadError != nil { loadError = nil }
        if isLoading { isLoading = false }
        let ids = Set(entries.map(\.id))
        let newSelection: Set<FileEntry.ID>
        if let select {
            newSelection = select.intersection(ids)
        } else if changed {
            newSelection = []
        } else {
            newSelection = selection.intersection(ids)
        }
        if newSelection != selection { selection = newSelection }
        if isRecursiveSearch && !changed { scheduleSearch() }
        // Zapis ustawień i „ostatnie” dotyczą zmiany lokalizacji; samo odświeżenie tej samej listy nie zmienia niczego do zapisania.
        if changed { onStateChange?() }
        if listChanged || changed { startMetadata() }
        if needsReload { needsReload = false; reloadIfIdle() }
    }

    /// Wyszukiwanie w podfolderach z krótkim opóźnieniem (pisanie nie uruchamia setek skanów).
    private func scheduleSearch() {
        searchTask?.cancel()
        guard isRecursiveSearch else {
            searchResults = nil; isSearching = false; searchTruncated = false
            recomputeVisible()
            return
        }
        let query = filterText, root = location, hidden = showHidden, content = contentSearch
        isSearching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            do {
                let result = content
                    ? try await SpotlightSearch.search(root: root, text: query, showHidden: hidden)
                    : try await RecursiveSearch.search(root: root, query: query, showHidden: hidden)
                guard let self, !Task.isCancelled, self.location == root, self.contentSearch == content else { return }
                let key = self.sortKey, ascending = self.sortAscending
                var sorted = await Self.sortedInBackground(result.entries, key: key, ascending: ascending)
                guard !Task.isCancelled, self.location == root else { return }
                if key != self.sortKey || ascending != self.sortAscending {
                    sorted = FileSorter.sorted(sorted, by: self.sortKey, ascending: self.sortAscending)
                }
                self.searchResults = sorted
                self.searchTruncated = result.truncated
                self.isSearching = false
                self.recomputeVisible()
                self.pruneSelectionToVisible()
            } catch is CancellationError {
                return
            } catch {
                self?.isSearching = false
            }
        }
    }
}
