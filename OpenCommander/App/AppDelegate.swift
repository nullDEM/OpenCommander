import AppKit
import OpenCommanderCore

/// Pilnuje, żeby zamknięcie aplikacji nie przerwało po cichu trwającej operacji (np. wielogodzinnego pobierania).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) weak var state: AppState?
    /// Foldery przekazane przez system, zanim okno było gotowe.
    private var waiting: [URL] = []

    func applicationWillFinishLaunching(_ notification: Notification) { Notifier.shared.install() }

    func attach(_ state: AppState) {
        self.state = state
        NSApp.servicesProvider = self
        if !waiting.isEmpty { state.openExternally(waiting); waiting = [] }
    }

    /// „Otwórz za pomocą” w Finderze i upuszczenie folderu na ikonę w Docku.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let state { state.openExternally(urls) } else { waiting = urls }
    }

    /// Menu Usługi w Finderze: „Otwórz w OpenCommanderze” (nazwa metody jest w Info.plist, `NSServices`).
    @objc func openInOpenCommander(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { error.pointee = tr("Nie przekazano żadnego pliku ani folderu.") as NSString; return }
        if let state { state.openExternally(urls) } else { waiting = urls }
    }

    private var isWorking: Bool { state.map { $0.operations.hasActiveJobs || $0.archiveActivity != nil } ?? false }

    /// Zamknięcie okna w trakcie pracy zostawia aplikację w Docku; kliknięcie ikony przywraca okno.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !isWorking }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard isWorking else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr("Trwa operacja na plikach")
        alert.informativeText = tr("Zamknięcie programu ją przerwie. Oryginały zostaną na miejscu, ale niedokończona kopia lub pobieranie przepadnie i trzeba będzie zacząć od początku.")
        alert.addButton(withTitle: tr("Nie zamykaj"))
        alert.addButton(withTitle: tr("Zamknij mimo to")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
