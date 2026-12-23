import AppKit
import OpenCommanderCore

/// Transfery z serwerami: lista pomijanych, dokańczanie folderów, kopie serwera, uprawnienia, resztki i przeciąganie do Findera.
extension AppState {
    /// Kopiowanie z udziałem serwera dostaje listę pomijanych z ustawień; pozostałe operacje bez zmian.
    func enqueue(_ operation: FileOperation, expand: Bool = true) {
        var op = operation
        if op.involvesRemote, op.kind == .copy, op.backupID == nil { op.exclusions = prefs.exclusions }
        operations.enqueue(op)
        if expand { operationsExpanded = true }
    }

    // MARK: - Dokończenie folderu

    func canFinishDownload(_ e: FileEntry) -> Bool { e.isDirectory && e.url.isFileURL && PartialTransfers.shared.incompleteFolder(at: e.url) != nil }

    func finishDownload(_ e: FileEntry) {
        guard let partial = PartialTransfers.shared.incompleteFolder(at: e.url), let profile = connections.profile(partial.connectionID) else {
            alertMessage = tr("Nie ma już zapisanego połączenia, z którego pobierano ten folder."); return
        }
        let source = RemoteLocation(connectionID: partial.connectionID, path: RemotePath(parsing: partial.remote)).url
        var op = FileOperation(kind: .copy, sources: [source], destination: URL(fileURLWithPath: partial.local, isDirectory: true), resume: true)
        op.label = tr("Dokańczanie: „\(source.lastPathComponent)” z „\(profile.name)”")
        enqueue(op)
    }

    // MARK: - Kopie serwera

    enum BackupStart { case started, alreadyRunning, noConnection }

    @discardableResult
    func runBackup(_ backup: ServerBackup) -> BackupStart {
        guard connections.profile(backup.connectionID) != nil else { alertMessage = tr("Połączenie dla kopii „\(backup.name)” zostało usunięte."); return .noConnection }
        guard !operations.jobs.contains(where: { $0.operation.backupID == backup.id && !$0.state.isFinished }) else { return .alreadyRunning }
        enqueue(backup.operation())
        return .started
    }

    func backupFinished(_ job: OperationCenter.Job) {
        guard let id = job.operation.backupID, let i = prefs.backups.firstIndex(where: { $0.id == id }) else { return }
        prefs.backups[i].lastRun = Date()
        prefs.backups[i].lastResult = job.report?.summary
        // Podstawą następnej kopii jest tylko kopia udana w całości.
        if job.state == .completed, case .completed(let url?)? = job.report?.results.first?.outcome { prefs.backups[i].lastSnapshot = url.path }
    }

    // MARK: - Resztki na serwerze

    func requestLeftovers() { if activePanel.isRemote { sheet = .leftovers(activePanel.location) } }

    func deleteLeftovers(_ items: [RemoteLeftovers.Item], connectionID: UUID) {
        let urls = items.map { RemoteLocation(connectionID: connectionID, path: $0.path).url }
        guard !urls.isEmpty else { return }
        var op = FileOperation(kind: .delete, sources: urls)
        op.label = tr("Sprzątanie resztek na serwerze: \(Polish.items(urls.count))")
        enqueue(op)
    }

    // MARK: - Uprawnienia

    func requestPermissions() {
        let entries = activePanel.selectedEntries.filter { !$0.isSymbolicLink }
        if !entries.isEmpty { sheet = .permissions(entries) }
    }

    func applyPermissions(_ change: PermissionChange, to entries: [FileEntry]) async -> PermissionChange.Outcome {
        var out = PermissionChange.Outcome()
        let local = entries.map(\.url).filter(\.isFileURL)
        if !local.isEmpty { out = await Task.detached { change.apply(to: local) }.value }
        let remote = entries.compactMap(\.url.remoteLocation)
        for (i, loc) in remote.enumerated() {
            do {
                let r = try await change.apply(to: loc.path, provider: try await connections.provider(for: loc.connectionID))
                out.changed += r.changed; out.failures += r.failures
            } catch {
                connections.noteFailure(loc.connectionID, error)
                let e = ConnectionManager.networkError(error, secrets: [])
                out.failures.append("„\(loc.path.lastComponent ?? "/")”: \(e.localizedDescription)")
                // Bez połączenia dalsze próby nie mają sensu, ale każdy pominięty element ma być widoczny.
                guard e == .cancelled || e.leavesOutcomeUnknown else { continue }
                out.failures += remote[(i + 1)...].map { tr("„\($0.path.lastComponent ?? "/")”: pominięto, bo połączenie zostało przerwane.") }
                break
            }
        }
        recordHistory(tr("Zmiana uprawnień na \(change.mode.octal)"), names: entries.map(\.name), source: entries.first?.url.deletingLastPathComponent(), destination: nil,
                      result: out.failures.isEmpty ? tr("zmieniono: \(out.changed)") : tr("zmieniono: \(out.changed), błędy: \(out.failures.count)"), ok: out.failures.isEmpty)
        refreshAll()
        return out
    }

    // MARK: - Przeciąganie z serwera do Findera

    /// Finder wskazał miejsce: pobieranie idzie zwykłą kolejką, a Finder dostaje plik, gdy ten jest kompletny.
    func fulfilPromise(_ remote: URL, at target: URL, completion: @escaping (Error?) -> Void) {
        var op = FileOperation(kind: .copy, sources: [remote], destination: target.deletingLastPathComponent(), conflictPolicy: .keepBoth)
        op.saveAs = target.lastPathComponent
        op.label = tr("Pobieranie: „\(remote.lastPathComponent)” → „\(target.deletingLastPathComponent().lastPathComponent)”")
        promises[op.id] = completion
        enqueue(op)
    }

    func promiseFinished(_ job: OperationCenter.Job) {
        guard let completion = promises.removeValue(forKey: job.id) else { return }
        if job.state == .completed { completion(nil) }
        else if job.state == .cancelled { completion(CocoaError(.userCancelled)) }
        else { completion(job.report?.failures.first?.1 ?? CocoaError(.fileReadUnknown)) }
    }
}
