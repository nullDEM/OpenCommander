import SwiftUI
import OpenCommanderCore

/// Panel boczny: zakładki „Informacje” i „Podgląd” (F3 przełącza na podgląd).
struct InspectorContainer: View {
    @Bindable var state: AppState
    @Environment(\.glass) private var glass
    @Environment(\.theme) private var theme

    private var picker: some View {
        Picker("Panel boczny", selection: $state.inspectorTab) {
            ForEach(InspectorTab.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    @ViewBuilder private var content: some View {
        switch state.inspectorTab {
        case .info: InfoPanel(state: state)
        case .preview: PreviewPane(state: state)
        }
    }

    var body: some View {
        if glass {
            // Tak jak panele z plikami: szklany przełącznik nad pełnokryjącą kartą z treścią.
            let card = RoundedRectangle(cornerRadius: 14, style: .continuous)
            VStack(spacing: 8) {
                picker.padding(6).glassBackground(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                content
                    .background(card.fill(Color(nsColor: theme.cardColor)).shadow(color: .black.opacity(0.14), radius: 8, y: 2))
                    .clipShape(card)
                    .overlay { card.strokeBorder(theme.strokeColor) }
            }
            .padding(.top, 4).padding(.bottom, 8).padding(.leading, 2).padding(.trailing, 10)
        } else {
            VStack(spacing: 0) {
                picker.padding(8)
                Divider()
                content
            }
        }
    }
}

/// Pasek klawiszy funkcyjnych (jak w Total Commanderze). Na klawiaturze Maca często trzeba trzymać fn.
struct FunctionKeyBar: View {
    let state: AppState
    @Environment(\.glass) private var glass

    var body: some View {
        let p = state.activePanel
        let hasSel = !p.selection.isEmpty
        bar(p, hasSel)
    }

    @ViewBuilder private func bar(_ p: PanelState, _ hasSel: Bool) -> some View {
        if #available(macOS 26.0, *), glass {
            GlassEffectContainer(spacing: 6) { keys(p, hasSel).padding(.horizontal, 10).padding(.bottom, 8).disabled(state.isBusyWithDialog) }
        } else {
            keys(p, hasSel)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .barBackground()
                .disabled(state.isBusyWithDialog)
        }
    }

    private func keys(_ p: PanelState, _ hasSel: Bool) -> some View {
        HStack(spacing: glass ? 5 : 4) {
            key("F2", tr("Zmień nazwę"), enabled: p.selection.count == 1) { state.requestRename() }
            key("F3", tr("Podgląd"), enabled: true) { state.togglePreview() }
            key("F4", tr("Edytuj"), enabled: hasSel && !p.isRemote) { state.editSelection() }
            key("F5", tr("Kopiuj"), enabled: state.canCopy) { state.transferSelection(.copy) }
            key("F6", tr("Przenieś"), enabled: state.canMove) { state.transferSelection(.move) }
            key("F7", tr("Nowy folder"), enabled: true) { state.requestNewFolder() }
            key("F8", p.isRemote ? tr("Usuń") : tr("Do Kosza"), enabled: hasSel) { state.requestTrash() }
            key("⌥⌘T", "Terminal", enabled: !p.isRemote) { state.openTerminal() }
        }
    }

    private func key(_ k: String, _ title: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(k).font(.caption.monospaced().weight(.semibold)).foregroundStyle(.secondary)
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .keyButtonStyle()
        .controlSize(.small)
        .disabled(!enabled)
        .accessibilityLabel("\(title) (\(k))")
    }
}
