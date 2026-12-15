import SwiftUI
import OpenCommanderCore

/// Panel boczny: zakładki „Informacje” i „Podgląd” (F3 przełącza na podgląd).
struct InspectorContainer: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            Picker("Panel boczny", selection: $state.inspectorTab) {
                ForEach(InspectorTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(8)
            Divider()
            switch state.inspectorTab {
            case .info: InfoPanel(state: state)
            case .preview: PreviewPane(state: state)
            }
        }
    }
}

/// Pasek klawiszy funkcyjnych (jak w Total Commanderze). Na klawiaturze Maca często trzeba trzymać fn.
struct FunctionKeyBar: View {
    let state: AppState

    var body: some View {
        let p = state.activePanel
        let hasSel = !p.selection.isEmpty
        HStack(spacing: 4) {
            key("F2", "Zmień nazwę", enabled: p.selection.count == 1) { state.requestRename() }
            key("F3", "Podgląd", enabled: true) { state.togglePreview() }
            key("F4", "Edytuj", enabled: hasSel && !p.isRemote) { state.editSelection() }
            key("F5", "Kopiuj", enabled: state.canCopy) { state.transferSelection(.copy) }
            key("F6", "Przenieś", enabled: state.canMove) { state.transferSelection(.move) }
            key("F7", "Nowy folder", enabled: true) { state.requestNewFolder() }
            key("F8", p.isRemote ? "Usuń" : "Do Kosza", enabled: hasSel) { state.requestTrash() }
            key("⌥⌘T", "Terminal", enabled: !p.isRemote) { state.openTerminal() }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .barBackground()
        .disabled(state.isBusyWithDialog)
    }

    private func key(_ k: String, _ title: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(k).font(.caption.monospaced().weight(.semibold)).foregroundStyle(.secondary)
                Text(title).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(!enabled)
        .accessibilityLabel("\(title) (\(k))")
    }
}
