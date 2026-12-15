import SwiftUI
import AppKit

/// Kolorowe kropki tagów Findera (kolor według nazwy etykiety standardowej; inne tagi — szare).
struct TagDots: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: -3) {
            ForEach(tags.prefix(4), id: \.self) { tag in
                Circle().fill(Color(nsColor: TagDot.color(for: tag)))
                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1))
                    .frame(width: 9, height: 9)
            }
        }
        .help(tags.joined(separator: ", "))
        .accessibilityLabel("Tagi: \(tags.joined(separator: ", "))")
    }
}

enum TagDot {
    /// Nazwy standardowych etykiet w języku systemu i po angielsku (tagi zapisane na innym Macu).
    private static let colors: [String: NSColor] = {
        var map: [String: NSColor] = [:]
        let names = NSWorkspace.shared.fileLabels, cols = NSWorkspace.shared.fileLabelColors
        for i in 1..<min(names.count, cols.count) { map[names[i].lowercased()] = cols[i] }
        let english = ["gray", "green", "purple", "blue", "yellow", "red", "orange"]
        for (i, n) in english.enumerated() where i + 1 < cols.count { map[n] = cols[i + 1] }
        return map
    }()

    static func color(for tag: String) -> NSColor { colors[tag.lowercased()] ?? .tertiaryLabelColor }

    /// Ikona do menu (menu nie pokazuje kształtów SwiftUI, tylko obrazy).
    static func image(_ color: NSColor, checked: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            if checked {
                NSColor.white.setStroke()
                let p = NSBezierPath(); p.lineWidth = 1.6
                p.move(to: NSPoint(x: 3.5, y: 6)); p.line(to: NSPoint(x: 5.5, y: 3.8)); p.line(to: NSPoint(x: 8.8, y: 8.2)); p.stroke()
            }
            return true
        }
        return img
    }
}
