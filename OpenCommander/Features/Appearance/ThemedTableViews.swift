import AppKit
import OpenCommanderCore

/// Wiersz listy z zaznaczeniem w kolorze motywu; w motywie systemowym rysuje je AppKit.
final class ThemedRowView: NSTableRowView {
    var selectionColor: NSColor? { didSet { if selectionColor != oldValue { needsDisplay = true } } }

    override func drawSelection(in dirtyRect: NSRect) {
        guard let selectionColor, selectionHighlightStyle != .none else { super.drawSelection(in: dirtyRect); return }
        // Nieaktywny panel: przygaszone zaznaczenie, żeby było widać, gdzie trafią klawisze.
        let alpha: CGFloat = isEmphasized ? 1 : 0.45
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 7, yRadius: 7)
        // Kolor dynamiczny (jasny/ciemny wygląd) rozwiązujemy w bieżącym kontekście rysowania.
        let base = selectionColor.usingColorSpace(.sRGB) ?? selectionColor
        // Lekki gradient i jasna krawędź u góry: zaznaczenie wygląda jak szklana pastylka, nie płaski prostokąt.
        NSGradient(starting: (base.blended(withFraction: 0.18, of: .white) ?? base).withAlphaComponent(alpha),
                   ending: base.withAlphaComponent(alpha))?.draw(in: shape, angle: -90)
        NSColor.white.withAlphaComponent(0.16 * alpha).setStroke()
        shape.lineWidth = 0.75
        shape.stroke()
    }
}

/// Komórka rozmiaru z paskiem w tle. Pasek rysowany w `draw`, bez dodatkowych widoków — lista ma tysiące wierszy.
final class SizeBarCellView: NSTableCellView {
    var fraction: Double = 0 { didSet { if fraction != oldValue { needsDisplay = true } } }
    var barColor: NSColor = .controlAccentColor { didSet { if barColor != oldValue { needsDisplay = true } } }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let area = bounds.insetBy(dx: 0, dy: 3)
        let width = area.width * CGFloat(fraction)
        guard width >= 2 else { return }   // kreska przy każdym drobnym pliku tylko zaśmieca listę
        (backgroundStyle == .emphasized ? NSColor.white.withAlphaComponent(0.25) : barColor.withAlphaComponent(0.28)).setFill()
        NSBezierPath(roundedRect: NSRect(x: area.minX, y: area.minY, width: width, height: area.height), xRadius: 3, yRadius: 3).fill()
    }
}
