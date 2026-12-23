import OpenCommanderCore
import SwiftUI
import AppKit

/// Tryb wyglądu — tak jak w Ustawieniach systemowych → Wygląd.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return tr("Automatycznie")
        case .light: return tr("Jasny")
        case .dark: return tr("Ciemny")
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    /// `nil` = jak w systemie (Automatycznie przełącza się razem z macOS).
    var appearance: NSAppearance? {
        switch self {
        case .auto: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Kolor akcentu — te same, które macOS oferuje w Ustawieniach systemowych → Wygląd → Kolor akcentu.
/// „Jak w systemie” używa koloru wybranego w ustawieniach macOS (Wielokolorowy to domyślny niebieski).
enum AccentChoice: String, CaseIterable, Identifiable {
    case system, blue, purple, pink, red, orange, yellow, green, graphite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return tr("Jak w ustawieniach systemu")
        case .blue: return tr("Niebieski")
        case .purple: return tr("Fioletowy")
        case .pink: return tr("Różowy")
        case .red: return tr("Czerwony")
        case .orange: return tr("Pomarańczowy")
        case .yellow: return tr("Żółty")
        case .green: return tr("Zielony")
        case .graphite: return tr("Grafitowy")
        }
    }

    /// Kolory systemowe (dopasowują się do jasnego i ciemnego wyglądu), tak jak w kontrolkach macOS.
    var nsColor: NSColor {
        switch self {
        case .system: return .controlAccentColor
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .graphite: return .systemGray
        }
    }

    var color: Color { self == .system ? .accentColor : Color(nsColor: nsColor) }

    /// Kółko jak w Ustawieniach systemowych (dla „Jak w systemie” — kółko z kolorowych klinów). Obraz nie jest szablonem,
    /// więc menu pokazuje prawdziwy kolor.
    var swatch: NSImage {
        let choice = self
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let disc = rect.insetBy(dx: 1, dy: 1)
            if choice == .system {
                let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple]
                let center = NSPoint(x: disc.midX, y: disc.midY)
                for (i, color) in colors.enumerated() {
                    let wedge = NSBezierPath()
                    wedge.move(to: center)
                    wedge.appendArc(withCenter: center, radius: disc.width / 2, startAngle: CGFloat(i) * 60, endAngle: CGFloat(i + 1) * 60)
                    wedge.close()
                    color.setFill(); wedge.fill()
                }
            } else {
                choice.nsColor.setFill()
                NSBezierPath(ovalIn: disc).fill()
            }
            NSColor.black.withAlphaComponent(0.25).setStroke()
            let ring = NSBezierPath(ovalIn: disc); ring.lineWidth = 0.5; ring.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Motyw aplikacji: tryb wyglądu i kolor akcentu z ustawień macOS. Reszta interfejsu (tła okna, karty, paski, pasek boczny)
/// używa kolorów systemowych, więc aplikacja wygląda jak natywna.
struct AppTheme: Equatable {
    var mode: AppearanceMode = .auto
    var choice: AccentChoice = .system

    static let system = AppTheme()

    static let modeKey = "OpenCommander.appearance"
    static let accentKey = "OpenCommander.accent"
    /// Dawny klucz z własnymi motywami (grafit, Nord…); wartości są przenoszone do trybu wyglądu.
    private static let legacyKey = "OpenCommander.theme"

    /// Zapisany motyw; przy pierwszym uruchomieniu po aktualizacji przenosi wybór z dawnych, autorskich motywów.
    static func loadStored(_ defaults: UserDefaults = .standard) -> AppTheme {
        if let legacy = defaults.string(forKey: legacyKey) {
            if defaults.string(forKey: modeKey) == nil {
                let mode: AppearanceMode = ["light", "paper"].contains(legacy) ? .light : (legacy == "system" ? .auto : .dark)
                defaults.set(mode.rawValue, forKey: modeKey)
            }
            defaults.removeObject(forKey: legacyKey)
        }
        return AppTheme(mode: defaults.string(forKey: modeKey).flatMap(AppearanceMode.init(rawValue:)) ?? .auto,
                        choice: defaults.string(forKey: accentKey).flatMap(AccentChoice.init(rawValue:)) ?? .system)
    }

    var appearance: NSAppearance? { mode.appearance }
    var accent: Color { choice.color }
    /// Kolor dla `.tint`; `nil` zostawia kolor akcentu z ustawień systemu.
    var tint: Color? { choice == .system ? nil : choice.color }
    /// Kolor paska rozmiaru (zwykły akcent; dynamiczny, więc przechodzi razem z jasnym i ciemnym wyglądem).
    var sizeBarColor: NSColor { choice.nsColor }
    /// Tło karty z listą plików (treść zawsze na pełnym kontraście, także gdy dookoła jest szkło).
    var cardColor: NSColor { .controlBackgroundColor }
    var strokeColor: Color { Color.primary.opacity(0.12) }

    /// Tło zaznaczonego wiersza: akcent przyciemniony tak, by biały tekst miał kontrast co najmniej 4,5 (żółty i pomarańczowy
    /// w czystej postaci tego nie spełniają). Kolor dynamiczny — liczony osobno dla jasnego i ciemnego wyglądu.
    var selectionColor: NSColor { Self.selectionColors[choice] ?? .selectedContentBackgroundColor }

    private static let selectionColors: [AccentChoice: NSColor] = Dictionary(uniqueKeysWithValues: AccentChoice.allCases.map { choice in
        let base = choice.nsColor
        return (choice, NSColor(name: nil) { appearance in
            var resolved = base
            appearance.performAsCurrentDrawingAppearance { resolved = base.usingColorSpace(.sRGB) ?? base }
            return readableOnWhite(resolved)
        })
    })

    /// Przyciemnia kolor krokami po 4%, aż biały tekst na nim ma kontrast co najmniej `minimum`.
    static func readableOnWhite(_ color: NSColor, minimum: Double = 4.5) -> NSColor {
        guard let c = color.usingColorSpace(.sRGB) else { return color }
        var t: CGFloat = 0
        while t <= 0.84 {
            let candidate = NSColor(srgbRed: c.redComponent * (1 - t), green: c.greenComponent * (1 - t), blue: c.blueComponent * (1 - t), alpha: 1)
            if contrast(candidate, .white) >= minimum { return candidate }
            t += 0.04
        }
        return NSColor(white: 0.1, alpha: 1)
    }

    /// Współczynnik kontrastu WCAG dwóch kolorów (1–21).
    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        func luminance(_ color: NSColor) -> Double {
            let c = color.usingColorSpace(.sRGB) ?? color
            func lin(_ v: CGFloat) -> Double { let d = Double(v); return d <= 0.03928 ? d / 12.92 : pow((d + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = AppTheme.system }

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Tło paska lub panelu: materiał systemowy. W trybie szkła nie rysuje nic: pasek jest wtedy szkłem, a panel — kartą.
private struct SystemBackground: ViewModifier {
    @Environment(\.glass) private var glass
    let bar: Bool
    let keepInGlass: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if glass && !keepInGlass {
            content
        } else if bar {
            content.background(.bar)
        } else {
            content.background(.background)
        }
    }
}

extension View {
    /// Tło pasków (stan, karty, operacje). W trybie szkła nic (zob. `floatingBar`).
    func barBackground() -> some View { modifier(SystemBackground(bar: true, keepInGlass: false)) }
    /// Tło paneli z listą plików. `opaque`: także w trybie szkła (podgląd tekstu potrzebuje pełnego kontrastu).
    func panelBackground(opaque: Bool = false) -> some View { modifier(SystemBackground(bar: false, keepInGlass: opaque)) }
}
