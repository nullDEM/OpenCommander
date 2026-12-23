import Foundation

/// Wykonuje operacje, w których występuje serwer zdalny. Podpinany do `FileOperationEngine`, więc korzysta z tej samej
/// kolejki, dialogu konfliktów i raportów co operacje lokalne.
public protocol RemoteOperationHandling: Sendable {
    func run(_ op: FileOperation,
             conflictHandler: @escaping FileOperationEngine.ConflictHandler,
             progress: @escaping FileOperationEngine.ProgressHandler) async -> OperationReport
}

/// Silnik transferów lokalny ↔ serwer.
///
/// Zasady bezpieczeństwa:
/// - tylko **kopiowanie** (upload/download) i trwałe usuwanie na serwerze; nie ma przenoszenia ani transferów serwer → serwer;
/// - lokalne źródło nigdy nie jest usuwane po uploadzie;
/// - pobieranie idzie do pliku/folderu tymczasowego (`.opencommander-tmp-…`, w dzienniku `TempJournal`) i dopiero po sukcesie
///   (sprawdzenie rozmiaru) dostaje właściwą nazwę — przerwane pobranie nie wygląda jak kompletny plik;
/// - upload idzie pod nazwą tymczasową na serwerze i jest zmieniany na finalną (tam, gdzie serwer wspiera rename; atomowość NIE jest gwarantowana);
/// - nazwy z serwera są niezaufane: nazwy wychodzące poza katalog docelowy są blokowane;
/// - zdalne dowiązania symboliczne nie są rozwijane; zastąpienie folderu na serwerze jest zabronione;
/// - żadna operacja nie jest ponawiana automatycznie;
/// - wznowienie przerwanego transferu tylko na jawną prośbę (`FileOperation.resume`) i po weryfikacji
///   (rozmiar i data źródła bez zmian, zgodna zakładka do 64 KiB) — inaczej plik idzie od początku;
/// - pliki wewnątrz folderów mogą iść równolegle (`parallelism`), każdy przez własne połączenie (SFTP/FTP)
///   albo przez jedno połączenie, które to obsługuje (WebDAV).
public struct RemoteTransferEngine: RemoteOperationHandling {
    public typealias ProviderResolver = @Sendable (UUID) async throws -> any FileProvider

    let providerFor: ProviderResolver
    /// Dodatkowe połączenia do transferów równoległych (wołający ich nie współdzieli; silnik je zamyka).
    let workerProviderFor: ProviderResolver?
    let parallelism: @Sendable () -> Int
    let partials: PartialTransfers?
    /// Wołane po zerwaniu połączenia lub przekroczeniu czasu (aplikacja oznacza wtedy sesję jako rozłączoną,
    /// żeby ręczne ponowienie połączyło się od nowa). Nic nie jest ponawiane automatycznie.
    let onInterruption: (@Sendable (UUID) async -> Void)?
    let trasher: any Trashing
    let journal: TempJournal?
    static let tempPrefix = TempJournal.tempPrefix
    static let maxDepth = 64
    static let maxParallel = 4

    public init(providerFor: @escaping ProviderResolver, workerProviderFor: ProviderResolver? = nil,
                parallelism: @escaping @Sendable () -> Int = { 1 }, partials: PartialTransfers? = nil,
                onInterruption: (@Sendable (UUID) async -> Void)? = nil,
                trasher: any Trashing = SystemTrasher(), journal: TempJournal? = nil) {
        self.onInterruption = onInterruption
        self.providerFor = providerFor
        self.workerProviderFor = workerProviderFor
        self.parallelism = parallelism
        self.partials = partials
        self.trasher = trasher
        self.journal = journal
    }

    // MARK: - Wejście

    public func run(_ op: FileOperation,
                    conflictHandler: @escaping FileOperationEngine.ConflictHandler,
                    progress: @escaping FileOperationEngine.ProgressHandler) async -> OperationReport {
        let meter = Meter(totalItems: op.sources.count, sink: progress)
        var ctx = Context(conflict: conflictHandler, meter: meter, resume: op.resume, exclusions: op.exclusions,
                          saveAs: op.sources.count == 1 ? op.saveAs : nil, baseline: op.baseline)
        var results: [ItemResult] = []

        func failAll(_ reason: String) -> OperationReport {
            OperationReport(results: op.sources.map { ItemResult(source: $0, outcome: .failed(.other(name: $0.lastPathComponent, reason: reason))) })
        }

        switch op.kind {
        case .move:
            return failAll(tr("przenoszenie między komputerem a serwerem nie jest obsługiwane — użyj kopiowania."))
        case .trash:
            return failAll(tr("na serwerze nie ma Kosza — użyj „Usuń na serwerze”, które jest nieodwracalne."))
        case .delete:
            guard op.sources.allSatisfy(\.isRemoteLocation) else { return failAll(tr("usuwanie trwałe dotyczy tylko zasobów na serwerze.")) }
            for (i, src) in op.sources.enumerated() {
                if Task.isCancelled { results += op.sources[i...].map { ItemResult(source: $0, outcome: .cancelled) }; break }
                meter.begin(index: i, name: src.lastPathComponent)
                let outcome = await deleteItem(src)
                if outcome != .cancelled { meter.finishItem() }
                results.append(ItemResult(source: src, outcome: outcome))
            }
        case .copy:
            guard let dest = op.destination else { return failAll(tr("nie wskazano folderu docelowego.")) }
            if dest.isRemoteLocation {
                guard op.sources.allSatisfy({ $0.isFileURL }) else {
                    return failAll(tr("transfery serwer → serwer są wyłączone — pobierz najpierw na komputer."))
                }
                meter.totalBytes = op.sources.reduce(Int64(0)) { $0 + FileCopier.totalBytes(of: $1) }
            } else {
                guard dest.isFileURL, op.sources.allSatisfy(\.isRemoteLocation) else {
                    return failAll(tr("nieobsługiwana kombinacja źródła i celu."))
                }
            }
            for (i, src) in op.sources.enumerated() {
                if Task.isCancelled { results += op.sources[i...].map { ItemResult(source: $0, outcome: .cancelled) }; break }
                meter.begin(index: i, name: src.lastPathComponent)
                // Jeden element wybrany wprost idzie zawsze; przy zaznaczeniu wielu lista pomijanych działa też na nie.
                if op.sources.count > 1, op.exclusions.matches(src.lastPathComponent, isDirectory: src.hasDirectoryPath) {
                    meter.finishItem()
                    results.append(ItemResult(source: src, outcome: .skipped(tr("jest na liście pomijanych w transferach"))))
                    continue
                }
                let outcome: ItemOutcome = dest.isRemoteLocation
                    ? await uploadItem(src, into: dest, ctx: &ctx)
                    : await downloadItem(src, into: dest, ctx: &ctx)
                if outcome != .cancelled { meter.finishItem() }
                results.append(ItemResult(source: src, outcome: outcome))
            }
        }
        meter.emitFinal()
        let skipped = meter.skippedInside
        return OperationReport(results: results, excludedInside: skipped.excluded, linksInside: skipped.links, permissionsLost: meter.permissionsLost)
    }

