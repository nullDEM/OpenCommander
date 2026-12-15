#if DEBUG
import AppKit
import OpenCommanderCore

/// Zrzuty ekranu do README. Działa tylko w kopii testowej (identyfikator z końcówką `.test`) z `OC_UI_SELFTEST=screens`
/// i danymi z `Tools/screenshots/make-demo.py`. Sam nic nie zapisuje: wypisuje „OKNO <numer> <nazwa>”, a skrypt
/// `Tools/screenshots/run.sh` robi zrzut tego jednego okna.
@available(macOS 15.0, *)
@MainActor
enum UIScreenshots {
    private static var started = false
    private static var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.frame.width > 600 } }

    static func startIfRequested(_ state: AppState) {
        let env = ProcessInfo.processInfo.environment
        guard env["OC_UI_SELFTEST"] == "screens", !started, let dir = env["OC_DEMO_DIR"],
              Bundle.main.bundleIdentifier?.hasSuffix(".test") == true else { return }
        started = true
        AppState.suppressExternalOpen = true
        Task { @MainActor in
            let ok = await run(state, root: URL(fileURLWithPath: dir, isDirectory: true), port: env["OC_SFTP_PORT"].flatMap(Int.init) ?? 2222)
            print("ZRZUTY KONIEC: \(ok ? "OK" : "BŁĄD")"); fflush(stdout)
            exit(ok ? 0 : 1)
        }
    }

    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private static func until(_ timeout: Double, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; await wait(0.1) }
        return cond()
    }

    /// Zrzut robi skrypt; dajemy mu czas, zanim widok się zmieni.
    private static func shot(_ name: String, sheet: Bool = false) async {
        guard let w = window, !sheet || w.attachedSheet != nil else { print("BRAK OKNA \(name)"); return }
        // Arkusz wychodzi na zrzucie razem z oknem — podajemy jego prostokąt (punkty, od lewego górnego rogu) do wykadrowania.
        let f = w.frame, s = sheet ? w.attachedSheet!.frame : f
        print("OKNO \(w.windowNumber) \(name) \(Int(s.minX - f.minX)) \(Int(f.maxY - s.maxY)) \(Int(s.width)) \(Int(s.height))"); fflush(stdout)
        await wait(1.6)
    }

    private static func select(_ name: String, in panel: PanelState) {
        panel.selection = Set(panel.entries.filter { $0.name == name }.map(\.id))
    }

    private static func show(_ panel: PanelState, _ url: URL) async {
        panel.navigate(to: url)
        await panel.waitUntilIdle()
        await wait(1)
    }

    private static func sheet(_ state: AppState, _ name: String, _ s: ActiveSheet, after: Double = 2) async {
        state.sheet = s
        _ = await until(3) { window?.attachedSheet != nil }
        await wait(after)
        await shot(name, sheet: true)
        state.sheet = nil
        await wait(0.8)
    }

    private static func run(_ state: AppState, root: URL, port: Int) async -> Bool {
        await wait(2)
        guard let w = window, let screen = w.screen else { return false }
        NSApp.activate(ignoringOtherApps: true)
        w.setFrame(NSRect(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.maxY - 840, width: 1300, height: 820), display: true)
        w.makeKeyAndOrderFront(nil)
        func dir(_ p: String) -> URL { root.appendingPathComponent(p, isDirectory: true) }

        for p in ["Projekty", "Zdjęcia", "Filmy"] { state.addFavorite(dir(p)) }
        for p in state.connections.profiles { await state.connections.remove(p.id, deleteSecrets: true) }
        let home = ConnectionProfile(name: "Serwer domowy", proto: .sftp, host: "127.0.0.1", port: port, username: "ola", initialPath: "", colorName: "teal")
        guard let server = try? state.connections.save(home, password: "tajne-haslo-123", rememberPassword: false),
              (try? state.connections.save(ConnectionProfile(name: "Strona www", proto: .ftps, host: "ftp.example.com", username: "ola", colorName: "orange"))) != nil,
              (try? state.connections.save(ConnectionProfile(name: "Chmura firmowa", proto: .webdav, username: "ola", baseURL: "https://dav.example.com/pliki/", colorName: "purple"))) != nil
        else { return false }

        state.showInspector = false
        state.setIconView(false, side: .left); state.setIconView(false, side: .right)
        await show(state.left, dir("Projekty"))
        state.active = .left; state.newTab()
        await show(state.left, root)
        _ = await until(8) { !state.left.isMeasuringFolders && !state.left.folderSizes.isEmpty }

        // 1. Motyw jasny: dwa panele lokalne
        state.theme = .light
        await show(state.right, dir("Filmy"))
        select("Archiwum 2025.tar.gz", in: state.left)
        await wait(1.2)
        await shot("light")

        // 2. Miniatury i podgląd
        state.theme = .nord
        await show(state.left, dir("Zdjęcia"))
        state.setIconView(true, side: .left)
        state.setPanelVisible(.right, false)
        select("zachód nad morzem.jpg", in: state.left)
        state.togglePreview()
        await wait(4)
        await shot("icons-preview")
        state.setIconView(false, side: .left)

        // 3. Podgląd kodu
        state.theme = .graphite
        state.setPanelVisible(.right, true)
        await show(state.left, dir("Projekty/stacja-pogodowa"))
        state.setPanelVisible(.right, false)
        select("RollingAverage.swift", in: state.left)
        await wait(2)
        await shot("code-preview")
        state.togglePreview()
        state.setPanelVisible(.right, true)
        await wait(0.8)

        // 4. Okna narzędzi
        await show(state.left, root)
        state.theme = .graphite
        select("instalator.dmg", in: state.left)
        await wait(0.5)
        await sheet(state, "palette", .palette)
        await sheet(state, "disk-usage", .diskUsage(root), after: 3)
        await sheet(state, "archive", .archive(root.appendingPathComponent("szablony.zip", isDirectory: false)))
        await show(state.left, dir("Dokumenty"))
        await show(state.right, dir("Kopia zapasowa"))
        await sheet(state, "compare-sync", .compareFolders, after: 3)

        // 5. Konflikt z różnicami (rozstrzygnięty „Pomiń” — nic się nie zmienia)
        let op = FileOperation(kind: .copy, sources: [dir("Dokumenty").appendingPathComponent("Notatki ze spotkania.md", isDirectory: false)], destination: dir("Kopia zapasowa"))
        state.operations.enqueue(op)
        _ = await until(5) { window?.attachedSheet != nil }
        await wait(2)
        await shot("conflict", sheet: true)
        state.operations.resolveConflict(ConflictDecision(.skip))
        await state.operations.waitUntilIdle()
        state.operations.clearFinished()
        await wait(0.8)

        await show(state.left, root)

        // 6. Serwer w prawym panelu i trwające pobieranie
        state.active = .right
        state.openConnection(server.id)
        _ = await until(10) { state.hostKeyPrompts.current != nil || state.right.isRemote }
        state.hostKeyPrompts.current?.answer(true)
        guard await until(10, { state.right.isRemote && !state.right.entries.isEmpty }) else { return false }
        await sheet(state, "connection", .editConnection(server))
        state.operationsExpanded = true
        guard let film = state.right.entries.first(where: { $0.name == "nagranie z konferencji.mp4" }) else { return false }
        state.right.selection = [film.id]
        let download = FileOperation(kind: .copy, sources: [film.url], destination: dir("Filmy"))
        state.operations.enqueue(download)
        await wait(9)
        for (theme, name) in [(AppTheme.graphite, "dark"), (.classic, "theme-classic"), (.nord, "theme-nord")] {
            state.theme = theme
            await wait(1.5)
            await shot(name)
        }
        state.operations.cancel(download.id)
        await state.operations.waitUntilIdle()
        for p in state.connections.profiles { await state.connections.remove(p.id, deleteSecrets: true) }
        return true
    }
}
#endif
