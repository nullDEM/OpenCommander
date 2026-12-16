import SwiftUI
import OpenCommanderCore

/// Nagłówek panelu: nawigacja (wstecz / dalej / w górę), okruszki ścieżki, wybór folderu i nowa karta.
struct PanelHeader: View {
    let panel: PanelState
    let state: AppState
    let isActive: Bool
    @Environment(\.theme) private var theme
    @Environment(\.glass) private var glass

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Button { panel.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!panel.canGoBack).help("Wstecz (⌘[)").accessibilityLabel("Wstecz")
                Button { panel.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!panel.canGoForward).help("Dalej (⌘])").accessibilityLabel("Dalej")
                Button { panel.goUp() } label: { Image(systemName: "arrow.up") }
                    .disabled(!panel.canGoUp).help("Folder nadrzędny (⌘↑)").accessibilityLabel("Folder nadrzędny")
            }
            if let server = state.serverProfile(of: panel.location) { ServerBadge(profile: server) }
            if state.editingPathSide == panel.side {
                PathEditField(panel: panel, state: state)
            } else {
                // `.equatable()`: bez tego domknięcie `onSelect` (nieporównywalne) wymuszałoby przeliczenie okruszków przy każdej zmianie zaznaczenia.
                BreadcrumbBar(url: panel.location, serverName: state.serverName(of: panel.location), onSelect: { panel.navigate(to: $0) })
                    .equatable()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { crumbBackground }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { state.active = panel.side; state.beginPathEditing() }
                    .help(panel.isRemote ? "" : "Dwuklik lub ⌘L — wpisz ścieżkę")
            }
            if panel.isLoading { ProgressView().controlSize(.small).accessibilityLabel("Ładowanie") }
            Button(action: chooseFolder) { Image(systemName: "folder") }
                .help("Wybierz folder… (⇧⌘O)").accessibilityLabel("Wybierz folder")
            Button(action: newTab) { Image(systemName: "plus.square.on.square") }
                .help("Nowa karta (⌘T)").accessibilityLabel("Nowa karta")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 6)
        // Sygnał aktywności niezależny od koloru akcentu (bywa grafitowy): nieaktywny nagłówek jest przygaszony.
        .opacity(isActive ? 1 : (glass ? 0.78 : 0.6))
        .background(isActive && !glass ? theme.accent.opacity(0.12) : Color.clear)
        // Pas w kolorze serwera pod nagłówkiem: widać, na którym serwerze jest panel, także gdy jest nieaktywny.
        .overlay(alignment: .bottom) {
            if let server = state.serverProfile(of: panel.location) {
                // Na szkle krótka kapsuła z marginesem, żeby nie wystawała poza zaokrąglone rogi.
                Capsule().fill(server.color.style).frame(height: glass ? 3 : 2)
                    .padding(.horizontal, glass ? 18 : 0).padding(.bottom, glass ? 2 : 0)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var crumbBackground: some View {
        if glass {
            Capsule().fill(Color.primary.opacity(isActive ? 0.10 : 0.06))
        } else {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(isActive ? 0.09 : 0.05))
        }
    }

    private func chooseFolder() {
        state.active = panel.side
        state.chooseFolder()
    }

    private func newTab() {
        state.active = panel.side
        state.newTab()
    }
}
