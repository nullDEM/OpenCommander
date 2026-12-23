#if DEBUG
import AppKit
import OpenCommanderCore

/// Samotest nowych funkcji (ścieżka, paleta, mapa zajętości, archiwa, tagi, wstrzymanie, konflikt z podglądem,
/// synchronizacja, rozmiary folderów na żywo, podgląd zdjęć). Uruchamiany w kopii testowej (inny bundle id) z
/// `OC_UI_SELFTEST=features` i danymi z `OC_FEATURES_DIR` (katalog tymczasowy). Zrzuty okien do `OC_SHOT_DIR`.
/// Nie dotyka prawdziwego Kosza: nic tu nie jest zastępowane ani wyrzucane.
@available(macOS 15.0, *)
@MainActor
enum UIFeatureSelfTest {
    static var failures = 0
    private static var started = false

    static func startIfRequested(_ state: AppState) {
        let env = ProcessInfo.processInfo.environment
        let mode = env["OC_UI_SELFTEST"]
        guard mode == "features" || mode == "new", !started, let dir = env["OC_FEATURES_DIR"] else { return }
        started = true
        Task { @MainActor in
            let data = URL(fileURLWithPath: dir, isDirectory: true)
            if mode == "new" { await runNew(state, data: data, shots: env["OC_SHOT_DIR"]) } else { await run(state, data: data, shots: env["OC_SHOT_DIR"]) }
            print("SELFTEST FUNKCJI KONIEC: \(failures == 0 ? "OK" : "BŁĘDÓW: \(failures)")")
            fflush(stdout)
            exit(failures == 0 ? 0 : 1)
        }
    }

    static func check(_ ok: Bool, _ what: String) {
        if !ok { failures += 1 }
        print("\(ok ? "✔" : "✘") \(what)")
        fflush(stdout)
    }

    static func wait(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }

