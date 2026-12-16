import SwiftUI

/// Zawartość menu „Motyw”: tryb wyglądu i kolor akcentu (jak w Ustawieniach systemowych → Wygląd) oraz szkło.
/// Używana w pasku menu i w menu na pasku narzędzi.
struct ThemeMenuContent: View {
    @Bindable var state: AppState

    var body: some View {
        Picker("Wygląd", selection: $state.appearanceMode) {
            ForEach(AppearanceMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.inline)
        Picker("Kolor akcentu", selection: $state.accentChoice) {
            ForEach(AccentChoice.allCases) { choice in
                Label { Text(choice.title) } icon: { Image(nsImage: choice.swatch) }.tag(choice)
            }
        }
        .pickerStyle(.inline)
        if LiquidGlass.isSupported {
            Divider()
            Toggle("Szkło (Liquid Glass)", isOn: $state.useGlass)
        }
    }
}