    // MARK: - Kontekst i postęp

    struct Context {
        let conflict: FileOperationEngine.ConflictHandler
        let meter: Meter
        let resume: Bool
        var exclusions: NamePatterns = .none
        var saveAs: String?
        var baseline: URL?
        var sticky: ConflictResolution?
    }

    /// Plik do przesłania w ramach folderu (pula równoległa).
    struct TransferJob: Sendable {
        let remote: RemotePath
        let local: URL
        let size: Int64?
        let name: String
        var modified: Date?
    }

    /// Zbiera postęp: bajty bieżącego pliku + zsumowane dotychczasowe. Wołany z wątków providerów — stąd blokada.
    final class Meter: @unchecked Sendable {
        private let lock = NSLock()
        private let totalItems: Int
        private let sink: FileOperationEngine.ProgressHandler
        var totalBytes: Int64?
        private var completed = 0
        private var name: String?
        private var base: Int64 = 0
        /// Bajty bieżących plików — po jednym na „gniazdo” puli równoległej.
        private var inflight: [Int: Int64] = [:]
        private var lastEmit: CFAbsoluteTime = 0
        private var excluded = 0, links = 0, lostModes = 0
        func notePermissionsLost() { lock.withLock { lostModes += 1 } }
        var permissionsLost: Int { lock.withLock { lostModes } }
        func noteExcluded() { lock.withLock { excluded += 1 } }
        func noteLink() { lock.withLock { links += 1 } }
        var skippedInside: (excluded: Int, links: Int) { lock.withLock { (excluded, links) } }

        init(totalItems: Int, sink: @escaping FileOperationEngine.ProgressHandler) { self.totalItems = totalItems; self.sink = sink }

        /// Pobieranie: rozmiar poznajemy dopiero od serwera. Całość znamy na pewno tylko przy jednym elemencie — przy kilku
        /// suma byłaby zaniżona do końca, więc zostaje postęp w elementach. Nieznany rozmiar (`nil`) niczego nie zmienia.
        func learnTotal(_ bytes: Int64?) {
            guard totalItems == 1, let bytes else { return }
            lock.withLock { totalBytes = bytes }
            emit(force: true)
        }

        func begin(index: Int, name: String) { lock.withLock { completed = index; self.name = name; inflight = [:] }; emit(force: true) }
        func fileProgress(_ done: Int64, slot: Int = 0) { lock.withLock { inflight[slot] = done }; emit(force: false) }
        func fileFinished(size: Int64, slot: Int = 0) { lock.withLock { base += size; inflight[slot] = nil } }
        func finishItem() { lock.withLock { completed += 1; inflight = [:] }; emit(force: true) }
        func inflightBytes(slot: Int) -> Int64? { lock.withLock { inflight[slot] } }
        func emitFinal() { lock.withLock { name = nil; inflight = [:] }; emit(force: true) }

        private func emit(force: Bool) {
            let snap: OperationProgress? = lock.withLock {
                let now = CFAbsoluteTimeGetCurrent()
                guard force || now - lastEmit >= 0.1 else { return nil }
                lastEmit = now
                return OperationProgress(completedItems: completed, totalItems: totalItems, currentItemName: name,
                                         bytesDone: base + inflight.values.reduce(0, +), totalBytes: totalBytes)
            }
            if let snap { sink(snap) }
        }
    }

    // MARK: - Mapowanie błędów

    static func outcomeError(_ error: Error, name: String) -> ItemOutcome {
        if error is CancellationError { return .cancelled }
        if let n = error as? NetworkError {
            if n == .cancelled { return .cancelled }
            return .failed(.other(name: name, reason: Redactor.redact(n.localizedDescription)))
        }
        if let o = error as? OperationError { return .failed(o) }
        if let i = error as? Interrupted { return .failed(.other(name: name, reason: i.message)) }
        return .failed(OperationError.map(error, item: name))
    }

    /// Przerwanie, po którym częściowa kopia może się przydać (nie: anulowanie przez użytkownika, nie: błąd danych).
    static func isInterruption(_ error: Error) -> Bool {
        guard let n = error as? NetworkError else { return false }
        return n == .connectionLost || n == .timeout
    }

    /// Błąd z zachowaną częściową kopią: zerwanie, opisane komunikatem z podpowiedzią wznowienia.
    struct Interrupted: LocalizedError, Sendable {
        let message: String
        var errorDescription: String? { message }
    }

