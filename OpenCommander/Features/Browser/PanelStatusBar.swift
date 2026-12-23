import SwiftUI
import OpenCommanderCore

/// Pasek stanu panelu: liczba elementów, podsumowanie zaznaczenia i wolne miejsce na woluminie.
/// Osobny widok, więc zmiana zaznaczenia przelicza tylko ten pasek (i tabelę), a nie cały panel.
struct PanelStatusBar: View {
    let panel: PanelState
    @Environment(\.glass) private var glass

    var body: some View {
        VStack(spacing: 0) {
            if !glass { Divider() }
            HStack(spacing: 8) {
                Text(statusText).lineLimit(1)
                Spacer(minLength: 8)
                if let free = panel.freeSpace {
                    Label("\(ProgressFormat.bytes(free)) wolne", systemImage: "internaldrive")
                        .labelStyle(.titleAndIcon).lineLimit(1)
                        .help("Wolne miejsce na woluminie tego folderu")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, glass ? 14 : 10).padding(.vertical, glass ? 6 : 5)
            .barBackground()
            .glassBackground(in: Capsule())
        }
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        let total = panel.isNarrowed
            ? tr("\(Polish.items(panel.visibleEntries.count)) z \(panel.entries.count) (filtr)")
            : Polish.items(panel.entries.count)
        guard !panel.selection.isEmpty else { return total }
        let sel = panel.selectionSummary   // jedno przejście po liście zamiast kilku
        var s = tr("Zaznaczono \(sel.count) z \(total)")
        if sel.knownSize > 0 || sel.withUnknownSize == 0 {
            s += " · \(ProgressFormat.bytes(sel.knownSize))"
        }
        if sel.withUnknownSize > 0 { s += panel.isMeasuringFolders ? tr(" (liczę rozmiary folderów…)") : tr(" (rozmiary folderów nie są liczone)") }
        return s
    }
}
