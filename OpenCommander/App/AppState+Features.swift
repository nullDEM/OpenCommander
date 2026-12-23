import AppKit
import OpenCommanderCore

/// Funkcje przeniesione z pomysłów Strata Files (MIT): ścieżka, paleta, mapa zajętości, synchronizacja,
/// archiwa, Kosz z „Odłóż z powrotem” i tagi.
extension AppState {
    // MARK: - Ścieżka i paleta

    /// Znane miejsca do podpowiedzi ścieżek i palety: ulubione, ostatnie, miejsca systemowe, woluminy.
    var knownPlaces: [URL] {
        var seen = Set<String>(), out: [URL] = []
        for u in favorites + recents + Locations.standard().map(\.2) + volumes.map(\.url) where seen.insert(u.path).inserted {
            out.append(u)
        }
        return out
    }

    func beginPathEditing() {
        guard !activePanel.isRemote else { return }
        editingPathSide = active
    }

    func requestPalette() {
        guard !isBusyWithDialog else { return }
        sheet = .palette
    }

    // MARK: - Mapa zajętości

    /// Zaznaczony folder albo bieżący folder aktywnego panelu (tylko lokalnie).
    func requestDiskUsage() {
        let p = activePanel
        guard !p.isRemote else { alertMessage = tr("Mapa zajętości działa tylko dla folderów na tym Macu."); return }
        let chosen = p.selectedEntries.count == 1 && p.selectedEntries[0].isDirectory && !p.selectedEntries[0].isSymbolicLink
            ? p.selectedEntries[0].url : p.location
        sheet = .diskUsage(chosen)
    }

    /// Pokazuje element w aktywnym panelu (przechodzi do folderu nadrzędnego i zaznacza).
    func reveal(_ url: URL) {
        let p = activePanel
        let parent = url.deletingLastPathComponent()
        if p.location.path == PathSpelling.standardizedPath(parent.path) { p.reload(selecting: [url]) }
        else { p.navigate(to: parent); Task { await p.waitUntilIdle(); p.reload(selecting: [url]) } }
    }

    // MARK: - Synchronizacja

    func runSync(_ plan: SyncPlan, left: URL, right: URL) {
        for op in FolderSync.operations(for: plan, left: left, right: right) { enqueue(op) }
    }

    // MARK: - Archiwa

    /// Rozszerzenia, które dwuklik otwiera jako przeglądarkę archiwum (pozostałe — tylko z menu).
    static let browseOnOpen: Set<String> = ["zip", "tar", "tgz", "tbz", "tbz2", "txz", "gz", "bz2", "xz", "7z", "rar"]

    func isBrowsableArchive(_ e: FileEntry) -> Bool {
        !e.isDirectory && e.url.isFileURL && Self.browseOnOpen.contains(e.url.pathExtension.lowercased())
    }

    func extractArchive(_ archive: URL, into destination: URL) {
        guard archiveActivity == nil else { alertMessage = tr("Trwa już praca na archiwum — poczekaj na jej koniec."); return }
        archiveActivity = tr("Rozpakowywanie „\(archive.lastPathComponent)”…")
        let journal = self.journal
        Task {
            defer { archiveActivity = nil }
            do {
                let result = try await ArchiveTool.extract(archive, into: destination, journal: journal)
                recordHistory(tr("Rozpakowanie „\(archive.lastPathComponent)”"), names: [archive.lastPathComponent],
                              source: archive.deletingLastPathComponent(), destination: destination,
                              result: "→ „\(result.lastPathComponent)”", ok: true)
                refreshAll()
                for p in [left, right] where p.location.path == PathSpelling.standardizedPath(destination.path) { p.reload(selecting: [result]) }
            } catch is CancellationError {
            } catch {
                recordHistory(tr("Rozpakowanie „\(archive.lastPathComponent)”"), names: [archive.lastPathComponent],
                              source: archive.deletingLastPathComponent(), destination: destination,
                              result: tr("nie powiodło się: \(error.localizedDescription)"), ok: false)
                alertMessage = tr("Nie udało się rozpakować „\(archive.lastPathComponent)”: \(error.localizedDescription)")
            }
        }
    }

