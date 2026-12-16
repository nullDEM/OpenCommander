import SwiftUI
import OpenCommanderCore

/// Jeden panel: karty, nagłówek z okruszkami, filtr, lista plików i pasek stanu.
/// Poszczególne części to osobne widoki — każdy czyta tylko te dane panelu, których potrzebuje.
struct PanelView: View {
    @Bindable var panel: PanelState
    let tabs: PanelTabs
    let state: AppState
    var focus: FocusState<PanelSide?>.Binding

    @Environment(\.theme) private var theme
    @Environment(\.glass) private var glass
    @State private var showFilter = false
    @AppStorage(FileListSetting.key) private var fastFileList = true
    @FocusState private var filterFocused: Bool

    private var isActive: Bool { state.active == panel.side }

    /// Szybka lista (`NSTableView`) na macOS 15+, chyba że wyłączona w menu Widok; inaczej tabela SwiftUI.
    @ViewBuilder private var fileList: some View {
        if state.isIconView(panel.side) {
            PanelIconGrid(panel: panel, state: state, focus: focus).transition(.opacity)
        } else if #available(macOS 15.0, *), fastFileList {
            FastPanelTable(panel: panel, state: state, focus: focus).transition(.opacity)
        } else {
            PanelTable(panel: panel, state: state, focus: focus).transition(.opacity)
        }
    }

    var body: some View {
        Group {
            if #available(macOS 26.0, *), glass { glassLayout } else { flatLayout }
        }
        .simultaneousGesture(TapGesture().onEnded { state.active = panel.side })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(panel.side == .left ? "Panel lewy" : "Panel prawy")
        .accessibilityValue(isActive ? "aktywny" : "")
        .onChange(of: state.liveFolderSizes, initial: true) { _, on in panel.liveFolderSizes = on }
        .onChange(of: state.filterFocusToken) { _, _ in
            guard isActive else { return }
            showFilter = true
            filterFocused = true
        }
    }

    /// Z Liquid Glass: nad listą pływa szklany nagłówek (karty, nawigacja, ścieżka), lista leży na pełnokryjącej karcie,
    /// a pod nią jest szklana kapsuła stanu. Aktywny panel ma akcent na szkle i na obwodzie karty.
    @available(macOS 26.0, *)
    private var glassLayout: some View {
        let single = state.panelVisibility.isSinglePanel
        let card = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 8) {
            VStack(spacing: 0) {
                if tabs.tabs.count > 1 { TabBar(tabs: tabs, state: state) }
                PanelHeader(panel: panel, state: state, isActive: isActive)
                    .animation(Motion.quick, value: isActive)
            }
            .glassEffect(.regular.tint(isActive ? theme.accent.opacity(0.22) : nil), in: .rect(cornerRadius: 18))
            .zIndex(1)   // lista podpowiedzi ścieżki wystaje nad kartę
            VStack(spacing: 0) {
                if showFilter || panel.isNarrowed {
                    PanelFilterBar(panel: panel, showFilter: $showFilter, isFieldFocused: $filterFocused, panelFocus: focus)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Divider()
                }
                if let error = panel.loadError { PanelErrorBanner(error: error) { panel.reload() } }
                ZStack { fileList }.clipped()
            }
            .background(card.fill(Color(nsColor: theme.cardColor)).shadow(color: .black.opacity(0.14), radius: 8, y: 2))
            .clipShape(card)
            .overlay { card.strokeBorder(isActive ? theme.accent.opacity(0.85) : theme.strokeColor, lineWidth: isActive ? 1.5 : 1) }
            PanelStatusBar(panel: panel)
        }
        .animation(Motion.standard, value: showFilter || panel.isNarrowed)
        .animation(Motion.quick, value: state.isIconView(panel.side))
        .animation(Motion.quick, value: isActive)
        .padding(.top, 4).padding(.bottom, 8)
        .padding(.leading, panel.side == .left || single ? 10 : 2)
        .padding(.trailing, panel.side == .right || single ? 10 : 2)
    }

    /// Bez szkła (macOS 14–25 albo wyłączone w menu Widok): płaskie panele z paskami z motywu.
    private var flatLayout: some View {
        VStack(spacing: 0) {
            if tabs.tabs.count > 1 { TabBar(tabs: tabs, state: state); Divider() }
            // Animacja tylko tam, gdzie zmienia się wygląd aktywności — nie obejmuje tabeli z listą plików.
            PanelHeader(panel: panel, state: state, isActive: isActive)
                .animation(Motion.quick, value: isActive)
                .zIndex(1)   // lista podpowiedzi ścieżki wystaje nad tabelę
            Divider()
            if showFilter || panel.isNarrowed {
                PanelFilterBar(panel: panel, showFilter: $showFilter, isFieldFocused: $filterFocused, panelFocus: focus)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let error = panel.loadError { PanelErrorBanner(error: error) { panel.reload() } }
            // Kontener zajmuje stałe miejsce; w nim lista i ikony przenikają się, zamiast układać się jedno pod drugim.
            ZStack { fileList }
                .clipped()
            PanelStatusBar(panel: panel)
        }
        .animation(Motion.standard, value: showFilter || panel.isNarrowed)
        .animation(Motion.quick, value: state.isIconView(panel.side))
        .panelBackground()
        // Wyraźny wskaźnik aktywnego panelu: pas w kolorze akcentu nad nagłówkiem.
        .overlay(alignment: .top) {
            Rectangle().fill(isActive ? theme.accent : Color.clear).frame(height: 3)
                .animation(Motion.quick, value: isActive)
        }
    }
}
