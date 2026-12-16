import SwiftUI

private struct GlassKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Czy interfejs używa Liquid Glass (macOS 26+ i włączone w menu Widok). Ustawiane raz, w głównym oknie.
    var glass: Bool {
        get { self[GlassKey.self] }
        set { self[GlassKey.self] = newValue }
    }
}

enum LiquidGlass {
    /// Szkło jest częścią systemu od macOS 26; wcześniej interfejs zostaje płaski (paski z motywu).
    static var isSupported: Bool {
        if #available(macOS 26.0, *) { return true } else { return false }
    }
}

private struct GlassBackground<S: Shape>: ViewModifier {
    @Environment(\.glass) private var glass
    let shape: S
    let tint: Color?
    let interactive: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), glass {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content
        }
    }
}

/// Pływający pasek u dołu okna: szkło z marginesem; bez szkła — płaski pasek z motywu na całą szerokość.
private struct FloatingBar: ViewModifier {
    @Environment(\.glass) private var glass
    let cornerRadius: CGFloat
    let tint: Color?

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), glass {
            content
                .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: cornerRadius))
                .padding(.horizontal, 10).padding(.bottom, 8)
        } else {
            content.barBackground()
        }
    }
}

/// Przyciski z klawiszami F: kapsuły z bezbarwnego, reagującego na dotyk szkła (styl `.glass` przejmowałby kolor akcentu
/// i dawał rząd jaskrawych plam); bez szkła — zwykłe przyciski z ramką.
private struct KeyButtonStyle: ViewModifier {
    @Environment(\.glass) private var glass
    @Environment(\.isEnabled) private var isEnabled

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *), glass {
            content
                .buttonStyle(.plain)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .glassEffect(.regular.interactive(isEnabled), in: Capsule())
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.5)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// Wysokość zawartości mierzona w tle — do list, które mają mieć tyle miejsca, ile potrzebują (do limitu).
struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// Szkło w podanym kształcie; gdy szkło jest wyłączone, widok zostaje bez zmian (wywołujący sam rysuje tło).
    func glassBackground<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassBackground(shape: shape, tint: tint, interactive: interactive))
    }

    func floatingBar(cornerRadius: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(FloatingBar(cornerRadius: cornerRadius, tint: tint))
    }

    func keyButtonStyle() -> some View { modifier(KeyButtonStyle()) }
}
