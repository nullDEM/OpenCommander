import Foundation
import Observation
import OpenCommanderCore

/// Gęstość listy plików (wysokość wiersza).
enum ListDensity: String, CaseIterable, Identifiable {
    case compact, normal, relaxed
    var id: String { rawValue }
    var rowHeight: CGFloat { self == .compact ? 18 : (self == .normal ? 22 : 28) }
    var title: String {
        switch self {
        case .compact: return tr("Zwarta")
        case .normal: return tr("Zwykła")
        case .relaxed: return tr("Luźna")
        }
    }
}

/// Zwykłe preferencje (bez sekretów); każda zapisuje się od razu.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let prefix = "OpenCommander."

    /// Lista pomijanych jest domyślnie wyłączona: transfer nie może po cichu wysłać mniej, niż zaznaczono.
    var exclusionsEnabled: Bool { didSet { save(exclusionsEnabled, "exclusionsEnabled") } }
    var exclusionsText: String { didSet { save(exclusionsText, "exclusions") } }
    /// Limit w kB/s (1 kB = 1000 B); 0 = bez limitu.
    var speedLimit: Int { didSet { save(speedLimit, "speedLimit"); applySpeedLimit() } }
    var notifications: Bool { didSet { save(notifications, "notifications") } }
    var typeColors: Bool { didSet { save(typeColors, "typeColors") } }
    var density: ListDensity { didSet { save(density.rawValue, "listDensity") } }
    var language: AppLanguage { didSet { language.store() } }
    var backups: [ServerBackup] { didSet { ServerBackupStore().save(backups) } }

    static let suggestedExclusions = ".DS_Store\n.git\nnode_modules\ncache/\n*.log"
    static let speedChoices = [0, 250, 500, 1000, 2000, 5000, 10_000]

    init() {
        let d = UserDefaults.standard, p = Self.prefix
        exclusionsEnabled = d.bool(forKey: p + "exclusionsEnabled")
        exclusionsText = d.string(forKey: p + "exclusions") ?? Self.suggestedExclusions
        speedLimit = max(0, d.integer(forKey: p + "speedLimit"))
        notifications = d.object(forKey: p + "notifications") as? Bool ?? true
        typeColors = d.bool(forKey: p + "typeColors")
        density = d.string(forKey: p + "listDensity").flatMap(ListDensity.init(rawValue:)) ?? .normal
        language = AppLanguage.stored()
        backups = ServerBackupStore().load()
        applySpeedLimit()
    }

    var exclusions: NamePatterns { exclusionsEnabled ? NamePatterns(exclusionsText) : .none }

    static func speedTitle(_ kBps: Int) -> String { kBps == 0 ? tr("Bez limitu") : ProgressFormat.bytes(Int64(kBps) * 1000) + "/s" }

    private func applySpeedLimit() { TransferLimiter.shared.bytesPerSecond = speedLimit > 0 ? Int64(speedLimit) * 1000 : nil }
    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: Self.prefix + key) }
}
