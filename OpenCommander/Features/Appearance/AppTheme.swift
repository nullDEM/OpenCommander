import SwiftUI
import AppKit

/// Motyw aplikacji. „Systemowy” niczego nie zmienia (wygląd i kolor wyróżnienia z ustawień macOS).
enum AppTheme: String, CaseIterable, Identifiable {
    case system, graphite, light, nord, classic
    var id: String { rawValue }

    static let key = "OpenCommander.theme"

    var title: String {
        switch self {
        case .system: return "Systemowy"
        case .graphite: return "Ciemny grafit"
        case .light: return "Jasny"
        case .nord: return "Nord"
        case .classic: return "Klasyczny niebieski"
        }
    }

    /// Jasny lub ciemny wygląd całej aplikacji — kolory tekstu systemu zostają czytelne na tle motywu.
    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .graphite, .nord, .classic: return NSAppearance(named: .darkAqua)
        }
    }

    /// Kolory motywu; `nil` = zostaw systemowe.
    var palette: Palette? {
        switch self {
        case .system: return nil
        case .graphite: return Palette(panel: 0x1B1C1E, bar: 0x26272A, sidebar: 0x202124, accent: 0xE0913A, selection: 0x8A5314)
        case .light: return Palette(panel: 0xFFFFFF, bar: 0xF1F3F6, sidebar: 0xE9EDF2, accent: 0x1F66D0, selection: 0x1F66D0)
        case .nord: return Palette(panel: 0x2E3440, bar: 0x3B4252, sidebar: 0x2A303B, accent: 0xA6DCE8, selection: 0x4C6A92)
        case .classic: return Palette(panel: 0x0B1F6B, bar: 0x14308A, sidebar: 0x091957, accent: 0xFFD54A, selection: 0x00707F)
        }
    }

    struct Palette {
        let panel: NSColor, bar: NSColor, sidebar: NSColor, accent: NSColor
        /// Tło zaznaczonego wiersza — zawsze pod białym tekstem, więc ciemniejsze niż `accent`.
        let selection: NSColor

        init(panel: Int, bar: Int, sidebar: Int, accent: Int, selection: Int) {
            func c(_ v: Int) -> NSColor {
                NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
            }
            self.panel = c(panel); self.bar = c(bar); self.sidebar = c(sidebar); self.accent = c(accent); self.selection = c(selection)
        }
    }

    var accent: Color { palette.map { Color(nsColor: $0.accent) } ?? .accentColor }
    /// Żółte wyróżnienie na granacie dawałoby szary pasek — motyw klasyczny ma osobny, błękitny.
    var sizeBarColor: NSColor {
        self == .classic ? NSColor(srgbRed: 0.36, green: 0.75, blue: 1, alpha: 1) : palette?.accent ?? .controlAccentColor
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = AppTheme.system }

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

private struct ThemedBackground: ViewModifier {
    @Environment(\.theme) private var theme
    let part: KeyPath<AppTheme.Palette, NSColor>
    let fallback: AnyShapeStyle

    func body(content: Content) -> some View {
        content.background(theme.palette.map { AnyShapeStyle(Color(nsColor: $0[keyPath: part])) } ?? fallback)
    }
}

private struct ThemedSidebar: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if let p = theme.palette {
            content.scrollContentBackground(.hidden).background(Color(nsColor: p.sidebar).ignoresSafeArea())
        } else {
            content
        }
    }
}

private struct ThemedToolbar: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if let p = theme.palette {
            content.toolbarBackground(Color(nsColor: p.bar), for: .windowToolbar).toolbarBackground(.visible, for: .windowToolbar)
        } else {
            content
        }
    }
}

extension View {
    /// Tło pasków (stan, karty, operacje) — z motywu albo systemowe `.bar`.
    func barBackground() -> some View { modifier(ThemedBackground(part: \.bar, fallback: AnyShapeStyle(.bar))) }
    /// Tło paneli z listą plików.
    func panelBackground() -> some View { modifier(ThemedBackground(part: \.panel, fallback: AnyShapeStyle(.background))) }
    func themedSidebar() -> some View { modifier(ThemedSidebar()) }
    func themedToolbar() -> some View { modifier(ThemedToolbar()) }
}