    private func noteInterruption(_ error: Error, _ id: UUID) async {
        guard Self.isInterruption(error) || error is Interrupted, let onInterruption else { return }
        await onInterruption(id)
    }

    static func interruptedMessage(_ error: Error, done: Int64, total: Int64) -> String {
        let what = (error as? NetworkError) == .timeout ? tr("Serwer przestał odpowiadać") : tr("Połączenie zostało przerwane")
        let f = ByteCountFormatter()
        return tr("\(what) po \(f.string(fromByteCount: done)) z \(f.string(fromByteCount: total)). Częściowa kopia została zachowana — „Wznów przerwane” przy tym zadaniu dokończy transfer po sprawdzeniu, że plik się nie zmienił.")
    }

    /// Porównuje fragment pliku na serwerze z tym samym fragmentem pliku lokalnego.
    static func sameBytes(provider: any FileProvider, remote: RemotePath, local: URL, offset: Int64, length: Int) async throws -> Bool {
        let theirs = try await provider.read(remote, offset: offset, length: length)
        let fh = try FileHandle(forReadingFrom: local)
        defer { try? fh.close() }
        try fh.seek(toOffset: UInt64(offset))
        let ours = try fh.read(upToCount: length) ?? Data()
        return theirs.count == length && theirs == ours
    }

