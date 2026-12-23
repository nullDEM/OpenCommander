import AppKit
import OpenCommanderCore

/// Pobranie pliku z serwera do otwarcia na tym Macu (czeka w kolejce operacji).
struct PendingRemoteOpen {
    let id: UUID
    let entry: FileEntry
    let folder: URL
    let editor: Bool
}

/// Prośba o wysłanie zmienionej kopii z powrotem (pokazywana w oknie potwierdzenia).
struct SendBackRequest: Identifiable {
    let id = UUID()
    let file: RemoteOpenedFile
    let server: String
    let path: String
    /// Plik na serwerze zmienił się (albo zniknął) od pobrania — wysłanie nadpisze tamtą wersję.
    let serverChanged: Bool
}

extension AppState {
    #if DEBUG
    /// Samotest nie otwiera kopii w innych programach (TextEdit itp.).
    static var suppressExternalOpen = false
    #endif

    // MARK: - Pamięć między uruchomieniami

    /// Kopie z poprzedniej sesji wracają na pasek; niewysłane zmiany są od razu widoczne.
    func restoreOpenedRemoteFiles() {
        Task {
            let files = await Task.detached { RemoteOpenedFileStore.default.load() }.value
            let known = Set(openedRemoteFiles.map(\.id))
            let restored = files.filter { f in !known.contains(f.id) && f.remote.remoteLocation.map { connections.profile($0.connectionID) != nil } == true }
            guard !restored.isEmpty else { return }
            openedRemoteFiles = restored + openedRemoteFiles
            startRemoteWatch()
        }
    }

    func saveOpenedRemoteFiles() {
        let files = openedRemoteFiles, previous = openedFilesSave
        // Zapisy jeden po drugim: starsza lista nie może nadpisać nowszej.
        openedFilesSave = Task.detached(priority: .utility) { await previous?.value; try? RemoteOpenedFileStore.default.save(files) }
    }

    // MARK: - Otwieranie

    /// Pobiera wybrane pliki z serwera do osobnych folderów roboczych i otwiera je (domyślnym programem albo edytorem tekstu).
    /// Pobieranie idzie zwykłą kolejką operacji (plik tymczasowy, sprawdzenie rozmiaru).
    func openRemote(_ entries: [FileEntry], editor: Bool) {
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else { return }
        let base = RemoteOpenedFile.defaultBase
        for e in files {
            if let already = openedRemoteFiles.first(where: { $0.remote == e.url }) {
                openLocalCopy(already.local, editor: editor)   // ta sama kopia — bez ponownego pobierania
                continue
            }
            // Ten plik już się pobiera (np. drugi dwuklik): druga kopia robocza tylko by myliła.
            if pendingOpens.values.contains(where: { $0.entry.url == e.url }) { continue }
            let id = UUID()
            let folder = RemoteOpenedFile.folder(for: id, in: base)
            var op = FileOperation(kind: .copy, sources: [e.url], destination: folder)
            op.label = tr("Pobieranie do otwarcia: „\(e.name)”")
            pendingOpens[op.id] = PendingRemoteOpen(id: id, entry: e, folder: folder, editor: editor)
            let operation = op
            Task {
                do {
                    try await Task.detached { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }.value
                } catch {
                    pendingOpens[operation.id] = nil
                    alertMessage = tr("Nie można przygotować folderu na kopię pliku: \(error.localizedDescription)")
                    return
                }
                operations.enqueue(operation)
            }
        }
    }

    func remoteOpenFinished(_ job: OperationCenter.Job, _ open: PendingRemoteOpen) {
        if job.state == .cancelled {
            // Anulowane pobranie: folder kopii jest pusty (`rmdir` niepustego nie ruszy). Po błędzie zostaje, bo można je ponowić.
            let path = open.folder.path
            Task.detached(priority: .utility) { rmdir(path) }
        }
        guard job.state == .completed,
              case .completed(let url?)? = job.report?.results.first?.outcome else { return }
        let remoteBaseline = open.entry.size.map { FileStamp(size: $0, modified: open.entry.modificationDate) }
        Task {
            guard let stamp = await Task.detached(operation: { FileStamp.of(local: url) }).value else { return }
            openedRemoteFiles.append(RemoteOpenedFile(id: open.id, remote: open.entry.url, local: url,
                                                      localBaseline: stamp, remoteBaseline: remoteBaseline))
            openLocalCopy(url, editor: open.editor)
            startRemoteWatch()
        }
    }

