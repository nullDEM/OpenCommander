import SwiftUI
import AppKit
import OpenCommanderCore

/// Postęp trwającej operacji na ikonie w Docku. Osobny widok, żeby zmiana procentu nie przeliczała całego okna.
struct DockProgressObserver: View {
    let operations: OperationCenter

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: operations.activePercent, initial: true) { _, percent in DockProgress.show(percent) }
            .accessibilityHidden(true)
    }
}

@MainActor
enum DockProgress {
    private(set) static var shown: Int?
    private static var tile: TileView?

    static func show(_ percent: Int?) {
        guard percent != shown else { return }
        shown = percent
        let dock = NSApp.dockTile
        if let percent {
            let view = tile ?? TileView(frame: NSRect(origin: .zero, size: dock.size))
            tile = view
            view.percent = percent
            if dock.contentView !== view { dock.contentView = view }
        } else {
            dock.contentView = nil
            tile = nil
        }
        dock.display()
    }

    private final class TileView: NSView {
        var percent = 0

        override func draw(_ dirtyRect: NSRect) {
            NSApp.applicationIconImage.draw(in: bounds)
            let track = NSRect(x: bounds.width * 0.12, y: bounds.height * 0.10, width: bounds.width * 0.76, height: bounds.height * 0.11)
            let radius = track.height / 2
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).fill()
            let inner = track.insetBy(dx: 2, dy: 2)
            let width = max(inner.height, inner.width * CGFloat(min(max(percent, 0), 100)) / 100)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: width, height: inner.height),
                         xRadius: inner.height / 2, yRadius: inner.height / 2).fill()
        }
    }
}
