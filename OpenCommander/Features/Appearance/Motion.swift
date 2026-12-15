import SwiftUI
import AppKit

/// Krótkie animacje interfejsu. Przy systemowym „Ogranicz ruch” wszystkie są wyłączone.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var standard: Animation? { reduced ? nil : .snappy(duration: 0.22) }
    static var quick: Animation? { reduced ? nil : .easeInOut(duration: 0.14) }
}
