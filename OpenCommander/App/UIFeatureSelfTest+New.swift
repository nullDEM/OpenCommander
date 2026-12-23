#if DEBUG
import AppKit
import OpenCommanderCore

/// Samotest funkcji z wersji 0.3 (`OC_UI_SELFTEST=new`): w kopii testowej, na katalogu tymczasowym i testowym serwerze SFTP.
@available(macOS 15.0, *)
extension UIFeatureSelfTest {
    private static func text(_ u: URL) -> String? { try? String(contentsOf: u, encoding: .utf8) }
    private static func has(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }
    /// Całe okno robi skrypt po numerze okna (pasek boczny i szkło nie wychodzą w `cacheDisplay`).
    private static func windowShot(_ name: String) async { print("OKNO \(mainWindow?.windowNumber ?? 0) \(name)"); fflush(stdout); await wait(1.2) }
    private static func put(_ s: String, _ u: URL, date: Date? = nil) {
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(s.utf8).write(to: u)
        if let date { try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: u.path) }
    }
    private static func pick(_ p: PanelState, _ names: String...) { p.selection = Set(p.entries.filter { names.contains($0.name) }.map(\.id)) }
    private static func show(_ p: PanelState, _ u: URL) async { p.navigate(to: u); await p.waitUntilIdle(); await wait(0.3) }
    private static func sheetShot(_ state: AppState, _ sheet: ActiveSheet, _ name: String, _ shots: String?, delay: Double = 1) async {
        state.sheet = sheet
        let ok = await until(4) { sheetWindow() != nil }
        await wait(delay)
        if let s = sheetWindow() { shot(name, shots, window: s) }
        check(ok, "okno „\(name)” otwarte")
        state.sheet = nil
        _ = await until(3) { sheetWindow() == nil }
        await wait(0.3)
    }

    static func runNew(_ state: AppState, data: URL, shots: String?) async {
        await wait(2)
        guard Bundle.main.bundleIdentifier?.hasSuffix(".test") == true, let window = mainWindow else { check(false, "kopia testowa z oknem"); return }
        AppState.suppressExternalOpen = true
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
        let work = data.appendingPathComponent("nowe", isDirectory: true), other = data.appendingPathComponent("nowe-cel", isDirectory: true)
        try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        for n in ["a.jpg", "b.jpg", "c.txt", "d.swift", "e.zip", "f.pdf", "g.mp3", "h.mov"] { put(n, work.appendingPathComponent(n)) }
        state.prefs.exclusionsEnabled = false; state.prefs.speedLimit = 0; state.prefs.backups = []
        await show(state.left, work); await show(state.right, other); state.active = .left

        // Zaznaczanie
        check(state.left.select(matching: NamePatterns("*.jpg")) == 2 && state.left.selection.count == 2, "zaznaczanie według wzorca *.jpg")
        state.left.invertSelection(); check(state.left.selection.count == 6, "odwrócenie zaznaczenia")
        pick(state.left, "a.jpg"); state.left.selectSameExtension(); check(state.left.selection.count == 2, "zaznaczanie tego samego rozszerzenia")
        await sheetShot(state, .selectPattern, "40-wzorzec", shots)

        // Kolory i gęstość
        state.prefs.typeColors = true; state.prefs.density = .relaxed; pick(state.left, "a.jpg"); await wait(0.8)
        check(tables(window).first?.rowHeight == 28, "gęstość listy: wiersz 28 pt")
        await windowShot("41-kolory-luzna")
        state.prefs.density = .compact; await wait(0.5); check(tables(window).first?.rowHeight == 18, "gęstość listy: wiersz 18 pt"); await windowShot("42-kolory-zwarta")
        let mode = state.appearanceMode; state.appearanceMode = .dark; await wait(0.8); await windowShot("43-kolory-ciemny"); state.appearanceMode = mode
        state.prefs.typeColors = false; state.prefs.density = .normal

        // Cofnij: nazwa i przeniesienie
        if let e = state.left.entries.first(where: { $0.name == "c.txt" }) {
            _ = await state.rename(e, to: "z.txt"); await state.left.waitUntilIdle()
            check(await until(3) { state.undoSteps.count == 1 }, "zmiana nazwy zapamiętana do cofnięcia („\(state.undoTitle)”)")
            window.makeFirstResponder(tables(window).first)
            state.undo(); check(await until(3) { has(work.appendingPathComponent("c.txt")) && !has(work.appendingPathComponent("z.txt")) }, "⌘Z przywraca nazwę")
        }
        await show(state.left, work); pick(state.left, "d.swift", "e.zip"); state.transferSelection(.move); await state.operations.waitUntilIdle()
        check(has(other.appendingPathComponent("d.swift")), "przeniesiono do drugiego panelu")
        _ = await until(3) { state.undoSteps.count == 1 }
        state.undo(); check(await until(3) { has(work.appendingPathComponent("d.swift")) && has(work.appendingPathComponent("e.zip")) }, "⌘Z przywraca przeniesione pliki")

        // Uprawnienia i sumy
        await show(state.left, work)
        if let e = state.left.entries.first(where: { $0.name == "c.txt" }) {
            let r = await state.applyPermissions(PermissionChange(mode: FilePermissions(mode: 0o600)), to: [e])
            check(r.failures.isEmpty && FilePermissions.read(e.url)?.octal == "600", "uprawnienia lokalne 600")
            await sheetShot(state, .permissions([e]), "44-uprawnienia", shots)
        }
        await sheetShot(state, .checksums([work.appendingPathComponent("a.jpg"), work.appendingPathComponent("b.jpg")]), "45-sumy", shots)
        if let h = try? await Checksums.sha256(work.appendingPathComponent("a.jpg")) {
            let sums = work.appendingPathComponent("suma.sha256"); put("\(h)  a.jpg\n\(h)  b.jpg\n\(h)  brak.jpg\n", sums)
            await sheetShot(state, .checksums([sums]), "46-sumy-sprawdzanie", shots)
        }
        await sheetShot(state, .transferOptions, "47-ustawienia-transferow", shots)

        // Import serwerów (plik tymczasowy)
        let fz = data.appendingPathComponent("sitemanager.xml")
        put("<?xml version=\"1.0\"?><FileZilla3><Servers><Server><Host>ftp.przyklad.pl</Host><Port>21</Port><Protocol>4</Protocol><Logontype>1</Logontype><User>ola</User><Pass encoding=\"base64\">dGFqbmU=</Pass><Name>Przykład</Name></Server></Servers></FileZilla3>", fz)
        setenv("OC_SERVER_IMPORT", fz.path, 1)
        await sheetShot(state, .importServers, "48-import-serwerow", shots)

        // Usługi i „Otwórz za pomocą”
        let pb = NSPasteboard(name: .init("oc-test-\(UUID().uuidString)")); pb.clearContents(); pb.writeObjects([other as NSURL])
        var err: NSString = ""
        if let d = NSApp.delegate as? AppDelegate ?? (NSApp.servicesProvider as? AppDelegate) { withUnsafeMutablePointer(to: &err) { d.openInOpenCommander(pb, userData: "", error: AutoreleasingUnsafeMutablePointer($0)) } }
        pb.releaseGlobally()
        check(await until(3) { state.left.location.lastPathComponent == "nowe-cel" }, "usługa „Otwórz w OpenCommanderze” otwiera folder")

        // Powiadomienia (sama treść — wysyłka wymaga zgody systemowej)
        if let job = state.operations.jobs.first {
            check(Notifier.content(for: job, active: false) == nil && Notifier.content(for: job, active: true) == nil, "krótka udana operacja nie powiadamia")
        }

        let env = ProcessInfo.processInfo.environment
        if let port = env["OC_SFTP_PORT"].flatMap(Int.init), let srv = env["OC_SFTP_ROOT"] {
            await newRemote(state, port: port, server: URL(fileURLWithPath: srv, isDirectory: true), work: data.appendingPathComponent("zdalne", isDirectory: true), shots: shots)
        }
    }

    private static func newRemote(_ state: AppState, port: Int, server srv: URL, work: URL, shots: String?) async {
        let old = Date(timeIntervalSince1970: 1_700_000_000), www = srv.appendingPathComponent("www", isDirectory: true)
        put("index", www.appendingPathComponent("index.html"), date: old); put("styl", www.appendingPathComponent("css/a.css"), date: old)
        put("śmieci", www.appendingPathComponent("node_modules/x.js"), date: old)
        put("resztka", www.appendingPathComponent(".opencommander-tmp-STARA"), date: old)
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        for p in state.connections.profiles where p.host == "127.0.0.1" { await state.connections.remove(p.id, deleteSecrets: true) }
        guard let saved = try? state.connections.save(ConnectionProfile(name: "Test SFTP", proto: .sftp, host: "127.0.0.1", port: port, username: "ola", initialPath: ""), password: "tajne-haslo-123", rememberPassword: false) else { check(false, "profil"); return }
        state.active = .left; state.openConnection(saved.id)
        _ = await until(8) { state.hostKeyPrompts.current != nil || state.left.isRemote }
        state.hostKeyPrompts.current?.answer(true)
        guard await until(8, { state.left.entries.contains { $0.name == "www" } }) else { check(false, "połączenie z serwerem testowym"); return }
        func at(_ p: String) -> URL { RemoteLocation(connectionID: saved.id, path: RemotePath(parsing: p)).url }
        await show(state.right, work)

        // Lista pomijanych i data z serwera
        state.prefs.exclusionsText = "node_modules"; state.prefs.exclusionsEnabled = true
        await show(state.left, at("/")); pick(state.left, "www"); state.transferSelection(.copy); await state.operations.waitUntilIdle()
        let got = work.appendingPathComponent("www", isDirectory: true)
        check(has(got.appendingPathComponent("index.html")) && !has(got.appendingPathComponent("node_modules")), "lista pomijanych działa przy pobieraniu (\(state.operations.jobs.last?.report?.summary ?? ""))")
        check(await Task.detached { FileStamp.of(local: got.appendingPathComponent("index.html"))?.modified }.value == old, "pobrany plik ma datę z serwera")

        // Porównanie z serwerem
        put("index zmieniony", got.appendingPathComponent("index.html")); put("nowy", got.appendingPathComponent("nowy.txt"))
        try? FileManager.default.removeItem(at: got.appendingPathComponent(".opencommander-tmp-STARA"))
        await show(state.left, at("/www")); await show(state.right, got)
        check(state.canCompare, "porównanie dostępne dla folderu na Macu i na serwerze")
        await sheetShot(state, .compareFolders, "49-porownanie-z-serwerem", shots, delay: 2)
        if let p = try? await state.connections.provider(for: saved.id),
           let d = try? await FolderComparison.compareWithServer(left: at("/www"), right: got, provider: p, exclusions: state.prefs.exclusions),
           let plan = try? FolderSync.plan(d, mode: .rightToLeft) {
            check(plan.toLeft.sorted() == ["index.html", "nowy.txt"], "plan wysyła tylko zmiany (\(plan.toLeft))")
            state.runSync(plan, left: at("/www"), right: got); await state.operations.waitUntilIdle()
            check(text(www.appendingPathComponent("index.html")) == "index zmieniony" && text(www.appendingPathComponent("nowy.txt")) == "nowy", "zmiany są na serwerze")
        } else { check(false, "porównanie z serwerem") }

        // Uprawnienia na serwerze
        await show(state.left, at("/www"))
        if let e = state.left.entries.first(where: { $0.name == "index.html" }) {
            let r = await state.applyPermissions(PermissionChange(mode: FilePermissions(mode: 0o640)), to: [e])
            check(r.failures.isEmpty && FilePermissions.read(www.appendingPathComponent("index.html"))?.octal == "640", "chmod 640 na serwerze (\(r.failures))")
        }
        await sheetShot(state, .permissions(state.left.entries.filter { $0.name == "css" }), "50-uprawnienia-serwer", shots)

        // Resztki
        await sheetShot(state, .leftovers(at("/www")), "51-resztki", shots, delay: 2)
        if let p = try? await state.connections.provider(for: saved.id), let r = try? await RemoteLeftovers.scan(p, root: RemotePath(parsing: "/www"), recursive: true) {
            check(r.items.count == 1 && r.items[0].isSafeToSuggest, "znaleziono resztkę po przerwanej wysyłce")
            state.deleteLeftovers(r.items, connectionID: saved.id); await state.operations.waitUntilIdle()
            check(!has(www.appendingPathComponent(".opencommander-tmp-STARA")) && has(www.appendingPathComponent("index.html")), "usunięto tylko resztkę")
        }

        // Kopia serwera, dwa razy
        let copies = work.appendingPathComponent("kopie", isDirectory: true); try? FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
        state.prefs.backups = [ServerBackup(name: "strona", connectionID: saved.id, remotePath: "/www", folder: copies.path)]
        for n in 1...2 {
            if let b = state.prefs.backups.first { state.runBackup(b) }
            await state.operations.waitUntilIdle(); await wait(1.1)
            let made = await Task.detached { ((try? FileManager.default.contentsOfDirectory(atPath: copies.path)) ?? []).count }.value
            check(made == n && state.prefs.backups.first?.lastSnapshot != nil, "kopia serwera nr \(n) (\(state.prefs.backups.first?.lastResult ?? "brak"))")
        }
        check(state.prefs.backups.first?.lastSnapshot.map { has(URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("node_modules/x.js")) } == true, "kopia serwera jest pełna mimo listy pomijanych")
        await sheetShot(state, .serverBackups, "52-kopie-serwera", shots)

        // Przeciąganie do Findera: obietnica pliku i jej spełnienie
        if let t = tables(mainWindow!).first, let row = state.left.visibleEntries.firstIndex(where: { $0.name == "index.html" }) {
            let w = t.dataSource?.tableView?(t, pasteboardWriterForRow: row) as? NSFilePromiseProvider
            check(w?.fileType == "public.html", "element z serwera jest obietnicą pliku (\(w?.fileType ?? "brak"))")
            var finished: Bool?
            if let w { w.delegate?.filePromiseProvider(w, writePromiseTo: work.appendingPathComponent("upuszczony.html")) { finished = $0 == nil } }
            check(await until(6) { finished == true } && text(work.appendingPathComponent("upuszczony.html")) == "index zmieniony", "plik upuszczony w Finderze pobrany")
        }

        // Limit prędkości i dwa tory: długie pobieranie nie blokuje kopiowania na Macu
        try? Data(count: 3_000_000).write(to: www.appendingPathComponent("wolny.bin")); state.prefs.speedLimit = 1000
        await wait(2.2)   // dostawca pamięta listing folderu przez 2 s, a plik dołożyliśmy z boku
        let slow = FileOperation(kind: .copy, sources: [at("/www/wolny.bin")], destination: work), t0 = Date()
        put("x", work.appendingPathComponent("zrodlo/lokalny.txt"))
        let quick = FileOperation(kind: .copy, sources: [work.appendingPathComponent("zrodlo/lokalny.txt")], destination: copies)
        state.enqueue(slow); state.enqueue(quick)
        func job(_ o: FileOperation) -> OperationState? { state.operations.jobs.first { $0.id == o.id }?.state }
        check(await until(1.5) { job(quick) == .completed } && job(slow) == .running, "kopiowanie na Macu nie czeka na pobieranie z serwera (\(String(describing: job(quick))), \(String(describing: job(slow))))")
        await wait(0.5); await windowShot("53-dwa-tory")
        await state.operations.waitUntilIdle(); let took = Date().timeIntervalSince(t0)
        check(took > 2.2 && took < 6, "limit 1 MB/s: 3 MB w \(String(format: "%.1f", took)) s"); state.prefs.speedLimit = 0

        // Otwarty plik zapamiętany w JSON
        await show(state.left, at("/www")); pick(state.left, "wolny.bin"); state.prefs.speedLimit = 250; state.openSelection()
        state.openSelection()   // drugi dwuklik, zanim pierwsze pobranie się skończy
        check(state.pendingOpens.count == 1, "dwa szybkie otwarcia tego samego pliku = jedno pobranie")
        if let (job, open) = state.pendingOpens.first {
            _ = await until(3) { state.operations.jobs.contains { $0.id == job && $0.state == .running } }
            await wait(0.3); let existed = await Task.detached { FileManager.default.fileExists(atPath: open.folder.path) }.value
            state.operations.cancel(job); await state.operations.waitUntilIdle()
            let folder = open.folder.path, cancelled = state.operations.jobs.first { $0.id == job }?.state == .cancelled
            await wait(0.4)
            let left = await Task.detached { FileManager.default.fileExists(atPath: folder) }.value
            check(existed && cancelled && !left, "anulowane otwarcie nie zostawia pustego folderu (był: \(existed), anulowano: \(cancelled), został: \(left))")
        }
        state.prefs.speedLimit = 0; pick(state.left, "nowy.txt"); state.openSelection()
        check(await until(6) { state.openedRemoteFiles.count == 1 }, "plik z serwera otwarty"); await state.openedFilesSave?.value
        check(RemoteOpenedFileStore.default.load().count == 1, "otwarta kopia zapisana na następne uruchomienie")
        state.openedRemoteFiles = []; await state.openedFilesSave?.value

        state.prefs.exclusionsEnabled = false; state.prefs.exclusionsText = Preferences.suggestedExclusions; state.prefs.backups = []
        await show(state.left, work); await state.connections.disconnect(saved.id); await state.connections.remove(saved.id, deleteSecrets: true)
    }
}
#endif