    static func localSize(_ url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    // MARK: - Pula równoległa

    final class ProblemList: @unchecked Sendable {
        private let lock = NSLock(); private var items: [String] = []
        func append(_ s: String) { lock.withLock { items.append(s) } }
        var all: [String] { lock.withLock { items } }
    }

    final class JobQueue: @unchecked Sendable {
        private let lock = NSLock(); private var jobs: [TransferJob]; private var i = 0
        init(_ jobs: [TransferJob]) { self.jobs = jobs }
        func next() -> TransferJob? { lock.withLock { guard i < jobs.count else { return nil }; defer { i += 1 }; return jobs[i] } }
    }

    /// Błąd jednego pliku w folderze: zapisujemy i idziemy dalej; anulowanie i utrata połączenia przerywają całość.
    static func absorb(_ error: Error, job: TransferJob, into problems: ProblemList, stopWhenFull: Bool = false) throws {
        if stopWhenFull, (error as? NetworkError) == .noSpace { throw error }
        if error is CancellationError || (error as? NetworkError) == .cancelled { throw error }
        if let n = error as? NetworkError, n == .connectionLost || n == .timeout { throw n }
        problems.append("\(job.name): \(Redactor.redact((error as? LocalizedError)?.errorDescription ?? error.localizedDescription))")
    }

    /// Wykonuje pliki z listy: po kolei albo (gdy `parallelism > 1`) kilkoma połączeniami naraz.
    /// Dodatkowe połączenia są otwierane na czas tej pracy i zawsze zamykane; jeśli nie da się ich otworzyć
    /// (np. limit połączeń na serwerze), praca idzie mniejszą liczbą połączeń.
    /// `stopWhenFull`: przy pobieraniu brak miejsca na tym Macu dotyczy wszystkich kolejnych plików, więc kończy całość.
    func runPool(_ jobs: [TransferJob], connectionID: UUID, main: any FileProvider, stopWhenFull: Bool = false,
                 work: @escaping @Sendable (TransferJob, any FileProvider, Int) async throws -> Void) async throws -> [String] {
        let problems = ProblemList()
        let wanted = max(1, min(parallelism(), Self.maxParallel, jobs.count))
        if wanted == 1 {
            for job in jobs {
                try Task.checkCancellation()
                do { try await work(job, main, 0) } catch { try Self.absorb(error, job: job, into: problems, stopWhenFull: stopWhenFull) }
            }
            return problems.all
        }
        var providers: [any FileProvider] = [main]
        var extra: [any FileProvider] = []
        for _ in 1..<wanted {
            if main.capabilities.concurrentTransfers { providers.append(main); continue }
            guard let make = workerProviderFor, let p = try? await make(connectionID) else { break }
            providers.append(p); extra.append(p)
        }
        let queue = JobQueue(jobs)
        let pool = providers
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for (slot, p) in pool.enumerated() {
                    group.addTask {
                        while let job = queue.next() {
                            try Task.checkCancellation()
                            do { try await work(job, p, slot) } catch { try Self.absorb(error, job: job, into: problems, stopWhenFull: stopWhenFull) }
                        }
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            for p in extra { await p.disconnect() }
            throw error
        }
        for p in extra { await p.disconnect() }
        return problems.all
    }

    // MARK: - Konflikty

    private func resolve(source: URL, existing: URL, ctx: inout Context) async -> ConflictResolution {
        if let s = ctx.sticky { return s }
        let d = await ctx.conflict(Conflict(source: source, existing: existing))
        if d.applyToAll { ctx.sticky = d.resolution }
        return d.resolution
    }

    /// „nazwa kopia.ext”, „nazwa kopia 2.ext”… — wolna nazwa na serwerze (sprawdzana przez `stat`).
    private func uniqueRemoteName(_ name: String, isDirectory: Bool, in dir: RemotePath, provider: any FileProvider) async throws -> String {
        let ns = name as NSString
        let ext = isDirectory ? "" : ns.pathExtension
        let base = ext.isEmpty ? name : ns.deletingPathExtension
        var n = 1
        while n < 10_000 {
            let candidate = base + (n == 1 ? tr(" kopia") : tr(" kopia \(n)")) + (ext.isEmpty ? "" : ".\(ext)")
            if try await provider.stat(try dir.appending(candidate)) == nil { return candidate }
            n += 1
        }
        throw NetworkError.conflict(name)
    }

    // MARK: - Upload

    private func uploadItem(_ source: URL, into destDir: URL, ctx: inout Context) async -> ItemOutcome {
        let name = source.lastPathComponent
        guard let loc = RemoteLocation(url: destDir) else { return .failed(.destinationUnavailable(destDir.lastPathComponent)) }
        guard RemotePath.isValidName(name) else { return .failed(.invalidName(tr("„\(name)” nie jest dozwoloną nazwą na serwerze."))) }
        let rv = try? source.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        if rv?.isSymbolicLink == true { return .skipped(tr("dowiązanie symboliczne — pominięto (nie jest wysyłane ani rozwijane)")) }
        guard FileManager.default.fileExists(atPath: source.path) else { return .failed(.sourceMissing(name)) }
        let isDir = rv?.isDirectory == true

        do {
            let provider = try await providerFor(loc.connectionID)
            guard provider.capabilities.write else { throw NetworkError.unsupported("zapis") }
            var finalName = name
            var replacing = false
            var keepMode: FilePermissions?
            if let existing = try await provider.stat(try loc.path.appending(name)) {
                let existingURL = try loc.appending(name).url
                switch await resolve(source: source, existing: existingURL, ctx: &ctx) {
                case .skip: return .skipped(tr("konflikt nazw — pominięto"))
                case .keepBoth: finalName = try await uniqueRemoteName(name, isDirectory: isDir, in: loc.path, provider: provider)
                case .replace:
                    if isDir || existing.isDirectory {
                        return .failed(.other(name: name, reason: tr("zastąpienie folderu na serwerze nie jest obsługiwane (byłoby to nieodwracalne usunięcie całego drzewa) — wybierz „zachowaj obie” albo pomiń.")))
                    }
                    replacing = true
                    if existing.kind == .file { keepMode = FilePermissions(listing: existing.permissions) }
                }
            }
            let target = try loc.path.appending(finalName)
            if isDir {
                try await uploadDirectory(source, to: target, connectionID: loc.connectionID, provider: provider, ctx: ctx)
            } else {
                let candidate = partials?.find(.upload, connectionID: loc.connectionID, remote: loc.path.string, local: source.path)
                try await uploadFile(source, to: target, replacing: replacing, keepMode: keepMode, provider: provider, meter: ctx.meter,
                                     resumable: (loc.connectionID, candidate), resume: ctx.resume)
            }
            return .completed(try loc.appending(finalName).url)
        } catch {
            await noteInterruption(error, loc.connectionID)
            return Self.outcomeError(error, name: name)
        }
    }

    private func uploadDirectory(_ local: URL, to remote: RemotePath, connectionID: UUID, provider: any FileProvider, ctx: Context) async throws {
        let meter = ctx.meter
        var files: [TransferJob] = []
        var problems: [String] = []
        try await collectUploads(local, to: remote, provider: provider, ctx: ctx, depth: 0, files: &files, problems: &problems)
        problems += try await runPool(files, connectionID: connectionID, main: provider) { job, p, slot in
            try await self.uploadFile(job.local, to: job.remote, replacing: false, provider: p, meter: meter, slot: slot)
        }
        if !problems.isEmpty {
            throw NetworkError.other(tr("nie wysłano \(problems.count) elementów w „\(remote.lastComponent ?? "/")”: ") + problems.prefix(3).joined(separator: "; "))
        }
    }

    /// Tworzy na serwerze strukturę folderów (po kolei) i zbiera pliki do wysłania.
    private func collectUploads(_ local: URL, to remote: RemotePath, provider: any FileProvider, ctx: Context, depth: Int,
                                files: inout [TransferJob], problems: inout [String]) async throws {
        guard depth < Self.maxDepth else { throw NetworkError.other(tr("zbyt głęboka struktura folderów (limit \(Self.maxDepth)).")) }
        try Task.checkCancellation()
        guard provider.capabilities.makeDirectory else { throw NetworkError.unsupported(tr("tworzenie folderów")) }
        try await provider.makeDirectory(remote)
        let children = try FileManager.default.contentsOfDirectory(at: local, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for child in children {
            try Task.checkCancellation()
            let cname = child.lastPathComponent
            guard RemotePath.isValidName(cname) else { problems.append(cname); continue }
            let rv = try? child.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if ctx.exclusions.matches(cname, isDirectory: rv?.isDirectory == true && rv?.isSymbolicLink != true) { ctx.meter.noteExcluded(); continue }
            if rv?.isSymbolicLink == true { ctx.meter.noteLink(); continue }
            let target = try remote.appending(cname)
            if rv?.isDirectory == true {
                do { try await collectUploads(child, to: target, provider: provider, ctx: ctx, depth: depth + 1, files: &files, problems: &problems) }
                catch {
                    if error is CancellationError || (error as? NetworkError) == .cancelled || Self.isInterruption(error) { throw error }
                    problems.append("\(cname): \(Redactor.redact((error as? LocalizedError)?.errorDescription ?? error.localizedDescription))")
                }
            } else {
                files.append(TransferJob(remote: target, local: child, size: nil, name: cname))
            }
        }
    }

    /// `resumable`: plik wybrany wprost przez użytkownika (nie z wnętrza folderu) — po przerwaniu jego część zostaje na serwerze
    /// do jawnego wznowienia; `candidate` to część z poprzedniej próby (wznawiana tylko z `resume` i po weryfikacji, inaczej sprzątana).
    private func uploadFile(_ local: URL, to remote: RemotePath, replacing: Bool, keepMode: FilePermissions? = nil, provider: any FileProvider, meter: Meter, slot: Int = 0,
                            resumable: (connectionID: UUID, candidate: PartialTransfers.Entry?)? = nil, resume: Bool = false) async throws {
        let attrs = try? FileManager.default.attributesOfItem(atPath: local.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let localModified = attrs?[.modificationDate] as? Date
        let useTemp = provider.capabilities.rename
        let dir = remote.parent
        var tmp = try dir.appending("\(Self.tempPrefix)\(UUID().uuidString)")
        var offset: Int64 = 0
        if let cand = resumable?.candidate {
            partials?.remove(cand.id)
            let old = RemotePath(parsing: cand.part)
            let ownTemp = (old.lastComponent ?? "").hasPrefix(Self.tempPrefix) && old.parent == dir
            var resumed = false
            if resume, useTemp, ownTemp, provider.capabilities.resumeUpload, cand.sourceUnchanged(size: size, modified: localModified),
               let have = try? await provider.stat(old)?.size,
               let ov = PartialTransfers.overlap(partLength: have, total: size),
               (try? await Self.sameBytes(provider: provider, remote: old, local: local, offset: ov.offset, length: ov.length)) == true {
                tmp = old; offset = have; resumed = true
            }
            if !resumed && ownTemp { try? await provider.delete(old, isDirectory: false) }   // własna pozostałość — idziemy od początku
        }
        let writeTarget = useTemp ? tmp : remote
        // Po nieudanej zmianie nazwy plik tymczasowy może być jedyną kopią nowych danych — wtedy go nie sprzątamy.
        var keepTemp = false
        do {
            if offset > 0 {
                try await provider.upload(from: local, appendingTo: tmp, from: offset) { meter.fileProgress($0, slot: slot) }
            } else {
                try await provider.upload(from: local, to: writeTarget, overwrite: useTemp ? false : replacing) { meter.fileProgress($0, slot: slot) }
            }
            let written = try await provider.stat(writeTarget)
            if let remoteSize = written?.size, remoteSize != size {
                throw NetworkError.invalidResponse(tr("rozmiar na serwerze (\(remoteSize) B) różni się od lokalnego (\(size) B) — transfer uznany za nieudany."))
            }
            if useTemp {
                // Zastępowanie: stary plik najpierw dostaje nazwę zapasową (nie jest kasowany), usuwamy go dopiero po udanej podmianie.
                if let keepMode, FilePermissions(listing: written?.permissions) != keepMode {
                    try await Self.keepPermissions(keepMode, on: tmp, provider: provider, meter: meter)
                }
                var backup: RemotePath?
                if replacing {
                    let bak = try dir.appending("\(Self.tempPrefix)old-\(UUID().uuidString)")
                    try await provider.rename(remote, to: bak)
                    backup = bak
                }
                do { try await provider.rename(tmp, to: remote) } catch {
                    var restored = backup == nil
                    if let bak = backup {
                        // Przywracanie musi się udać także po anulowaniu zadania — stąd osobne zadanie.
                        restored = await Task.detached { (try? await provider.rename(bak, to: remote)) != nil }.value
                    }
                    if replacing && restored {
                        throw NetworkError.other(tr("nie udało się nadać nowemu plikowi docelowej nazwy; stary plik na serwerze został zachowany bez zmian."))
                    }
                    keepTemp = true
                    var msg = tr("plik został wysłany, ale nie udało się nadać mu docelowej nazwy; nowa wersja została na serwerze jako „\(tmp.lastComponent ?? "")”.")
                    if let bak = backup, !restored {
                        msg += tr(" Poprzednia wersja została na serwerze jako „\(bak.lastComponent ?? "")”.")
                    }
                    throw NetworkError.other(msg)
                }
                if let bak = backup { try? await provider.delete(bak, isDirectory: false) } // najlepsza próba; zapas ma prefiks tymczasowy
            }
            meter.fileFinished(size: size, slot: slot)
        } catch {
            // Przerwane połączenie przy pliku wybranym wprost: część zostaje na serwerze do jawnego wznowienia.
            if useTemp, !keepTemp, let r = resumable, let partials, provider.capabilities.resumeUpload, Self.isInterruption(error) {
                partials.add(.init(direction: .upload, connectionID: r.connectionID, remote: dir.string, local: local.path,
                                   part: tmp.string, size: size, modified: localModified))
                throw Interrupted(message: Self.interruptedMessage(error, done: meter.inflightBytes(slot: slot) ?? offset, total: size))
            }
            if useTemp && !keepTemp {
                // Sprzątamy wyłącznie własny plik tymczasowy (najlepsza próba; przy zerwanym połączeniu może zostać).
                // Serwer mógł dokończyć zapis już po anulowaniu/zerwaniu (np. HTTP) — jeśli plik nadal jest, ponawiamy usunięcie krótko.
                await Task.detached {
                    for delay: UInt64 in [0, 300_000_000, 900_000_000] {
                        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                        try? await provider.delete(tmp, isDirectory: false)
                        if (try? await provider.stat(tmp)) == nil { break }
                    }
                }.value
            }
            throw error
        }
    }

    /// Nowa wersja pliku dostaje uprawnienia zastępowanej, zanim zajmie jej miejsce: plik „tylko dla właściciela” nie może
    /// stać się czytelny dla innych, a skrypt przestać być wykonywalny. Odmowa serwera nie zatrzymuje wysyłki, ale trafia do raportu.
    private static func keepPermissions(_ mode: FilePermissions, on path: RemotePath, provider: any FileProvider, meter: Meter) async throws {
        guard provider.capabilities.setPermissions else { meter.notePermissionsLost(); return }
        do { try await provider.setPermissions(path, mode: mode.mode) } catch {
            if error is CancellationError || (error as? NetworkError) == .cancelled || isInterruption(error) { throw error }
            meter.notePermissionsLost()
        }
    }

    // MARK: - Download

    private func downloadItem(_ source: URL, into destDir: URL, ctx: inout Context) async -> ItemOutcome {
        guard let loc = RemoteLocation(url: source), let name = loc.path.lastComponent else {
            return .failed(.sourceMissing(source.lastPathComponent))
        }
        guard let finalTargetBase = LocalMapping.url(for: ctx.saveAs ?? name, in: destDir) else {
            return .failed(.invalidName(tr("„\(name)” (nazwa z serwera) wychodzi poza folder docelowy — zablokowano.")))
        }
        var isDirDest: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destDir.path, isDirectory: &isDirDest), isDirDest.boolValue else {
            return .failed(.destinationUnavailable(destDir.lastPathComponent))
        }
        do {
            let provider = try await providerFor(loc.connectionID)
            guard provider.capabilities.read else { throw NetworkError.unsupported("odczyt") }
            guard let entry = try await provider.stat(loc.path) else { throw NetworkError.notFound(loc.path.string) }

            var isDirectory = entry.isDirectory
            if entry.kind == .symlink {
                guard entry.symlinkTargetIsDirectory == false else { return .skipped(tr("dowiązanie do folderu — pominięto (nie podążamy za zdalnymi dowiązaniami)")) }
                isDirectory = false
            } else if entry.kind == .other {
                return .skipped(tr("specjalny plik na serwerze — pominięto"))
            }

            if ctx.resume, isDirectory, let partials,
               let cand = partials.find(.folder, connectionID: loc.connectionID, remote: loc.path.string, local: destDir.path) {
                let folder = URL(fileURLWithPath: cand.part, isDirectory: true)
                if Self.isRealDirectory(folder), folder.deletingLastPathComponent().path == destDir.path {
                    let done = try await completeFolder(loc, folder: folder, finalTarget: finalTargetBase, provider: provider, ctx: ctx)
                    partials.remove(cand.id)
                    return .completed(done)
                }
                partials.remove(cand.id)   // folder zniknął albo został przeniesiony — zaczynamy od nowa
            }

            var finalTarget = finalTargetBase
            var replacing = false
            if FileOperationEngine.exists(finalTarget) {
                switch await resolve(source: source, existing: finalTarget, ctx: &ctx) {
                case .skip: return .skipped(tr("konflikt nazw — pominięto"))
                case .keepBoth: finalTarget = FileOperationEngine.uniqueURL(for: finalTarget, like: isDirectory ? destDir : finalTarget)
                case .replace: replacing = true
                }
            }

            var tmp = destDir.appendingPathComponent("\(Self.tempPrefix)\(UUID().uuidString)")
            var offset: Int64 = 0
            if !isDirectory, let partials,
               let cand = partials.find(.download, connectionID: loc.connectionID, remote: loc.path.string, local: destDir.path) {
                partials.remove(cand.id)
                let old = URL(fileURLWithPath: cand.part, isDirectory: false)
                let ownTemp = old.lastPathComponent.hasPrefix(Self.tempPrefix) && (cand.part as NSString).deletingLastPathComponent == destDir.path
                var resumed = false
                if ctx.resume, ownTemp, provider.capabilities.resume, cand.sourceUnchanged(size: entry.size, modified: entry.modified),
                   let have = Self.localSize(old), let total = entry.size,
                   let ov = PartialTransfers.overlap(partLength: have, total: total),
                   (try? await Self.sameBytes(provider: provider, remote: loc.path, local: old, offset: ov.offset, length: ov.length)) == true {
                    tmp = old; offset = have; resumed = true
                }
                if !resumed && ownTemp { try? FileManager.default.removeItem(at: old) }   // własna pozostałość — od początku
            }
            let partURL = tmp
            var fetched = false
            journal?.register(.init(tmp: partURL.path, kind: .copy, original: nil))
            defer { journal?.unregister(tmpPath: partURL.path) }
            do {
                if isDirectory {
                    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: false)
                    try await downloadDirectory(loc.path, to: tmp, connectionID: loc.connectionID, provider: provider, ctx: ctx)
                } else {
                    ctx.meter.learnTotal(entry.size)
                    try await downloadFile(loc.path, size: entry.size, modified: entry.modified, to: tmp, from: offset, provider: provider, meter: ctx.meter)
                }
                fetched = true
                if replacing {
                    do { try await trasher.trash(finalTarget) } catch {
                        throw OperationError.trash(error, name: finalTarget.lastPathComponent)
                    }
                }
                try SafeRename.move(tmp, to: finalTarget)
                HiddenFlag.clearTree(at: finalTarget)   // dopiero teraz: flagę może ustawić system w trakcie całego pobierania
            } catch {
                // Zerwane połączenie przy pliku: część zostaje (poza dziennikiem) do jawnego wznowienia.
                if !isDirectory, let partials, provider.capabilities.resume, Self.isInterruption(error),
                   let total = entry.size, let have = Self.localSize(tmp), have > 0, have < total {
                    partials.add(.init(direction: .download, connectionID: loc.connectionID, remote: loc.path.string,
                                       local: destDir.path, part: tmp.path, size: total, modified: entry.modified))
                    throw Interrupted(message: Self.interruptedMessage(error, done: have, total: total))
                }
                if isDirectory, let kept = Self.keepDownloadedPart(tmp, name: ctx.saveAs ?? name, in: destDir, complete: fetched, after: error) {
                    if !fetched {
                        partials?.add(.init(direction: .folder, connectionID: loc.connectionID, remote: loc.path.string,
                                            local: destDir.path, part: kept.path, size: 0, modified: nil))
                    }
                    let message = tr("\(Redactor.redact((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)) To, co udało się pobrać, jest w folderze „\(kept.lastPathComponent)”.")
                    throw Self.isInterruption(error) ? Interrupted(message: message) : NetworkError.other(message)
                }
                try? FileManager.default.removeItem(at: tmp) // wyłącznie nasz plik/folder tymczasowy
                throw error
            }
            return .completed(finalTarget)
        } catch {
            await noteInterruption(error, loc.connectionID)
            return Self.outcomeError(error, name: name)
        }
    }

    /// Nieudane pobranie folderu nie może wyrzucać plików, które już są na dysku (przy dużym folderze to godziny pracy).
    /// Zostają pod nazwą, która nie udaje kompletu. `nil`: nie ma czego zachować albo nie wolno — anulowanie przez
    /// użytkownika i brak miejsca (niedokończony folder zajmowałby resztę dysku); wtedy wołający sprząta.
    static func keepDownloadedPart(_ tmp: URL, name: String, in destDir: URL, complete: Bool, after error: Error) -> URL? {
        if error is CancellationError { return nil }
        if let n = error as? NetworkError, n == .cancelled || n == .noSpace { return nil }
        guard let walker = FileManager.default.enumerator(at: tmp, includingPropertiesForKeys: [.isRegularFileKey]),
              walker.contains(where: { (($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.isRegularFileKey]) })?.isRegularFile == true })
        else { return nil }
        let base = destDir.appendingPathComponent(complete ? tr("\(name) (pobrane)") : tr("\(name) (niepełne)"))
        let target = FileOperationEngine.exists(base) ? FileOperationEngine.uniqueURL(for: base, like: destDir) : base
        guard (try? SafeRename.move(tmp, to: target)) != nil else { return nil }
        HiddenFlag.clearTree(at: target)
        return target
    }

