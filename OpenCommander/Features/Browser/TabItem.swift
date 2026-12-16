import SwiftUI

struct TabItem: View {
    let title: String
    let path: String
    /// Kolor serwera dla kart zdalnych (nazwa serwera jest w tytule karty).
    var serverColor: Color?
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hovering = false
    @Environment(\.theme) private var theme
    @Environment(\.glass) private var glass

    /// Na szkle zaznaczona karta to kapsuła w kolorze akcentu motywu; bez szkła — szary prostokąt jak dotąd.
    @ViewBuilder private var background: some View {
        if glass {
            Capsule().fill(isSelected ? theme.accent.opacity(0.30) : (hovering ? Color.primary.opacity(0.08) : .clear))
                .overlay { if isSelected { Capsule().strokeBorder(theme.accent.opacity(0.55), lineWidth: 0.75) } }
        } else {
            RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.primary.opacity(0.14) : (hovering ? Color.primary.opacity(0.07) : .clear))
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let serverColor { Circle().fill(serverColor).frame(width: 7, height: 7).accessibilityHidden(true) }
            Button(action: select) {
                Text(title.isEmpty ? "/" : title).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 140, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Karta \(title)")
            .accessibilityValue(isSelected ? "aktywna" : "")
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                .buttonStyle(.borderless)
                .opacity(hovering || isSelected ? 1 : 0)
                .help("Zamknij kartę (⌘W)").accessibilityLabel("Zamknij kartę \(title)")
        }
        .font(.callout.weight(isSelected ? .semibold : .regular))
        .foregroundStyle(isSelected ? .primary : .secondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(background)
        .onHover { hovering = $0 }
        .help(path)
    }
}
