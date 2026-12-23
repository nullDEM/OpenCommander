import AppKit
import OpenCommanderCore

/// Pilnuje, żeby zamknięcie aplikacji nie przerwało po cichu trwającej operacji (np. wielogodzinnego pobierania).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?

    private var isWorking: Bool { state.map { $0.operations.hasActiveJobs || $0.archiveActivity != nil } ?? false }

    /// Zamknięcie okna w trakcie pracy zostawia aplikację w Docku; kliknięcie ikony przywraca okno.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !isWorking }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard isWorking else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Trwa operacja na plikach"
        alert.informativeText = "Zamknięcie programu ją przerwie. Oryginały zostaną na miejscu, ale niedokończona kopia lub pobieranie przepadnie i trzeba będzie zacząć od początku."
        alert.addButton(withTitle: "Nie zamykaj")
        alert.addButton(withTitle: "Zamknij mimo to").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