    private func downloadFile(_ remote: RemotePath, size: Int64?, modified: Date?, to tmp: URL, from offset: Int64 = 0, provider: any FileProvider,
                              meter: Meter, slot: Int = 0) async throws {
        if offset > 0 {
            try await provider.download(remote, appendingTo: tmp, from: offset) { meter.fileProgress($0, slot: slot) }
        } else {
            try await provider.download(remote, to: tmp) { meter.fileProgress($0, slot: slot) }
        }
        let got = Self.localSize(tmp) ?? -1
        if let size, got != size {
            throw NetworkError.invalidResponse(tr("pobrano \(got) B zamiast \(size) B — plik jest niekompletny i został odrzucony."))
        }
        if provider.capabilities.reliableMetadata { Self.keepServerDate(modified, on: tmp) }
        meter.fileFinished(size: got, slot: slot)
    }

    /// Pobrany plik dostaje datę modyfikacji z serwera (najlepsza próba; bez niej zostaje data pobrania). Daty z listingu
    /// LIST są przybliżone, więc wołający ich nie przekazuje; wartości bez sensu (1970, daleka przyszłość) też pomijamy.
    static func keepServerDate(_ date: Date?, on file: URL, now: Date = Date()) {
        guard let date, date.timeIntervalSince1970 > 86_400, date < now.addingTimeInterval(86_400) else { return }
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    static func isRealDirectory(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory
    }

    /// Ten sam plik w poprzedniej kopii: zwykły plik o identycznym rozmiarze i dacie. Bez daty z serwera nie zgadujemy.
    static func unchangedCopy(of job: TransferJob, relative: String, in baseline: URL?) -> URL? {
        guard let baseline, let size = job.size, let modified = job.modified else { return nil }
        let url = baseline.appendingPathComponent(relative, isDirectory: false)
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path), (a[.type] as? FileAttributeType) == .typeRegular,
              let stamp = FileStamp.of(local: url), stamp.modified != nil,
              stamp.sameVersion(as: FileStamp(size: size, modified: modified)) else { return nil }
        return url
    }

