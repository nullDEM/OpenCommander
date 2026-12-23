import SwiftUI
import OpenCommanderCore

/// Pasek filtra bieżącego folderu (opcjonalnie z szukaniem w podfolderach).
struct PanelFilterBar: View {
    @Bindable var panel: PanelState
    @Environment(\.theme) private var theme
    @Binding var showFilter: Bool
    /// Fokus pola tekstowego filtra (należy do `PanelView`, bo ustawia go także skrót ⌘F).
    var isFieldFocused: FocusState<Bool>.Binding
    /// Fokus całego panelu — po zamknięciu filtra wraca na listę plików.
    var panelFocus: FocusState<PanelSide?>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle").foregroundStyle(.secondary)
            TextField(panel.contentSearch ? "Szukaj w treści plików (Spotlight)" : panel.searchSubfolders ? "Szukaj w tym folderze i podfolderach" : "Filtruj ten folder", text: $panel.filterText)
                .textFieldStyle(.plain)
                .focused(isFieldFocused)
                .onKeyPress(.escape) { closeFilter(); return .handled }
                .onSubmit { panelFocus.wrappedValue = panel.side }
                .accessibilityLabel("Wyszukiwanie nazw w bieżącym folderze")
            if panel.isSearching { ProgressView().controlSize(.small) }
            if panel.isNarrowed {
                Text(resultsText)
                    .font(.caption).foregroundStyle(.secondary)
                    .help(panel.searchTruncated ? "Pokazano pierwsze wyniki — zawęź zapytanie" : "")
            }
            Toggle(isOn: $panel.searchSubfolders) { Image(systemName: "folder.badge.gearshape") }
                .toggleStyle(.button).buttonStyle(.borderless)
                .disabled(panel.contentSearch)
                .help("Szukaj także w podfolderach").accessibilityLabel("Szukaj w podfolderach")
            if !panel.isRemote {
                Toggle(isOn: $panel.contentSearch) { Image(systemName: "doc.text.magnifyingglass") }
                    .toggleStyle(.button).buttonStyle(.borderless)
                    .help("Szukaj w treści plików przez Spotlight (folder i podfoldery; tylko zindeksowane woluminy)")
                    .accessibilityLabel("Szukaj w treści plików")
            }
            Menu {
                Picker("Rodzaj", selection: $panel.criteria.kind) { ForEach(FilterCriteria.Kind.allCases) { Text($0.title).tag($0) } }
                Picker("Zmodyfikowano", selection: $panel.criteria.age) { ForEach(FilterCriteria.Age.allCases) { Text($0.title).tag($0) } }
                Picker("Rozmiar", selection: $panel.criteria.minSize) { ForEach(FilterCriteria.MinSize.allCases) { Text($0.title).tag($0) } }
                if panel.criteria.isActive { Divider(); Button("Wyczyść filtry") { panel.criteria = FilterCriteria() } }
            } label: {
                Image(systemName: panel.criteria.isActive ? "slider.horizontal.3" : "slider.horizontal.3")
                    .foregroundStyle(panel.criteria.isActive ? theme.accent : .secondary)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help("Filtry: rodzaj, data modyfikacji, rozmiar").accessibilityLabel("Filtry metadanych")
            Button(action: closeFilter) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help("Zamknij filtr (Esc)").accessibilityLabel("Zamknij filtr")
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color.primary.opacity(0.05))
    }

    private var resultsText: String {
        if panel.isRecursiveSearch {
            tr("\(panel.visibleEntries.count)\(panel.searchTruncated ? "+" : "") wyników")
        } else {
            tr("\(panel.visibleEntries.count) z \(panel.entries.count)")
        }
    }

    private func closeFilter() {
        panel.filterText = ""
        panel.criteria = FilterCriteria()
        showFilter = false
        isFieldFocused.wrappedValue = false
        panelFocus.wrappedValue = panel.side
    }
}
