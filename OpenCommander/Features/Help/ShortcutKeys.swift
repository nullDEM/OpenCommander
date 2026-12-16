import SwiftUI

/// Skróty narysowane jak klawisze, np. [⌥][⌘][←]; kilka skrótów jednej czynności rozdziela ukośnik.
struct ShortcutKeys: View {
    let item: ShortcutItem

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(item.combos.enumerated()), id: \.offset) { index, combo in
                if index > 0 { Text("/").font(.caption).foregroundStyle(.tertiary) }
                HStack(spacing: 3) {
                    ForEach(ShortcutItem.keys(combo), id: \.self) { KeyCap(label: $0) }
                }
            }
        }
        .fixedSize()
    }
}

private struct KeyCap: View {
    let label: String
    @Environment(\.theme) private var theme

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, label.count > 1 ? 7 : 4)
            .frame(minWidth: 24, minHeight: 22)
            .background {
                // Krawędź pod spodem daje wrażenie wypukłego klawisza także w ciemnych motywach.
                RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.22)).offset(y: 1.5)
                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .windowBackgroundColor))
                RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.07))
                RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.18))
            }
    }
}
