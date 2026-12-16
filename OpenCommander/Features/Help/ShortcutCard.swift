import SwiftUI

/// Karta jednej grupy skrótów: opis po lewej, klawisze po prawej.
struct ShortcutCard: View {
    let group: ShortcutGroup
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: group.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 26, height: 26)
                    .background(theme.accent.opacity(0.16), in: .rect(cornerRadius: 7))
                    .accessibilityHidden(true)
                Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            .padding(.bottom, 8)
            ForEach(group.items) { item in
                if item.id != group.items.first?.id { Divider().opacity(0.6) }
                HStack(spacing: 14) {
                    Text(item.text).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    ShortcutKeys(item: item)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.text): \(item.spoken)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardColor, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)) }
    }

    private var cardColor: Color { Color(nsColor: .controlBackgroundColor) }
}
