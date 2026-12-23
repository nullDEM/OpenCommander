import SwiftUI
import OpenCommanderCore

/// Komunikat nad pustą tabelą (pusty folder, brak wyników filtra, brak widocznych elementów).
struct PanelEmptyOverlay: View {
    let panel: PanelState

    var body: some View {
        if panel.visibleEntries.isEmpty && !panel.isLoading && !panel.isSearching && panel.loadError == nil {
            VStack(spacing: 6) {
                Image(systemName: panel.isNarrowed ? "magnifyingglass" : "tray")
                    .font(.largeTitle).foregroundStyle(.tertiary)
                Text(message).foregroundStyle(.secondary)
            }
            .allowsHitTesting(false)
        }
    }

    private var message: String {
        if panel.isFiltering && panel.contentSearch && panel.isSearching { tr("Szukam w Spotlight…") }
        else if panel.isFiltering && panel.contentSearch { tr("Spotlight nie znalazł „\(panel.filterText)” (folder może nie być zindeksowany)") }
        else if panel.isFiltering { tr("Brak wyników dla „\(panel.filterText)”") }
        else if panel.criteria.isActive { tr("Brak elementów pasujących do filtrów") }
        else if panel.showHidden { tr("Folder jest pusty") }
        else { tr("Brak widocznych elementów") }
    }
}
