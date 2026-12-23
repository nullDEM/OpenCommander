import OpenCommanderCore
import Foundation

/// Jedna czynność i skróty, które ją wywołują.
struct ShortcutItem: Identifiable {
    /// Każdy element to osobny skrót: modyfikatory (⌃⌥⇧⌘) i klawisz, np. „⌥⌘←”, „F5”, „Spacja”.
    let combos: [String]
    let text: String
    var id: String { combos.joined(separator: "|") + text }

    private static let modifierNames: [Character: String] = ["⌘": "Command cmd", "⌥": "Option alt", "⇧": "Shift", "⌃": "Control ctrl"]
    private static let keyNames = ["⌫": "Backspace", "←": tr("strzałka w lewo"), "→": tr("strzałka w prawo"), "↑": tr("strzałka w górę"), "↓": tr("strzałka w dół")]

    /// „⌥⌘←” → [„⌥”, „⌘”, „←”]; nazwy wieloliterowe („F5”, „Spacja”) zostają w całości.
    static func keys(_ combo: String) -> [String] {
        let modifiers = combo.prefix { modifierNames[$0] != nil }
        let key = String(combo.dropFirst(modifiers.count))
        return modifiers.map(String.init) + (key.isEmpty ? [] : [key])
    }

    /// Skróty słownie — dla VoiceOver.
    var spoken: String {
        combos.map { combo in
            Self.keys(combo).map { key in
                key.first.flatMap { Self.modifierNames[$0] }?.components(separatedBy: " ").first ?? Self.keyNames[key] ?? key
            }.joined(separator: " ")
        }.joined(separator: tr(" lub "))
    }

    /// Wszystkie słowa zapytania muszą wystąpić w opisie, skrócie albo nazwach klawiszy („cmd”, „shift”).
    func matches(_ query: String, in group: String) -> Bool {
        let names = combos.joined().compactMap { Self.modifierNames[$0] }.joined(separator: " ")
        let haystack = Self.folded("\(group) \(text) \(combos.joined(separator: " ")) \(spoken) \(names)")
        return Self.folded(query).split(separator: " ").allSatisfy { haystack.contains($0) }
    }

    /// Bez wielkości liter i polskich znaków („ł” nie jest literą z akcentem, więc osobno).
    private static func folded(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "ł", with: "l")
    }
}

struct ShortcutGroup: Identifiable {
    let title: String
    let symbol: String
    let items: [ShortcutItem]
    var id: String { title }

    private init(_ title: String, _ symbol: String, _ rows: [([String], String)]) {
        self.init(title: title, symbol: symbol, items: rows.map { ShortcutItem(combos: $0.0, text: $0.1) })
    }

    private init(title: String, symbol: String, items: [ShortcutItem]) {
        self.title = title; self.symbol = symbol; self.items = items
    }

    /// Grupa ograniczona do pasujących pozycji; `nil`, gdy nic nie pasuje.
    func filtered(_ query: String) -> ShortcutGroup? {
        let hits = items.filter { $0.matches(query, in: title) }
        return hits.isEmpty ? nil : ShortcutGroup(title: title, symbol: symbol, items: hits)
    }

    /// Lista odpowiada menu (`AppCommands`) i obsłudze klawiszy w panelach.
    static let all: [ShortcutGroup] = [
        ShortcutGroup(tr("Nawigacja"), "arrow.up.arrow.down", [
            (["Tab", "⌘`"], tr("Przełącz aktywny panel")),
            (["Enter", "⌘↓"], tr("Otwórz zaznaczone")),
            (["⌘↑"], tr("Folder nadrzędny")),
            (["⌘[", "⌘]"], tr("Wstecz / dalej")),
            (["⌘L"], tr("Wpisz ścieżkę")),
            (["⇧⌘O"], tr("Wybierz folder")),
            (["⌘D"], tr("Dodaj do ulubionych lub usuń z nich")),
            (["⌘R"], tr("Odśwież")),
        ]),
        ShortcutGroup(tr("Pliki i foldery"), "folder", [
            (["F2"], tr("Zmień nazwę")),
            (["F4"], tr("Edytuj w edytorze tekstu")),
            (["F5"], tr("Kopiuj do drugiego panelu")),
            (["F6"], tr("Przenieś do drugiego panelu")),
            (["F7", "⇧⌘N"], tr("Nowy folder")),
            (["F8", "⌘⌫"], tr("Przenieś do Kosza (na serwerze: usuń po potwierdzeniu)")),
            (["⌘Z"], tr("Cofnij zmianę nazwy lub przeniesienie")),
            (["⌥⌘R"], tr("Pokaż w Finderze")),
            (["⌥⌘T"], tr("Otwórz Terminal w folderze")),
            (["⌘E"], tr("Wysuń wolumin aktywnego panelu")),
        ]),
        ShortcutGroup(tr("Widok i podgląd"), "eye", [
            ([tr("Spacja")], tr("Szybki podgląd")),
            (["F3"], tr("Panel podglądu na żywo")),
            (["⌘I"], tr("Panel informacji")),
            (["⌘1", "⌘2"], tr("Lista / ikony")),
            (["⌥⌘←", "⌥⌘→"], tr("Ukryj lub pokaż lewy / prawy panel")),
            (["⇧⌘."], tr("Pokaż lub ukryj pliki ukryte")),
        ]),
        ShortcutGroup(tr("Szukanie i narzędzia"), "magnifyingglass", [
            (["⌘F"], tr("Szukaj w folderze i podfolderach (Esc zamyka)")),
            (["⌘K"], tr("Paleta poleceń")),
            (["⇧⌘R"], tr("Zmień nazwy zaznaczonych")),
            (["⇧⌘K"], tr("Porównaj i synchronizuj foldery")),
            (["⌥⌘U"], tr("Mapa zajętości dysku")),
            (["⌘Y"], tr("Historia operacji")),
            (["⌥⌘K"], tr("Menedżer połączeń")),
        ]),
        ShortcutGroup(tr("Schowek"), "doc.on.clipboard", [
            (["⌘C", "⌥C"], tr("Kopiuj zaznaczone pliki")),
            (["⌘V", "⌥V"], tr("Wklej pliki do aktywnego panelu")),
            (["⌥⌘C"], tr("Kopiuj ścieżkę")),
            (["⌘A"], tr("Zaznacz wszystko")),
            (["⇧⌘A"], tr("Zaznacz według wzorca")),
            (["⇧⌘I"], tr("Odwróć zaznaczenie")),
        ]),
        ShortcutGroup(tr("Karty i przestrzenie"), "square.on.square", [
            (["⌘T"], tr("Nowa karta")),
            (["⌘W"], tr("Zamknij kartę (ostatnia zamyka okno)")),
            (["⇧⌘[", "⇧⌘]"], tr("Poprzednia / następna karta")),
            (["⌥⌘S"], tr("Zapisz przestrzeń roboczą")),
        ]),
        ShortcutGroup(tr("Mysz"), "computermouse", [
            ([tr("Przeciągnij")], tr("Przenieś na drugi panel (na inny wolumin: kopiuj)")),
            ([tr("⌥Przeciągnij")], tr("Zawsze kopiuj")),
            ([tr("Do Findera")], tr("Przeciągnij plik z serwera, żeby go pobrać")),
            ([tr("Dwuklik")], tr("Na separatorze: panele po równo")),
            ([tr("Prawy klik")], tr("Menu kontekstowe; na nagłówku listy: wybór kolumn")),
        ]),
        ShortcutGroup(tr("Pomoc"), "questionmark.circle", [
            (["⇧⌘/"], tr("To okno")),
        ]),
    ]
}
