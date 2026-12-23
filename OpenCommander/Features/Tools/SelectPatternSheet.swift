import SwiftUI
import OpenCommanderCore

/// Zaznaczanie według wzorca nazwy, np. „*.jpg”.
struct SelectPatternSheet: View {
    let panel: PanelState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("OpenCommander.selectPattern") private var text = "*.jpg"
    @FocusState private var focused: Bool

    private var patterns: NamePatterns { NamePatterns(text) }
    private var hits: Int { let p = patterns; return panel.visibleEntries.reduce(0) { $0 + (p.matches($1.name, isDirectory: $1.isNavigable) ? 1 : 0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zaznacz według wzorca").font(.headline)
            Text("Gwiazdka zastępuje dowolny tekst, znak zapytania jeden znak. Kilka wzorców oddziel przecinkiem: *.jpg, *.png. Ukośnik na końcu oznacza tylko foldery.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Wzorzec", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit { run(true) }
            Text("Pasuje: \(Polish.items(hits))").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Odznacz pasujące") { run(false) }.disabled(hits == 0)
                Spacer()
                Button("Anuluj", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zaznacz") { run(true) }.keyboardShortcut(.defaultAction).disabled(hits == 0)
            }
        }
        .padding(20).frame(width: 440)
        .onAppear { focused = true }
    }

    private func run(_ adding: Bool) { guard hits > 0 else { return }; panel.select(matching: patterns, adding: adding); dismiss() }
}
