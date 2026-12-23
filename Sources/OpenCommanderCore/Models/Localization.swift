import Foundation

/// Tekst interfejsu w języku aplikacji. Kluczem jest polski tekst; tłumaczenia leżą w pakiecie aplikacji
/// (`en.lproj/Localizable.strings`), a bez nich (testy, narzędzia) zostaje polski.
/// Liczby bez separatorów tysięcy — w tekstach bywają porty i kody błędów.
public func tr(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .main, locale: Locale(identifier: "en_US_POSIX"))
}

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, pl, en
    public var id: String { rawValue }
    /// Nazwy języków zawsze we własnym języku — żeby dało się wrócić z obcego.
    public var title: String {
        switch self {
        case .system: return tr("Jak w systemie")
        case .pl: return "Polski"
        case .en: return "English"
        }
    }
    private static let key = "AppleLanguages"
    /// Wybór zapisany dla tej aplikacji (to samo ustawienie zmienia macOS w Język i region → Aplikacje).
    public static func stored(in defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) -> AppLanguage {
        guard let own = domain.flatMap({ defaults.persistentDomain(forName: $0) })?[key] as? [String], let first = own.first else { return .system }
        return first.hasPrefix("pl") ? .pl : (first.hasPrefix("en") ? .en : .system)
    }
    /// Zaczyna działać po ponownym uruchomieniu.
    public func store(in defaults: UserDefaults = .standard) {
        if self == .system { defaults.removeObject(forKey: Self.key) } else { defaults.set([rawValue], forKey: Self.key) }
    }
    /// Czy interfejs działa teraz po angielsku — pytamy o samo tłumaczenie, bo tylko ono decyduje, co widać na ekranie.
    public static let isEnglish = tr("Anuluj") == "Cancel"
    /// Język tekstów dla widoków SwiftUI poza oknem: `NSHostingMenu` nie dziedziczy środowiska i sam z siebie przyjmuje angielski.
    public static let interfaceLocale = Locale(identifier: isEnglish ? "en" : "pl")
}
