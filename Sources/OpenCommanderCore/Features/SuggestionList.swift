import Foundation

/// Lista podpowiedzi z wyróżnioną pozycją. Podpowiedzi przychodzą z tła z opóźnieniem, więc wyróżnienie musi zawsze
/// wskazywać istniejącą pozycję — także gdy nowa lista jest krótsza albo pusta.
public struct SuggestionList: Equatable, Sendable {
    public private(set) var items: [URL] = []
    public private(set) var highlighted: Int?

    public init() {}

    /// Nowa lista: wyróżnienie dotyczyło poprzedniej, więc znika (chyba że nic się nie zmieniło).
    public mutating func replace(with new: [URL]) {
        guard new != items else { return }
        items = new; highlighted = nil
    }

    public mutating func clearHighlight() { highlighted = nil }

    public mutating func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        highlighted = min(max((highlighted ?? (delta > 0 ? -1 : items.count)) + delta, 0), items.count - 1)
    }

    /// Pozycja wyróżniona przez użytkownika.
    public var chosen: URL? { highlighted.map { items[$0] } }
    /// Do uzupełnienia klawiszem Tab: wyróżniona albo pierwsza.
    public var completion: URL? { chosen ?? items.first }
}