    /// Dokańcza niepełny folder **na miejscu**, na jawną prośbę: pobiera tylko pliki, których w nim nie ma. Plik o tej samej
    /// nazwie i rozmiarze uznaje za pobrany (treść nie jest porównywana); pliku o innym rozmiarze nie rusza, tylko go zgłasza.
    private func completeFolder(_ loc: RemoteLocation, folder: URL, finalTarget: URL, provider: any FileProvider, ctx: Context) async throws -> URL {
        do {
            try await downloadDirectory(loc.path, to: folder, connectionID: loc.connectionID, provider: provider, ctx: ctx, completing: true)
        } catch {
            if error is CancellationError || (error as? NetworkError) == .cancelled { throw error }
            let message = tr("\(Redactor.redact((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)) To, co udało się pobrać, jest w folderze „\(folder.lastPathComponent)”.")
            throw Self.isInterruption(error) ? Interrupted(message: message) : NetworkError.other(message)
        }
        // Komplet: folder dostaje właściwą nazwę, o ile jest wolna.
        let target = FileOperationEngine.exists(finalTarget) ? FileOperationEngine.uniqueURL(for: finalTarget, like: folder) : finalTarget
        try SafeRename.move(folder, to: target)
        HiddenFlag.clearTree(at: target)
        return target
    }