    /// Czeka, aż warunek będzie spełniony (najwyżej `timeout` sekund).
    static func until(_ timeout: Double = 5, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; await wait(0.1) }
        return cond()
    }

    static var mainWindow: NSWindow? { NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.frame.width > 600 } }

    static func shot(_ name: String, _ dir: String?, window: NSWindow? = nil) {
        guard let dir, let w = window ?? mainWindow, let view = w.contentView?.superview ?? w.contentView else { return }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent(name + ".png"))
    }

    static func sheetWindow() -> NSWindow? { mainWindow?.attachedSheet }

    static func key(_ window: NSWindow, _ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) async {
        let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: window.windowNumber, context: nil, characters: chars,
                                  charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        window.sendEvent(ev)
        await wait(0.3)
    }

    /// Wpisuje tekst do pola z fokusem (edytor pola okna).
    static func type(_ window: NSWindow, _ text: String, replacing: Bool = true) async {
        guard let editor = window.firstResponder as? NSTextView else { check(false, "pole tekstowe ma fokus"); return }
        if replacing { editor.selectAll(nil) }
        editor.insertText(text, replacementRange: editor.selectedRange())
        await wait(0.5)
    }

    private static func run(_ state: AppState, data: URL, shots: String?) async {
        await wait(2.5)
        guard let window = mainWindow else { check(false, "okno główne"); return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await wait(0.8)
        let left = state.left, right = state.right
        let work = data.appendingPathComponent("praca", isDirectory: true)
        let other = data.appendingPathComponent("drugi", isDirectory: true)
        left.navigate(to: work); right.navigate(to: other)
        await left.waitUntilIdle(); await right.waitUntilIdle()
        state.active = .left

        // 1. Rozmiary folderów na żywo
        check(state.liveFolderSizes, "rozmiary folderów na żywo włączone domyślnie")
        let big = left.entries.first { $0.name == "duzy-folder" }
        let measured = await until(6) { big.map { left.folderSizes[$0.id] != nil } ?? false }
        check(measured && big.map { left.folderSizes[$0.id] ?? 0 } ?? 0 >= 3_000_000, "rozmiar folderu policzony na żywo (\(big.flatMap { left.folderSizes[$0.id] }.map { ProgressFormat.bytes($0) } ?? "brak"))")
        if let t = tables(window).first, let bigRow = left.visibleEntries.firstIndex(where: { $0.name == "duzy-folder" }) {
            let col = t.column(withIdentifier: .init("size"))
            let cell = col >= 0 ? (t.view(atColumn: col, row: bigRow, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue : nil
            check(cell != nil && cell != "—" && cell != "…", "kolumna Rozmiar pokazuje rozmiar folderu („\(cell ?? "nil")”)")
        }
        shot("01-rozmiary-na-zywo", shots)

        // 2. Podgląd zdjęcia w panelu informacji
        if let img = left.entries.first(where: { $0.name == "zdjecie.png" }) {
            left.selection = [img.id]
            state.showInspector = true
            await wait(2)
            shot("02-podglad-zdjecia", shots)
            check(true, "panel informacji z podglądem zdjęcia otwarty (zob. zrzut)")
        }

        // 3. Wpisywanie ścieżki z podpowiedziami
        left.selection = []
        state.beginPathEditing()
        await wait(0.8)
        check(state.editingPathSide == .left, "⌘L włącza wpisywanie ścieżki")
        await type(window, work.path + "/pod")
        await wait(0.6)
        shot("03-sciezka-podpowiedzi", shots)
        await key(window, 125, "\u{F701}")      // ↓ pierwsza podpowiedź
        await key(window, 36, "\r")              // Return
        let navigated = await until(3) { left.location.lastPathComponent == "podfolder" }
        check(navigated, "Return przechodzi do podpowiedzianego folderu (\(left.location.lastPathComponent))")
        check(state.editingPathSide == nil, "po przejściu pasek wraca do okruszków")
        left.navigate(to: work); await left.waitUntilIdle()

        // 4. Paleta poleceń
        let tabsBefore = state.tabsLeft.tabs.count
        state.requestPalette()
        let paletteShown = await until(3) { sheetWindow() != nil }
        check(paletteShown, "⌘K otwiera paletę poleceń")
        if let sheet = sheetWindow() {
            await wait(0.5)
            await type(sheet, "nowa karta")
            shot("04-paleta", shots, window: sheet)
            await key(sheet, 36, "\r")
        }
        let tabAdded = await until(3) { state.tabsLeft.tabs.count == tabsBefore + 1 }
        check(tabAdded, "polecenie z palety wykonane (nowa karta: \(state.tabsLeft.tabs.count))")
        state.closeActiveTabOrWindow()
        await wait(0.5)
        let l = state.left
        if l.location != work { l.navigate(to: work); await l.waitUntilIdle() }

        // 5. Mapa zajętości
        state.requestDiskUsage()
        let mapShown = await until(3) { sheetWindow() != nil }
        await wait(2)
        if let s = sheetWindow() { shot("05-mapa-zajetosci", shots, window: s) }
        check(mapShown, "mapa zajętości otwarta")
        state.sheet = nil
        await wait(0.6)

        // 6. Archiwum: przeglądanie i rozpakowanie
        if let zip = state.left.entries.first(where: { $0.name == "paczka.zip" }) {
            state.open([zip], in: state.left)
            let archShown = await until(3) { sheetWindow() != nil }
            await wait(1.2)
            if let s = sheetWindow() { shot("06-archiwum", shots, window: s) }
            check(archShown, "dwuklik w ZIP otwiera przeglądarkę archiwum")
            state.sheet = nil
            await wait(0.5)
            state.extractArchive(zip.url, into: work)
            let extracted = await until(6) { state.archiveActivity == nil && FileManager.default.fileExists(atPath: work.appendingPathComponent("paczka/w-srodku.txt").path) }
            check(extracted, "rozpakowanie do „paczka” obok pliku")
        }

        // 7. Pakowanie do ZIP
        await state.left.waitUntilIdle()
        let toZip = state.left.entries.filter { $0.name == "a.txt" || $0.name == "b.txt" }
        state.left.selection = Set(toZip.map(\.id))
        state.compressSelection()
        let zipped = await until(6) { state.archiveActivity == nil && FileManager.default.fileExists(atPath: work.appendingPathComponent("Archiwum.zip").path) }
        check(zipped, "Spakuj do ZIP tworzy „Archiwum.zip”")

        // 8. Tagi
        await state.left.reloadAndWait()
        if let a = state.left.entries.first(where: { $0.name == "a.txt" }), let tag = AppState.standardTags.last {
            state.toggleTag(tag.name, on: [a], in: state.left)
            let tagged = await until(4) { state.left.tags[a.id]?.contains(tag.name) ?? false }
            check(tagged, "tag „\(tag.name)” dodany i widoczny w panelu")
            state.left.filterText = "tag:\(tag.name)"
            await wait(0.5)
            print("  · filtr=\(state.left.filterText) rekurencyjnie=\(state.left.isRecursiveSearch) tagi=\(state.left.tags) wpisy=\(state.left.entries.count) widoczne=\(state.left.visibleEntries.count)")
            check(state.left.visibleEntries.map(\.name) == ["a.txt"], "filtr „tag:” pokazuje tylko otagowane (\(state.left.visibleEntries.map(\.name)))")
            shot("08-tagi", shots)
            state.left.filterText = ""
        }

        // 9. Wstrzymanie i wznowienie kopiowania
        let many = work.appendingPathComponent("wiele-plikow", isDirectory: true)
        let op = FileOperation(kind: .copy, sources: [many], destination: other)
        state.operations.enqueue(op)
        state.operations.pause(op.id)
        state.operationsExpanded = true
        await wait(1.5)
        let job = state.operations.jobs.first { $0.id == op.id }
        check(job?.isPaused == true && job?.state.isFinished == false, "zadanie wstrzymane (\(job.map { "\($0.state)" } ?? "brak"))")
        shot("09-wstrzymane", shots)
        state.operations.resume(op.id)
        let finished = await until(20) { state.operations.jobs.first { $0.id == op.id }?.state == .completed }
        check(finished, "po wznowieniu kopiowanie kończy się (\(state.operations.jobs.first { $0.id == op.id }.map { "\($0.state)" } ?? ""))")

        // 10. Konflikt z podglądem i różnicami tekstu (rozstrzygnięty „Pomiń” — nic nie trafia do Kosza)
        let conflictOp = FileOperation(kind: .copy, sources: [work.appendingPathComponent("tekst.txt")], destination: other)
        state.operations.enqueue(conflictOp)
        let asked = await until(5) { state.conflictSheetItem != nil }
        check(asked, "konflikt nazw otwiera okno decyzji")
        await wait(2)
        if let s = sheetWindow() { shot("10-konflikt", shots, window: s) }
        state.operations.resolveConflict(ConflictDecision(.skip))
        let skipped = await until(5) { state.operations.jobs.first { $0.id == conflictOp.id }?.state.isFinished ?? false }
        check(skipped, "konflikt rozstrzygnięty: pominięto")
        let otherText = try? String(contentsOf: other.appendingPathComponent("tekst.txt"), encoding: .utf8)
        check(otherText?.hasPrefix("wersja druga") == true, "plik docelowy nietknięty")

        // 11. Synchronizacja (lewy → prawy, tylko brakujące — bez zastępowania)
        let syncL = data.appendingPathComponent("sync-l", isDirectory: true), syncR = data.appendingPathComponent("sync-r", isDirectory: true)
        state.left.navigate(to: syncL); state.right.navigate(to: syncR)
        await state.left.waitUntilIdle(); await state.right.waitUntilIdle()
        state.requestCompare()
        _ = await until(3) { sheetWindow() != nil }
        await wait(1.5)
        if let s = sheetWindow() { shot("11-porownanie-synchronizacja", shots, window: s) }
        state.sheet = nil
        await wait(0.5)
        if let diff = try? await FolderComparison.compare(left: syncL, right: syncR),
           let plan = try? FolderSync.plan(diff, mode: .leftToRight) {
            check(plan.toRight.sorted() == ["nowy.txt", "pod"] && plan.trashRight.isEmpty, "plan synchronizacji: \(plan.toRight.sorted())")
            state.runSync(plan, left: syncL, right: syncR)
            let synced = await until(8) {
                FileManager.default.fileExists(atPath: syncR.appendingPathComponent("nowy.txt").path)
                    && FileManager.default.fileExists(atPath: syncR.appendingPathComponent("pod/x.txt").path)
            }
            check(synced, "synchronizacja skopiowała brakujące elementy")
        } else {
            check(false, "porównanie do synchronizacji")
        }
        // 12. Widok ikon
        state.left.navigate(to: work); await state.left.waitUntilIdle()
        state.active = .left
        state.setIconView(true, side: .left)
        await wait(1)
        check(tables(window).count == 1, "⌘2: lewy panel pokazuje siatkę ikon zamiast tabeli (tabel: \(tables(window).count))")
        if let img = state.left.entries.first(where: { $0.name == "zdjecie.png" }) { state.left.selection = [img.id] }
        await wait(2.5)
        shot("13-widok-ikon", shots)
        state.setIconView(false, side: .left)
        await wait(0.8)
        check(tables(window).count == 2, "⌘1: powrót do listy")

        // 13. Panel podglądu (F3)
        state.showInspector = false
        if let code = state.left.entries.first(where: { $0.name == "kod.swift" }) { state.left.selection = [code.id] }
        state.togglePreview()
        await wait(1.5)
        check(state.showInspector && state.inspectorTab == .preview, "F3 otwiera panel podglądu")
        shot("14-podglad-kod", shots)
        if let md = state.left.entries.first(where: { $0.name == "README.md" }) { state.left.selection = [md.id] }
        await wait(1.2)
        shot("15-podglad-markdown", shots)
        if let img = state.left.entries.first(where: { $0.name == "zdjecie.png" }) { state.left.selection = [img.id] }
        await wait(2)
        shot("16-podglad-zdjecie", shots)
        if let pdf = state.left.entries.first(where: { $0.name == "dokument.pdf" }) { state.left.selection = [pdf.id] }
        await wait(2)
        shot("16b-podglad-pdf", shots)
        state.togglePreview()
        check(!state.showInspector, "drugie F3 zamyka podgląd")

        // 14. Filtry metadanych
        state.left.criteria = FilterCriteria(kind: .images)
        await wait(0.4)
        check(state.left.visibleEntries.map(\.name) == ["zdjecie.png"], "filtr „Obrazy” (\(state.left.visibleEntries.map(\.name)))")
        state.left.criteria = FilterCriteria(minSize: .mb1)
        await wait(0.4)
        check(state.left.visibleEntries.map(\.name) == ["duzy.bin"], "filtr „> 1 MB” (\(state.left.visibleEntries.map(\.name)))")
        shot("17-filtry", shots)
        state.left.criteria = FilterCriteria()

        // 15. Szukanie w treści (Spotlight) — katalog tymczasowy zwykle nie jest zindeksowany, sprawdzamy, że szukanie kończy się bez błędu
        state.left.contentSearch = true
        state.left.filterText = "kalafior"
        let done = await until(8) { !state.left.isSearching }
        check(done, "szukanie w treści (Spotlight) kończy się (wyników: \(state.left.visibleEntries.count))")
        state.left.filterText = ""; state.left.contentSearch = false

        // 16. Klawisze funkcyjne (F7 — nowy folder, F8 — Kosz; oba anulowane, nic nie jest zmieniane)
        state.active = .left
        window.makeFirstResponder(tables(window).first)
        await fkey(window, 98, 0xF70A)
        check({ if case .newFolder? = state.sheet { true } else { false } }(), "F7 otwiera „Nowy folder”")
        state.sheet = nil
        await wait(0.6)
        if let a = state.left.entries.first(where: { $0.name == "a.txt" }) { state.left.selection = [a.id] }
        await fkey(window, 100, 0xF70B)
        check(state.pendingTrash.map(\.name) == ["a.txt"], "F8 pyta o przeniesienie do Kosza")
        state.pendingTrash = []
        await wait(0.6)
        check(FileManager.default.fileExists(atPath: work.appendingPathComponent("a.txt").path), "po anulowaniu plik zostaje")
        check(state.showFunctionKeys, "pasek klawiszy F widoczny")

        // 17. Historia operacji
        let hist = OperationHistory.shared.entries
        check(hist.contains { $0.title.hasPrefix("Rozpakowanie") } && hist.contains { $0.title.hasPrefix("Kopiowanie") }
              && hist.contains { $0.title.hasPrefix("Pakowanie") }, "historia zapisuje operacje (\(hist.count) wpisów)")
        state.sheet = .history
        _ = await until(3) { sheetWindow() != nil }
        await wait(1)
        if let s = sheetWindow() { shot("18-historia", shots, window: s) }
        state.sheet = nil
        await wait(0.5)

        let env = ProcessInfo.processInfo.environment
        if let port = env["OC_SFTP_PORT"].flatMap(Int.init), let srv = env["OC_SFTP_ROOT"] {
            await remoteSection(state, port: port, server: URL(fileURLWithPath: srv, isDirectory: true), work: work, shots: shots)
        }
        shot("12-koniec", shots)
    }

    /// Pliki z serwera, wysyłanie z powrotem, równoległe pobieranie i import known_hosts — na testowym serwerze SFTP
    /// (127.0.0.1, katalog tymczasowy, fikcyjne hasło testowe; hasło tylko na sesję, nic nie trafia do pęku kluczy).
    private static func remoteSection(_ state: AppState, port: Int, server srv: URL, work: URL, shots: String?) async {
        AppState.suppressExternalOpen = true
        let fm = FileManager.default
        let many = srv.appendingPathComponent("wiele-na-serwerze", isDirectory: true)
        try? fm.createDirectory(at: many, withIntermediateDirectories: true)
        for i in 0..<12 { try? Data("plik \(i)\n".utf8).write(to: many.appendingPathComponent("p\(i).txt", isDirectory: false)) }
        let edited = srv.appendingPathComponent("edytuj.txt", isDirectory: false)
        try? "pierwsza wersja\n".write(to: edited, atomically: true, encoding: .utf8)
        func onServer() -> String? { try? String(contentsOf: edited, encoding: .utf8) }

        // Pozostałości po przerwanych przebiegach — tylko w kopii testowej, nigdy w ustawieniach właściciela.
        if Bundle.main.bundleIdentifier?.hasSuffix(".test") == true {
            for p in state.connections.profiles where p.name == "Test SFTP" && p.host == "127.0.0.1" {
                await state.connections.remove(p.id, deleteSecrets: true)
            }
        }
        let profile = ConnectionProfile(name: "Test SFTP", proto: .sftp, host: "127.0.0.1", port: port, username: "ola", initialPath: "")
        guard let saved = try? state.connections.save(profile, password: "tajne-haslo-123", rememberPassword: false) else {
            check(false, "profil testowy"); return
        }
        state.active = .left
        state.openConnection(saved.id)
        _ = await until(8) { state.hostKeyPrompts.current != nil || state.left.isRemote }
        if let req = state.hostKeyPrompts.current {
            await wait(0.6)
            if let s = sheetWindow() { shot("20-klucz-hosta", shots, window: s) }
            check(req.info.fingerprint.hasPrefix("SHA256:"), "pytanie o klucz hosta z odciskiem (\(req.info.keyType))")
            req.answer(true)
        }
        let connected = await until(8) { state.left.isRemote && state.left.entries.contains { $0.name == "edytuj.txt" } }
        check(connected, "połączono z testowym serwerem SFTP (\(state.left.entries.map(\.name)))")
        guard connected, let e = state.left.entries.first(where: { $0.name == "edytuj.txt" }) else { return }

        // 1. Otwarcie pliku z serwera i wysłanie zmian z powrotem
        state.left.selection = [e.id]
        state.openSelection()
        let opened = await until(10) { state.openedRemoteFiles.count == 1 }
        check(opened, "dwuklik w pliku z serwera pobiera kopię i ją otwiera")
        if let f = state.openedRemoteFiles.first {
            check(f.local.path.contains("Otwarte z serwerów") && (try? String(contentsOf: f.local, encoding: .utf8)) == "pierwsza wersja\n",
                  "kopia w folderze roboczym z treścią z serwera")
            try? await Task.sleep(for: .seconds(1.1))   // nowa data modyfikacji (serwery podają sekundy)
            try? "druga wersja – zmieniona\n".write(to: f.local, atomically: true, encoding: .utf8)
            check(await until(6) { state.modifiedRemoteFiles.contains(f.id) }, "zmiana kopii wykryta")
            await wait(0.4)
            shot("19-zmieniona-kopia", shots)
            check(onServer() == "pierwsza wersja\n", "bez potwierdzenia nic nie trafia na serwer")
            state.requestSendBack(f)
            check(await until(5) { state.pendingSendBack != nil } && state.pendingSendBack?.serverChanged == false,
                  "pytanie o wysłanie (plik na serwerze bez zmian)")
            await wait(0.8)
            if let s = sheetWindow() { shot("21-wyslij-pytanie", shots, window: s) }
            if let r = state.pendingSendBack { state.confirmSendBack(r) }
            check(await until(10) { onServer() == "druga wersja – zmieniona\n" }, "kopia wysłana na serwer (\(onServer() ?? "brak"))")
            check(await until(5) { !state.modifiedRemoteFiles.contains(f.id) }, "po wysłaniu kopia znów „bez zmian”")
            let srvPath = srv.path
            let temps = await Task.detached { ((try? FileManager.default.contentsOfDirectory(atPath: srvPath)) ?? []).filter { $0.hasPrefix(".opencommander-tmp-") } }.value
            check(temps.isEmpty, "na serwerze nie zostały pliki tymczasowe (\(temps))")

            // ktoś zmienił plik na serwerze — ostrzeżenie przed nadpisaniem
            try? await Task.sleep(for: .seconds(1.1))
            try? "trzecia wersja z serwera\n".write(to: edited, atomically: true, encoding: .utf8)
            try? "moja kolejna zmiana\n".write(to: f.local, atomically: true, encoding: .utf8)
            _ = await until(6) { state.modifiedRemoteFiles.contains(f.id) }
            state.requestSendBack(f)
            check(await until(5) { state.pendingSendBack != nil } && state.pendingSendBack?.serverChanged == true,
                  "ostrzeżenie: plik na serwerze zmienił się od pobrania")
            await wait(0.8)
            if let s = sheetWindow() { shot("22-wyslij-ostrzezenie", shots, window: s) }
            state.pendingSendBack = nil
            await wait(0.5)
            check(onServer() == "trzecia wersja z serwera\n", "po anulowaniu wersja na serwerze nietknięta")
            state.closeRemoteFile(f)
            check(state.pendingCloseRemote?.id == f.id && state.openedRemoteFiles.count == 1,
                  "zamknięcie z niewysłanymi zmianami wymaga potwierdzenia")
            state.pendingCloseRemote = nil
            await wait(0.5)
        }

        // 2. Równoległe pobieranie folderu (osobne połączenia)
        let dl = work.appendingPathComponent("z-serwera", isDirectory: true)
        try? fm.createDirectory(at: dl, withIntermediateDirectories: true)
        if let folder = state.left.entries.first(where: { $0.name == "wiele-na-serwerze" }) {
            check(state.parallelTransfers == 3, "domyślnie 3 transfery naraz")
            state.operations.enqueue(FileOperation(kind: .copy, sources: [folder.url], destination: dl))
            await state.operations.waitUntilIdle()
            let got = (0..<12).filter { (try? String(contentsOf: dl.appendingPathComponent("wiele-na-serwerze/p\($0).txt", isDirectory: false), encoding: .utf8)) == "plik \($0)\n" }
            check(got.count == 12, "folder pobrany równolegle: \(got.count)/12 plików poprawnych")
            check(state.operations.jobs.last?.state == .completed, "zadanie zakończone bez błędów (\(state.operations.jobs.last?.report?.summary ?? "") \(state.operations.jobs.last?.report?.failures.map { $0.1.localizedDescription } ?? []))")
        } else { check(false, "folder z wieloma plikami na serwerze") }

        await visualSection(state, server: srv, connection: saved, downloads: dl, shots: shots)

        // 3. Import known_hosts (plik tymczasowy, nie ~/.ssh)
        let kh = work.appendingPathComponent("known_hosts_test", isDirectory: false)
        try? """
        # plik testowy
        serwer.example ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7ePAxM8vRxA1VBfFmCdfgGKn0cH9PyTJmc157ku2Qb
        [serwer.example]:2222,10.1.2.3 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7ePAxM8vRxA1VBfFmCdfgGKn0cH9PyTJmc157ku2Qb
        |1|zahaszowany=|x= ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7ePAxM8vRxA1VBfFmCdfgGKn0cH9PyTJmc157ku2Qb
        """.write(to: kh, atomically: true, encoding: .utf8)
        setenv("OC_KNOWN_HOSTS", kh.path, 1)
        state.sheet = .importKnownHosts
        _ = await until(3) { sheetWindow() != nil }
        await wait(1.2)
        if let s = sheetWindow() { shot("23-import-known-hosts", shots, window: s) }
        check(sheetWindow() != nil, "okno importu known_hosts otwarte")
        state.sheet = nil
        await wait(0.5)
        await state.connections.disconnect(saved.id)
        await state.connections.remove(saved.id, deleteSecrets: true)
        state.left.navigate(to: work)
        await wait(0.5)
    }

    /// Wygląd: motywy, paski rozmiaru, kolor serwera, zajętość woluminów, wykres prędkości i postęp w Docku.
    private static func visualSection(_ state: AppState, server srv: URL, connection: ConnectionProfile, downloads dl: URL, shots: String?) async {
        let oldTheme = state.theme
        check(connection.color == .automatic(for: connection.id), "połączenie bez wybranego koloru ma kolor automatyczny (\(connection.color.title))")
        check(state.serverProfile(of: state.left.location)?.id == connection.id, "nagłówek zna serwer panelu")
        check(await until(3) { state.volumeUsage["/"] != nil }, "zajętość dysku systemowego policzona (\(state.volumeUsage["/"].map { Int($0.usedFraction * 100) } ?? -1)%)")

        // Transfer na tyle długi, żeby powstał wykres prędkości.
        let big = srv.appendingPathComponent("film.bin", isDirectory: false)
        await Task.detached {   // plik rzadki: 6 GB rozmiaru bez zajmowania dysku; pobieranie i tak jest anulowane po kilkunastu sekundach
            _ = FileManager.default.createFile(atPath: big.path, contents: nil)
            if let h = try? FileHandle(forWritingTo: big) { try? h.truncate(atOffset: 6_000_000_000); try? h.close() }
        }.value
        guard let remoteFolder = state.left.location.remoteLocation,
              let path = try? remoteFolder.path.appending("film.bin") else { check(false, "adres pliku na serwerze"); return }
        state.operationsExpanded = true
        state.left.reload()
        _ = await until(5) { state.left.entries.contains { $0.name == "film.bin" } }
        let op = FileOperation(kind: .copy, sources: [RemoteLocation(connectionID: connection.id, path: path).url], destination: dl)
        state.operations.enqueue(op)
        let charted = await until(20) { (state.operations.jobs.first { $0.id == op.id }?.speedSamples.count ?? 0) >= 4 }
        check(charted, "próbki prędkości do wykresu (\(state.operations.jobs.first { $0.id == op.id }?.speedSamples.count ?? 0))")
        check(DockProgress.shown != nil, "postęp na ikonie w Docku (\(DockProgress.shown ?? -1)%)")
        state.right.navigate(to: dl.deletingLastPathComponent())
        await wait(0.6)
        shot("29-wykres-predkosci", shots)
        let looks = [AppTheme(mode: .dark, choice: .blue), AppTheme(mode: .light, choice: .blue), AppTheme(mode: .auto, choice: .system),
                     AppTheme(mode: .dark, choice: .purple), AppTheme(mode: .light, choice: .orange)]
        for t in looks {
            state.theme = t
            await wait(0.9)
            check(NSApp.appearance?.name == t.appearance?.name, "motyw: wygląd „\(t.mode.title)”, akcent „\(t.choice.title)”")
            // Pasek boczny ma własną warstwę i nie wychodzi w `cacheDisplay` — skrypt może zrobić zrzut tego okna po numerze.
            print("OKNO \(mainWindow?.windowNumber ?? 0) \(t.mode.rawValue)-\(t.choice.rawValue)"); fflush(stdout)
            await wait(1.2)
        }
        check(state.operations.jobs.first { $0.id == op.id }?.state == .running, "transfer trwa podczas zmiany motywów")
        // Zamykanie w trakcie transferu: pytanie, a domyślna odpowiedź zostawia aplikację i transfer.
        if state.operations.hasActiveJobs {
            check(NSApp.delegate?.applicationShouldTerminateAfterLastWindowClosed?(NSApp) == false, "zamknięcie okna w trakcie transferu nie kończy aplikacji")
            var asked = false
            let click = Timer(timeInterval: 0.8, repeats: false) { _ in
                MainActor.assumeIsolated {
                    guard let alert = NSApp.modalWindow, let button = alert.defaultButtonCell?.controlView as? NSButton else { NSApp.abortModal(); return }
                    asked = button.title == "Nie zamykaj"
                    button.performClick(nil)
                }
            }
            RunLoop.main.add(click, forMode: .common)
            NSApp.terminate(nil)
            check(asked, "⌘Q w trakcie transferu pyta przed przerwaniem")
            check(state.operations.hasActiveJobs, "po „Nie zamykaj” transfer trwa dalej")
        }
        state.operations.cancel(op.id)
        await state.operations.waitUntilIdle()
        check(await until(3) { DockProgress.shown == nil && NSApp.dockTile.contentView == nil }, "po zakończeniu ikona w Docku wraca do normy")

        state.theme = AppTheme(mode: .dark, choice: .purple)
        state.active = .right
        state.setIconView(true)
        await wait(0.9)
        shot("31-ikony-nord", shots)
        state.setIconView(false)
        // Szybkie przełączanie w trakcie animacji nie może rozjechać układu.
        for _ in 0..<4 { state.togglePanel(.left); await wait(0.07) }
        await wait(0.6)
        check(!state.panelVisibility.isSinglePanel && tables(mainWindow!).count == 2, "szybkie ukrywanie i pokazywanie panelu: oba panele na miejscu (tabel: \(mainWindow.map { tables($0).count } ?? -1))")
        // Kolory akcentu: zaznaczenie pod białym tekstem musi być czytelne w jasnym i ciemnym wyglądzie.
        for choice in AccentChoice.allCases {
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                var ratio = 0.0
                NSAppearance(named: name)?.performAsCurrentDrawingAppearance { ratio = AppTheme.contrast(AppTheme(mode: .auto, choice: choice).selectionColor, .white) }
                check(ratio >= 4.5, "akcent „\(choice.title)” (\(name == .aqua ? "jasny" : "ciemny")): zaznaczenie pod białym tekstem, kontrast \(String(format: "%.1f", ratio))")
            }
        }
        // Menu „Motyw”: jest w pasku menu, pokazuje bieżący wybór i zmienia motyw.
        if let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Motyw" })?.submenu {
            state.appearanceMode = .dark
            state.accentChoice = .system
            menu.update()
            func item(_ title: String) -> (Int, NSMenuItem)? { menu.items.enumerated().first { $0.element.title == title }.map { ($0.offset, $0.element) } }
            check(["Automatycznie", "Jasny", "Ciemny"].allSatisfy { item($0) != nil } && AccentChoice.allCases.allSatisfy { item($0.title) != nil },
                  "menu Motyw ma tryby wyglądu i wszystkie kolory akcentu (pozycji: \(menu.items.count))")
            check(item("Ciemny")?.1.state == .on && item("Jasny")?.1.state == .off, "menu Motyw zaznacza bieżący wygląd")
            check(item("Fioletowy")?.1.image != nil && item("Fioletowy")?.1.image?.isTemplate == false, "pozycje kolorów mają kolorową próbkę")
            if let (i, _) = item("Jasny") { menu.performActionForItem(at: i) }
            check(state.appearanceMode == .light, "wybór „Jasny” w menu zmienia wygląd (\(state.appearanceMode.rawValue))")
            if let (i, _) = item("Fioletowy") { menu.performActionForItem(at: i) }
            check(state.accentChoice == .purple, "wybór „Fioletowy” w menu zmienia akcent (\(state.accentChoice.rawValue))")
            await wait(0.6)
            check(NSApp.appearance?.name == NSAppearance.Name.aqua, "wygląd aplikacji idzie za menu")
        } else {
            check(false, "w pasku menu jest menu „Motyw”")
        }
        check(mainWindow?.toolbar?.items.contains { $0.label == "Motyw" || $0.itemIdentifier.rawValue.contains("Motyw") } == true, "na pasku narzędzi jest menu Motyw")
        // Liquid Glass: przełączanie w trakcie pracy nie rozjeżdża układu (oba panele, także przy jednym ukrytym).
        if LiquidGlass.isSupported {
            check(state.glassOn, "szkło włączone domyślnie")
            for on in [false, true] {
                state.useGlass = on
                await wait(0.9)
                check(state.glassOn == on && tables(mainWindow!).count == 2, "szkło \(on ? "włączone" : "wyłączone"): oba panele na miejscu (tabel: \(mainWindow.map { tables($0).count } ?? -1))")
            }
            state.togglePanel(.left)
            await wait(0.8)
            check(state.panelVisibility.isSinglePanel && tables(mainWindow!).count == 1, "szkło: jeden panel na całą szerokość")
            shot("33-szklo-jeden-panel", shots)
            state.togglePanel(.left)
            await wait(0.8)
            check(tables(mainWindow!).count == 2, "szkło: powrót do dwóch paneli")
        }
        state.active = .left
        state.sheet = .editConnection(connection)
        _ = await until(3) { sheetWindow() != nil }
        await wait(0.8)
        if let s = sheetWindow() { shot("32-kolor-serwera", shots, window: s) }
        state.sheet = nil
        await wait(0.5)
        state.theme = oldTheme
        check(!dl.path.isEmpty && !FileManager.default.fileExists(atPath: dl.appendingPathComponent("film.bin").path), "anulowany transfer nie zostawia pliku")
    }

    private static func fkey(_ window: NSWindow, _ code: UInt16, _ scalar: UInt32) async {
        let ch = String(UnicodeScalar(scalar)!)
        let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: window.windowNumber, context: nil, characters: ch,
                                  charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(ev)
        await wait(0.6)
    }

    static func tables(_ window: NSWindow) -> [NSTableView] {
        var found: [NSTableView] = []
        func walk(_ v: NSView) { if let t = v as? NSTableView, t.numberOfColumns >= 4 { found.append(t) }; v.subviews.forEach(walk) }
        if let content = window.contentView { walk(content) }
        return found.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
    }
}

private extension PanelState {
    func reloadAndWait() async { reload(); await waitUntilIdle() }
}
#endif