    func extractSelection(toOtherPanel: Bool) {
        let p = activePanel
        guard !p.isRemote, let archive = p.selectedEntries.first(where: { ArchiveTool.isArchive($0.url) })?.url else { return }
        if toOtherPanel {
            guard isOtherPanelVisible, !otherPanel.isRemote else { alertMessage = tr("Drugi panel musi pokazywać folder na tym Macu."); return }
            extractArchive(archive, into: otherPanel.location)
        } else {
            extractArchive(archive, into: p.location)
        }
    }

    func compressSelection() {
        let p = activePanel
        let items = p.selectedEntries.map(\.url)
        guard !p.isRemote, !items.isEmpty else { return }
        guard archiveActivity == nil else { alertMessage = tr("Trwa już praca na archiwum — poczekaj na jej koniec."); return }
        archiveActivity = tr("Pakowanie \(Polish.items(items.count)) do ZIP…")
        let journal = self.journal, folder = p.location
        Task {
            defer { archiveActivity = nil }
            do {
                let zip = try await ArchiveTool.compress(items, into: folder, journal: journal)
                recordHistory(tr("Pakowanie do ZIP: \(Polish.items(items.count))"), names: items.map(\.lastPathComponent),
                              source: folder, destination: folder, result: "→ „\(zip.lastPathComponent)”", ok: true)
                p.reload(selecting: [zip])
            } catch is CancellationError {
            } catch {
                alertMessage = tr("Nie udało się spakować: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Kosz

    var trashFolder: URL? { PutBack.userTrash.map { PathSpelling.standardized($0) } }

    func isTrash(_ panel: PanelState) -> Bool {
        guard let trash = trashFolder, panel.location.isFileURL else { return false }
        return panel.location.path == trash.path || panel.location.path.hasPrefix(trash.path + "/")
    }

    func openTrash() {
        guard let trash = trashFolder else { return }
        activePanel.navigate(to: trash)
        Task.detached(priority: .utility) { TrashLedger.shared.prune() }
    }

    func canPutBack(_ e: FileEntry) -> Bool { TrashLedger.shared.original(of: e.url) != nil }

    func putBack(_ entries: [FileEntry]) {
        let urls = entries.map(\.url)
        Task {
            let failures = await Task.detached(priority: .userInitiated) { () -> [String] in
                var errors: [String] = []
                for u in urls {
                    do { try PutBack.run(u, ledger: .shared) } catch { errors.append(error.localizedDescription) }
                }
                return errors
            }.value
            recordHistory(tr("Odłożenie z Kosza: \(Polish.items(urls.count))"), names: urls.map(\.lastPathComponent), source: trashFolder,
                          destination: nil, result: failures.isEmpty ? tr("gotowe") : tr("błędy: \(failures.count)"), ok: failures.isEmpty)
            refreshAll()
            if !failures.isEmpty { alertMessage = failures.prefix(5).joined(separator: "\n") }
        }
    }

    // MARK: - Tagi

    /// Standardowe etykiety Findera (nazwy w języku systemu i kolory).
    static var standardTags: [(name: String, color: NSColor)] {
        let names = NSWorkspace.shared.fileLabels, colors = NSWorkspace.shared.fileLabelColors
        return (1..<min(names.count, colors.count)).map { (names[$0], colors[$0]) }
    }

    func toggleTag(_ tag: String, on entries: [FileEntry], in panel: PanelState) {
        let urls = entries.filter { $0.url.isFileURL }.map(\.url)
        guard !urls.isEmpty else { return }
        Task {
            let error = await Task.detached(priority: .userInitiated) { () -> String? in
                do { try FileTags.toggle(tag, on: urls); return nil } catch { return error.localizedDescription }
            }.value
            if let error { alertMessage = tr("Nie udało się zmienić tagu: \(error)") }
            panel.refreshTags()
        }
    }
}