    private func downloadDirectory(_ remote: RemotePath, to localDir: URL, connectionID: UUID, provider: any FileProvider,
                                   ctx: Context, completing: Bool = false) async throws {
        let meter = ctx.meter
        var files: [TransferJob] = []
        var problems: [String] = []
        try await collectDownloads(remote, to: localDir, provider: provider, ctx: ctx, completing: completing, depth: 0, files: &files, problems: &problems)
        let rootLength = localDir.path.count + 1
        let sizes = files.compactMap(\.size)
        meter.learnTotal(sizes.count == files.count ? sizes.reduce(0, +) : nil)
        problems += try await runPool(files, connectionID: connectionID, main: provider, stopWhenFull: true) { job, p, slot in
            // Folder widoczny dla użytkownika (dokańczanie) dostaje plik dopiero po sprawdzeniu; w folderze tymczasowym to zbędne.
            let part = completing ? job.local.deletingLastPathComponent().appendingPathComponent("\(Self.tempPrefix)\(UUID().uuidString)", isDirectory: false) : job.local
            if completing { self.journal?.register(.init(tmp: part.path, kind: .copy, original: nil)) }
            defer { if completing { self.journal?.unregister(tmpPath: part.path) } }
            do {
                let relative = String(job.local.path.dropFirst(rootLength))
                if p.capabilities.reliableMetadata, let same = Self.unchangedCopy(of: job, relative: relative, in: ctx.baseline),
                   (try? FileCopier.copy(from: same, to: part, onBytes: { _ in })) != nil, Self.localSize(part) == job.size {
                    meter.fileFinished(size: job.size ?? 0, slot: slot)
                } else {
                    if ctx.baseline != nil { try? FileManager.default.removeItem(at: part) }   // nieudany klon — nasz plik
                    try await self.downloadFile(job.remote, size: job.size, modified: job.modified, to: part, provider: p, meter: meter, slot: slot)
                }
                if completing { try SafeRename.move(part, to: job.local) }
            } catch { try? FileManager.default.removeItem(at: part); throw error }   // wyłącznie nasz plik tymczasowy
        }
        if !problems.isEmpty {
            throw NetworkError.other(tr("nie pobrano \(problems.count) elementów z „\(remote.lastComponent ?? "/")”: ") + problems.prefix(3).joined(separator: "; "))
        }
    }