    func openLocalCopy(_ url: URL, editor: Bool) {
        #if DEBUG
        if Self.suppressExternalOpen { return }   // samotest nie uruchamia innych programów
        #endif
        if editor, let app = NSWorkspace.shared.urlForApplication(toOpen: .plainText) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Co 2 s sprawdza (w tle, tylko atrybuty) czy kopie zmieniły się od pobrania. Kończy się, gdy nie ma otwartych kopii.
    func startRemoteWatch() {
        guard remoteWatchTask == nil else { return }
        remoteWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let files = self.openedRemoteFiles
                if files.isEmpty { self.remoteWatchTask = nil; return }
                let changed = await Task.detached {
                    Set(files.filter { $0.isModifiedLocally(now: FileStamp.of(local: $0.local)) }.map(\.id))
                }.value
                if changed != self.modifiedRemoteFiles { self.modifiedRemoteFiles = changed }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func serverName(for url: URL) -> String {
        guard let loc = RemoteLocation(url: url), let p = connections.profile(loc.connectionID) else { return tr("serwer") }
        return p.host.isEmpty ? p.name : "\(p.name) (\(p.host))"
    }

    // MARK: - Wysyłanie z powrotem

    /// Sprawdza stan pliku na serwerze i pyta o potwierdzenie (nic nie jest wysyłane automatycznie).
    func requestSendBack(_ file: RemoteOpenedFile) {
        guard let loc = RemoteLocation(url: file.remote) else { return }
        Task {
            let changed: Bool
            do {
                let provider = try await connections.provider(for: loc.connectionID)
                changed = file.serverChanged(now: try await provider.stat(loc.path))
            } catch {
                connections.noteFailure(loc.connectionID, error)
                alertMessage = tr("Nie można sprawdzić pliku na serwerze: \(ConnectionManager.networkError(error, secrets: []).localizedDescription)")
                return
            }
            pendingSendBack = SendBackRequest(file: file, server: serverName(for: file.remote), path: loc.path.string, serverChanged: changed)
        }
    }

    /// Wysyła kopię na miejsce pliku na serwerze: najpierw pod nazwą tymczasową, potem podmiana (stara wersja
    /// jest trzymana jako zapas, dopóki nowa nie jest na miejscu; potem usuwana — na serwerze nie ma Kosza).
    func confirmSendBack(_ r: SendBackRequest) {
        pendingSendBack = nil
        guard let folder = r.file.remoteFolder else { return }
        var op = FileOperation(kind: .copy, sources: [r.file.local], destination: folder, conflictPolicy: .replace)
        op.label = tr("Wysyłanie zmian: „\(r.file.name)” → \(r.server)")
        let operation = op
        let local = r.file.local
        Task {
            // Stan kopii sprzed wysłania: zapisy zrobione w trakcie mają zostać oznaczone jako niewysłane.
            guard let stamp = await Task.detached(operation: { FileStamp.of(local: local) }).value else {
                alertMessage = tr("Nie można odczytać kopii „\(r.file.name)” — niczego nie wysłano.")
                return
            }
            pendingSendBacks[operation.id] = (r.file.id, stamp)
            operations.enqueue(operation)
        }
    }

    func sendBackFinished(_ job: OperationCenter.Job, fileID: UUID, stamp: FileStamp) {
        guard job.state == .completed, let file = openedRemoteFiles.first(where: { $0.id == fileID }),
              let loc = RemoteLocation(url: file.remote) else { return }
        Task {
            let remote = try? await connections.provider(for: loc.connectionID).stat(loc.path)
            guard let idx = openedRemoteFiles.firstIndex(where: { $0.id == fileID }) else { return }
            openedRemoteFiles[idx].markSent(stampBeforeSending: stamp, remote: remote.flatMap { e in e.size.map { FileStamp(size: $0, modified: e.modified) } })
            modifiedRemoteFiles.remove(fileID)
        }
    }

    // MARK: - Zamykanie

    /// Kończy pracę z kopią. Niewysłane zmiany wymagają potwierdzenia; kopia trafia do Kosza (nie jest kasowana).
    func closeRemoteFile(_ file: RemoteOpenedFile, confirmed: Bool = false) {
        if !confirmed && modifiedRemoteFiles.contains(file.id) { pendingCloseRemote = file; return }
        pendingCloseRemote = nil
        openedRemoteFiles.removeAll { $0.id == file.id }
        modifiedRemoteFiles.remove(file.id)
        let folder = file.local.deletingLastPathComponent()
        Task {
            do { try await SystemTrasher().trash(folder) }
            catch { alertMessage = tr("Nie udało się przenieść kopii do Kosza (została w \(folder.path)): \(error.localizedDescription)") }
        }
    }

    // MARK: - Przerwane transfery

    /// Sprząta niewznowione części pobrań starsze niż 7 dni (tylko pliki z prefiksem tymczasowym, w tle).
    static func expirePartialTransfers() {
        Task.detached(priority: .utility) {
            for e in PartialTransfers.shared.expire() where e.direction == .download {
                let url = URL(fileURLWithPath: e.part, isDirectory: false)
                if url.lastPathComponent.hasPrefix(TempJournal.tempPrefix) { try? FileManager.default.removeItem(at: url) }
            }
        }
    }
}
