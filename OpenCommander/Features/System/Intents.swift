import AppIntents
import AppKit
import OpenCommanderCore

/// Most między Skrótami a stanem aplikacji (intencje system tworzy sam, więc nie dostaną go w inicjalizatorze).
@MainActor enum AppBridge {
    static weak var state: AppState?
    static func ready() async throws -> AppState {
        for _ in 0..<100 { if let state { return state }; try await Task.sleep(for: .milliseconds(100)) }
        throw IntentFailure.notReady
    }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case notReady, noSuchBackup, noFolder, backupRunning, backupWithoutConnection
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: return "OpenCommander nie zdążył się uruchomić."
        case .noSuchBackup: return "Nie ma kopii serwera o takiej nazwie."
        case .backupRunning: return "Ta kopia już trwa."
        case .backupWithoutConnection: return "Połączenie tej kopii zostało usunięte."
        case .noFolder: return "Nie znaleziono tego folderu."
        }
    }
}

struct OpenFolderIntent: AppIntent {
    static let title: LocalizedStringResource = "Otwórz folder w OpenCommanderze"
    static let description = IntentDescription("Pokazuje wybrany folder w aktywnym panelu.")
    static let openAppWhenRun = true
    @Parameter(title: "Ścieżka folderu") var path: String

    @MainActor func perform() async throws -> some IntentResult {
        let full = (path as NSString).expandingTildeInPath
        let exists = await Task.detached { FileManager.default.fileExists(atPath: full) }.value
        guard exists else { throw IntentFailure.noFolder }
        try await AppBridge.ready().openExternally([URL(fileURLWithPath: full, isDirectory: true)])
        return .result()
    }
}

struct RunServerBackupIntent: AppIntent {
    static let title: LocalizedStringResource = "Wykonaj kopię serwera"
    static let description = IntentDescription("Uruchamia zapisaną kopię serwera o podanej nazwie. Nie czeka na jej koniec.")
    static let openAppWhenRun = true
    @Parameter(title: "Nazwa kopii") var name: String

    @MainActor func perform() async throws -> some IntentResult {
        let state = try await AppBridge.ready()
        guard let b = state.prefs.backups.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { throw IntentFailure.noSuchBackup }
        switch state.runBackup(b) {
        case .started: break
        case .alreadyRunning: throw IntentFailure.backupRunning
        case .noConnection: throw IntentFailure.backupWithoutConnection
        }
        return .result()
    }
}
