import AppKit
import SwiftUI
import OpenCommanderCore

/// Kolory nazw według rodzaju pliku: te same kolory systemowe co w macOS, w jasnym wyglądzie przyciemnione do czytelnego kontrastu.
/// Foldery, dokumenty i pozostałe pliki zostają w zwykłym kolorze tekstu.
enum FileTypeColor {
    static func color(for e: FileEntry) -> Color? {
        guard !e.isDirectory else { return nil }
        for (kind, color) in table where FilterCriteria.matches(kind, e) { return color }
        return nil
    }

    private static let table: [(FilterCriteria.Kind, Color)] = [
        (.images, make(.systemGreen)), (.videos, make(.systemPurple)), (.audio, make(.systemPink)),
        (.archives, make(.systemOrange)), (.pdf, make(.systemRed)), (.code, make(.systemBlue)),
    ]

    private static func make(_ base: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            var c = base
            appearance.performAsCurrentDrawingAppearance { c = base.usingColorSpace(.sRGB) ?? base }
            return appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c : AppTheme.readableOnWhite(c)
        })
    }
}

/// Czy nazwy mają kolory (ustawienie „Kolory typów plików”).
private struct TypeColorsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var typeColors: Bool { get { self[TypeColorsKey.self] } set { self[TypeColorsKey.self] = newValue } } }

/// Nazwa pliku w kolorze rodzaju; na zaznaczonym wierszu zostaje biały tekst systemowy.
struct TypeColoredName: ViewModifier {
    let entry: FileEntry
    let enabled: Bool
    @Environment(\.backgroundProminence) private var prominence
    @ViewBuilder func body(content: Content) -> some View {
        if enabled, prominence != .increased, let c = FileTypeColor.color(for: entry) { content.foregroundStyle(c) } else { content }
    }
}
