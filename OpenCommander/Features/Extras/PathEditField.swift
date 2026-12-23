import SwiftUI
import OpenCommanderCore

/// Pasek ścieżki w trybie wpisywania: pełna ścieżka, `~/…`, ścieżka względna albo „nazwa-ulubionego/…”.
/// Podpowiedzi folderów liczone w tle; ↑/↓ wybór, Tab uzupełnia, Return przechodzi, Esc anuluje.
struct PathEditField: View {
    let panel: PanelState
    let state: AppState
    @Environment(\.theme) private var theme
    @Environment(\.glass) private var glass
    @State private var text = ""
    @State private var suggestions = SuggestionList()
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Ścieżka", text: $text)
            .textFieldStyle(.plain)
            .font(.callout.monospaced())
            .focused($focused)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(invalid ? Color.red : theme.accent, lineWidth: 1.5))
            .overlay(alignment: .topLeading) { suggestionList.offset(y: 26) }
            .onAppear {
                text = Self.display(panel.location)
                DispatchQueue.main.async { focused = true }
            }
            .onChange(of: focused) { _, now in if !now { finish() } }
            .onChange(of: text) { _, _ in invalid = false; suggestions.clearHighlight() }
            .task(id: text) { await loadSuggestions() }
            .onSubmit(go)
            .onKeyPress(.downArrow) { suggestions.move(1); return .handled }
            .onKeyPress(.upArrow) { suggestions.move(-1); return .handled }
            .onKeyPress(.tab) { complete(); return .handled }
            .onKeyPress(.escape) { finish(); return .handled }
            .accessibilityLabel("Wpisz ścieżkę folderu")
            .accessibilityHint("Strzałki wybierają podpowiedź, Tab uzupełnia, Return przechodzi, Escape anuluje")
    }

    @ViewBuilder private var suggestionList: some View {
        if focused && !suggestions.items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(suggestions.items.enumerated()), id: \.element.path) { i, url in
                    Button { navigate(url) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            Text(url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(Self.display(url.deletingLastPathComponent())).font(.caption).foregroundStyle(.tertiary)
                                .lineLimit(1).truncationMode(.head)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(i == suggestions.highlighted ? theme.accent.opacity(0.25) : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 520)
            .background { if !glass { RoundedRectangle(cornerRadius: 8).fill(.regularMaterial).shadow(radius: 6, y: 2) } }
            .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .font(.callout)
        }
    }

    static func display(_ url: URL) -> String {
        let home = Locations.home.path
        let p = url.path
        if p == home { return "~/" }
        return p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) + "/" : (p == "/" ? "/" : p + "/")
    }

    private func loadSuggestions() async {
        try? await Task.sleep(for: .milliseconds(90))
        guard !Task.isCancelled else { return }
        let t = text, base = panel.location, places = state.knownPlaces
        let found = await Task.detached(priority: .userInitiated) {
            PathCompletion.suggestions(for: t, relativeTo: base, places: places)
        }.value
        if !Task.isCancelled { suggestions.replace(with: found) }
    }

    private func complete() {
        if let pick = suggestions.completion { text = Self.display(pick) }
    }

    private func go() {
        if let chosen = suggestions.chosen { navigate(chosen); return }
        let t = text, base = panel.location, places = state.knownPlaces
        Task {
            let target = await Task.detached(priority: .userInitiated) {
                PathCompletion.resolve(t, relativeTo: base, places: places)
            }.value
            if let target { navigate(target) } else { invalid = true; NSSound.beep() }
        }
    }

    private func navigate(_ url: URL) {
        panel.navigate(to: url)
        finish()
    }

    private func finish() {
        if state.editingPathSide == panel.side { state.editingPathSide = nil }
    }
}