    /// Tworzy lokalnie strukturę folderów (wewnątrz folderu tymczasowego) i zbiera pliki do pobrania.
    private func collectDownloads(_ remote: RemotePath, to localDir: URL, provider: any FileProvider, ctx: Context, completing: Bool, depth: Int,
                                  files: inout [TransferJob], problems: inout [String]) async throws {
        guard depth < Self.maxDepth else { throw NetworkError.other(tr("zbyt głęboka struktura folderów na serwerze (limit \(Self.maxDepth)).")) }
        try Task.checkCancellation()
        let entries = try await provider.list(remote)
        // Serwery rozróżniają wielkość liter, a dysk Maca zwykle nie: „README” i „readme” trafiłyby w ten sam plik.
        let caseSensitive = (try? localDir.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? false
        var taken = Set<String>()
        for e in entries.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            try Task.checkCancellation()
            if ctx.exclusions.matches(e.name, isDirectory: e.kind == .directory) { ctx.meter.noteExcluded(); continue }
            let key = e.name.precomposedStringWithCanonicalMapping
            if e.kind == .file || e.kind == .directory, !taken.insert(caseSensitive ? key : key.lowercased()).inserted {
                problems.append(tr("„\(e.name)” (w tym folderze jest już element o nazwie różniącej się tylko wielkością liter)")); continue
            }
            guard let target = LocalMapping.url(for: e.name, in: localDir) else { problems.append(tr("„\(e.name)” (niedozwolona nazwa)")); continue }
            switch e.kind {
            case .symlink, .other: ctx.meter.noteLink() // nie rozwijamy dowiązań ani plików specjalnych
            case .directory:
                if completing, FileOperationEngine.exists(target) {
                    guard Self.isRealDirectory(target) else { problems.append(tr("„\(e.name)” (w niepełnym folderze jest plik o tej nazwie)")); continue }
                } else {
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
                }
                do { try await collectDownloads(try remote.appending(e.name), to: target, provider: provider, ctx: ctx, completing: completing, depth: depth + 1, files: &files, problems: &problems) }
                catch {   // niedostępny podfolder nie przekreśla reszty (tak samo działa wysyłanie)
                    if error is CancellationError || (error as? NetworkError) == .cancelled || Self.isInterruption(error) { throw error }
                    problems.append("\(e.name): \(Redactor.redact((error as? LocalizedError)?.errorDescription ?? error.localizedDescription))")
                }
            case .file:
                if completing, FileOperationEngine.exists(target) {
                    if let size = e.size, Self.localSize(target) != size || Self.isRealDirectory(target) {
                        problems.append(tr("„\(e.name)” (kopia na tym Macu ma inny rozmiar niż plik na serwerze — zostawiono ją bez zmian)"))
                    }
                    continue
                }
                files.append(TransferJob(remote: try remote.appending(e.name), local: target, size: e.size, name: e.name, modified: e.modified))
            }
        }
    }

    // MARK: - Usuwanie na serwerze

    private func deleteItem(_ source: URL) async -> ItemOutcome {
        guard let loc = RemoteLocation(url: source), let name = loc.path.lastComponent else {
            return .failed(.other(name: source.lastPathComponent, reason: tr("nie można usunąć korzenia serwera.")))
        }
        do {
            let provider = try await providerFor(loc.connectionID)
            guard provider.capabilities.delete else { throw NetworkError.unsupported("usuwanie") }
            guard let entry = try await provider.stat(loc.path) else { return .skipped(tr("już nie istnieje na serwerze")) }
            // Dowiązanie usuwamy jako dowiązanie (nie wchodzimy do celu).
            if entry.isDirectory && entry.kind != .symlink {
                try await deleteTree(loc.path, provider: provider, depth: 0)
            } else {
                try await provider.delete(loc.path, isDirectory: false)
            }
            return .completed(nil)
        } catch {
            await noteInterruption(error, loc.connectionID)
            return Self.outcomeError(error, name: name)
        }
    }

    private func deleteTree(_ path: RemotePath, provider: any FileProvider, depth: Int) async throws {
        guard depth < Self.maxDepth else { throw NetworkError.other(tr("zbyt głęboka struktura folderów (limit \(Self.maxDepth)).")) }
        for e in try await provider.list(path) {
            try Task.checkCancellation()
            let child = try path.appending(e.name)
            if e.kind == .directory { try await deleteTree(child, provider: provider, depth: depth + 1) }
            else { try await provider.delete(child, isDirectory: false) } // pliki i dowiązania
        }
        try Task.checkCancellation()
        try await provider.delete(path, isDirectory: true)
    }
}
