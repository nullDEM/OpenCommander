import AppKit
import UniformTypeIdentifiers
import OpenCommanderCore

enum InspectorTab: String, CaseIterable, Identifiable {
    case info, preview
    var id: String { rawValue }
    var title: String { self == .info ? tr("Informacje") : tr("Podgląd") }
}

/// Widok ikon, panel podglądu, historia operacji, Terminal, formaty ścieżek i klawisze funkcyjne.
extension AppState {
    // MARK: - Widok ikon

    func isIconView(_ side: PanelSide) -> Bool { iconViewSides.contains(side) }

    func setIconView(_ on: Bool, side: PanelSide? = nil) {
        let s = side ?? active
        if on { iconViewSides.insert(s) } else { iconViewSides.remove(s) }
    }

    // MARK: - Panel podglądu (F3)

    func togglePreview() {
        if showInspector && inspectorTab == .preview { showInspector = false; return }
        inspectorTab = .preview
        showInspector = true
    }

    // MARK: - Edycja (F4)

    /// Otwiera zaznaczone pliki w domyślnym edytorze tekstu (pliki nietekstowe — w ich domyślnej aplikacji).
    func editSelection() {
        let p = activePanel
        guard !p.isRemote else { openRemote(p.selectedEntries.filter { !$0.isDirectory }, editor: true); return }
        let files = p.selectedEntries.filter { !$0.isDirectory }
        guard !files.isEmpty else { NSSound.beep(); return }
        let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
        for f in files {
            let isText = f.contentType.map { $0.conforms(to: .text) || $0.conforms(to: .sourceCode) } ?? false
            if isText, let editor {
                NSWorkspace.shared.open([f.url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(f.url)
            }
        }
    }

    // MARK: - Terminal

    static let terminalCandidates: [(id: String, name: String)] = [
        ("com.apple.Terminal", "Terminal"), ("com.googlecode.iterm2", "iTerm"), ("com.mitchellh.ghostty", "Ghostty"),
        ("dev.warp.Warp-Stable", "Warp"), ("net.kovidgoyal.kitty", "kitty"), ("io.alacritty", "Alacritty"),
    ]

    /// Zainstalowane terminale (pytanie Launch Services — bez czytania dysku przez aplikację).
    var installedTerminals: [(id: String, name: String)] {
        Self.terminalCandidates.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil }
    }

    /// Terminal w folderze aktywnego panelu (albo w zaznaczonym folderze).
    func openTerminal() {
        let p = activePanel
        guard !p.isRemote else { alertMessage = tr("Terminal można otworzyć tylko w folderze na tym Macu."); return }
        let sel = p.selectedEntries
        let folder = sel.count == 1 && sel[0].isNavigable ? sel[0].url : p.location
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminalApp)
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor in self?.alertMessage = tr("Nie udało się otworzyć terminala: \(error.localizedDescription)") }
        }
    }

    // MARK: - Ścieżki

    func copyPaths(_ format: PathFormat) {
        let p = activePanel
        let urls = p.selectedEntries.isEmpty ? [p.location] : p.selectedEntries.map(\.url)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(format.format(urls), forType: .string)
    }

    // MARK: - Klawisze funkcyjne

    /// F7 (nowy folder) i F8 (do Kosza) obsługiwane lokalnie; F2–F6 są w menu. Nie działa, gdy pisze się w polu tekstowym
    /// albo otwarte jest okno arkusza.
    func installFunctionKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty, !self.textFieldHasFocus, !self.isBusyWithDialog,
                  event.window?.sheetParent == nil, event.window?.attachedSheet == nil else { return event }
            switch event.keyCode {
            case 98: self.requestNewFolder(); return nil                  // F7
            case 100:                                                       // F8
                if self.activePanel.selection.isEmpty { NSSound.beep() } else { self.requestTrash() }
                return nil
            default: return event
            }
        }
    }

    // MARK: - Historia

    func recordHistory(_ title: String, names: [String], source: URL?, destination: URL?, result: String, ok: Bool) {
        OperationHistory.shared.record(.init(title: title, names: Array(names.prefix(5)), itemCount: names.count,
                                             sourceFolder: source?.path, destination: destination?.path, result: result, succeeded: ok))
    }

    func showInPanel(path: String) {
        activePanel.navigate(to: URL(fileURLWithPath: path, isDirectory: true))
    }
}
