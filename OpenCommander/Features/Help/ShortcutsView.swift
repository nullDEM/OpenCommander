import SwiftUI

/// Okno „Skróty klawiszowe” (menu Pomoc): karty z grupami skrótów i wyszukiwarka, w kolorach motywu aplikacji.
struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var query = ""
    @FocusState private var searching: Bool

    private var groups: [ShortcutGroup] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? ShortcutGroup.all : ShortcutGroup.all.compactMap { $0.filtered(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { geo in
                ScrollView {
                    if groups.isEmpty {
                        ContentUnavailableView.search(text: query).frame(maxWidth: .infinity, minHeight: geo.size.height)
                    } else {
                        columns(geo.size.width < 700 ? 1 : geo.size.width < 1150 ? 2 : 3).padding(18)
                    }
                }
            }
            .panelBackground()
            Divider()
            Label("Na MacBooku klawisze F1–F12 działają z wciśniętym fn, chyba że w ustawieniach klawiatury włączysz używanie ich jako standardowych.",
                  systemImage: "lightbulb")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .barBackground()
        }
        .frame(minWidth: 480, minHeight: 420)
        .onAppear { searching = true }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Skróty klawiszowe").font(.title2.bold())
                Text(AppVersion.menuTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Szukaj, np. kopiuj lub F5", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .onKeyPress(.escape) {
                        if query.isEmpty { dismiss() } else { query = "" }
                        return .handled
                    }
                if !query.isEmpty {
                    Button("Wyczyść", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: 240)
            .background(.primary.opacity(0.07), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(searching ? theme.accent.opacity(0.7) : .primary.opacity(0.12)) }
        }
        .padding(.horizontal, 18).padding(.top, 2).padding(.bottom, 14)
        .barBackground()
    }

    private func columns(_ count: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(split(groups, into: count).enumerated()), id: \.offset) { _, column in
                VStack(spacing: 14) { ForEach(column) { ShortcutCard(group: $0) } }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// Kolejne karty trafiają do najkrótszej kolumny (wysokość szacowana liczbą wierszy).
    private func split(_ groups: [ShortcutGroup], into count: Int) -> [[ShortcutGroup]] {
        var result = [[ShortcutGroup]](repeating: [], count: count), heights = [Int](repeating: 0, count: count)
        for g in groups {
            let i = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            result[i].append(g); heights[i] += g.items.count + 2
        }
        return result
    }
}
