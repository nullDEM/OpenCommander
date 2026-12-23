import Foundation

/// Kolor rozpoznawczy połączenia (pasek boczny, nagłówek panelu, karty). Sama nazwa — odcień wybiera interfejs.
public enum ServerColor: String, CaseIterable, Sendable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .red: return tr("Czerwony")
        case .orange: return tr("Pomarańczowy")
        case .yellow: return tr("Żółty")
        case .green: return tr("Zielony")
        case .teal: return tr("Morski")
        case .blue: return tr("Niebieski")
        case .purple: return tr("Fioletowy")
        case .pink: return tr("Różowy")
        }
    }

    /// Stały kolor dla połączenia bez wybranego koloru — zależy tylko od identyfikatora, więc nie zmienia się między uruchomieniami.
    public static func automatic(for id: UUID) -> ServerColor {
        let sum = withUnsafeBytes(of: id.uuid) { $0.reduce(0) { $0 + Int($1) } }
        return allCases[sum % allCases.count]
    }

    /// Propozycja dla nowego połączenia: pierwszy kolor, którego nie używa żadne inne (gdy wszystkie zajęte — najrzadszy).
    public static func suggested(for profiles: [ConnectionProfile]) -> ServerColor {
        let used = profiles.map(\.color)
        return allCases.enumerated().min { a, b in
            let ca = used.filter { $0 == a.element }.count, cb = used.filter { $0 == b.element }.count
            return ca == cb ? a.offset < b.offset : ca < cb
        }!.element
    }
}

extension ConnectionProfile {
    /// Kolor wybrany w profilu albo automatyczny (także gdy zapisana nazwa jest nieznana, np. z nowszej wersji).
    public var color: ServerColor { colorName.flatMap(ServerColor.init(rawValue:)) ?? .automatic(for: id) }
}
