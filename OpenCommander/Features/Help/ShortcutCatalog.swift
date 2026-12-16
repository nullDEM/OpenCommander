import Foundation

/// Jedna czynność i skróty, które ją wywołują.
struct ShortcutItem: Identifiable {
    /// Każdy element to osobny skrót: modyfikatory (⌃⌥⇧⌘) i klawisz, np. „⌥⌘←”, „F5”, „Spacja”.
    let combos: [String]
    let text: String
    var id: String { combos.joined(separator: "|") + text }

    private static let modifierNames: [Character: String] = ["⌘": "Command cmd", "⌥": "Option alt", "⇧": "Shift", "⌃": "Control ctrl"]
    private static let keyNames = ["⌫": "Backspace", "←": "strzałka w lewo", "→": "strzałka w prawo", "↑": "strzałka w górę", "↓": "strzałka w dół"]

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
        }.joined(separator: " lub ")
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
        ShortcutGroup("Nawigacja", "arrow.up.arrow.down", [
            (["Tab", "⌘`"], "Przełącz aktywny panel"),
            (["Enter", "⌘↓"], "Otwórz zaznaczone"),
            (["⌘↑"], "Folder nadrzędny"),
            (["⌘[", "⌘]"], "Wstecz / dalej"),
            (["⌘L"], "Wpisz ścieżkę"),
            (["⇧⌘O"], "Wybierz folder"),
            (["⌘D"], "Dodaj do ulubionych lub usuń z nich"),
            (["⌘R"], "Odśwież"),
        ]),
        ShortcutGroup("Pliki i foldery", "folder", [
            (["F2"], "Zmień nazwę"),
            (["F4"], "Edytuj w edytorze tekstu"),
            (["F5"], "Kopiuj do drugiego panelu"),
            (["F6"], "Przenieś do drugiego panelu"),
            (["F7", "⇧⌘N"], "Nowy folder"),
            (["F8", "⌘⌫"], "Przenieś do Kosza (na serwerze: usuń po potwierdzeniu)"),
            (["⌥⌘R"], "Pokaż w Finderze"),
            (["⌥⌘T"], "Otwórz Terminal w folderze"),
            (["⌘E"], "Wysuń wolumin aktywnego panelu"),
        ]),
        ShortcutGroup("Widok i podgląd", "eye", [
            (["Spacja"], "Szybki podgląd"),
            (["F3"], "Panel podglądu na żywo"),
            (["⌘I"], "Panel informacji"),
            (["⌘1", "⌘2"], "Lista / ikony"),
            (["⌥⌘←", "⌥⌘→"], "Ukryj lub pokaż lewy / prawy panel"),
            (["⇧⌘."], "Pokaż lub ukryj pliki ukryte"),
        ]),
        ShortcutGroup("Szukanie i narzędzia", "magnifyingglass", [
            (["⌘F"], "Szukaj w folderze i podfolderach (Esc zamyka)"),
            (["⌘K"], "Paleta poleceń"),
            (["⇧⌘R"], "Zmień nazwy zaznaczonych"),
            (["⇧⌘K"], "Porównaj i synchronizuj foldery"),
            (["⌥⌘U"], "Mapa zajętości dysku"),
            (["⌘Y"], "Historia operacji"),
            (["⌥⌘K"], "Menedżer połączeń"),
        ]),
        ShortcutGroup("Schowek", "doc.on.clipboard", [
            (["⌘C", "⌥C"], "Kopiuj zaznaczone pliki"),
            (["⌘V", "⌥V"], "Wklej pliki do aktywnego panelu"),
            (["⌥⌘C"], "Kopiuj ścieżkę"),
            (["⌘A"], "Zaznacz wszystko"),
        ]),
        ShortcutGroup("Karty i przestrzenie", "square.on.square", [
            (["⌘T"], "Nowa karta"),
            (["⌘W"], "Zamknij kartę (ostatnia zamyka okno)"),
            (["⇧⌘[", "⇧⌘]"], "Poprzednia / następna karta"),
            (["⌥⌘S"], "Zapisz przestrzeń roboczą"),
        ]),
        ShortcutGroup("Mysz", "computermouse", [
            (["Przeciągnij"], "Przenieś na drugi panel (na inny wolumin: kopiuj)"),
            (["⌥Przeciągnij"], "Zawsze kopiuj"),
            (["Dwuklik"], "Na separatorze: panele po równo"),
            (["Prawy klik"], "Menu kontekstowe; na nagłówku listy: wybór kolumn"),
        ]),
        ShortcutGroup("Pomoc", "questionmark.circle", [
            (["⇧⌘/"], "To okno"),
        ]),
    ]
}
