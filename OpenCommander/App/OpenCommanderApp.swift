import SwiftUI

@main
struct OpenCommanderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var state = AppState()

    var body: some Scene {
        Window("OpenCommander", id: "main") {
            RootView(state: state)
                .frame(minWidth: 900, minHeight: 460) // pasek boczny 150 + 2 panele po 250 + panel informacji 220 = 870
                .onAppear { delegate.attach(state) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    state.persist()
                }
        }
        .defaultSize(width: 1200, height: 720)
        .commands { AppCommands(state: state, prefs: state.prefs) }

        Window("Skróty klawiszowe", id: "shortcuts") {
            ShortcutsView()
                .environment(\.theme, state.theme)
                .environment(\.glass, state.glassOn)
                .tint(state.theme.tint)
        }
        .windowStyle(.hiddenTitleBar) // tytuł jest w nagłówku okna
        .defaultSize(width: 900, height: 780)
    }
}
