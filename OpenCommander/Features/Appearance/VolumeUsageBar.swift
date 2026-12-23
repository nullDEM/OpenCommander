import SwiftUI
import OpenCommanderCore

/// Pasek zajętości woluminu z podpisem wolnego miejsca (pomarańczowy poniżej 10% wolnego, czerwony poniżej 5%).
struct VolumeUsageBar: View {
    let usage: VolumeUsage
    @Environment(\.theme) private var theme

    private var color: Color {
        switch usage.level {
        case .normal: return theme.accent
        case .low: return .orange
        case .critical: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(color).frame(width: max(4, geo.size.width * usage.usedFraction))
                }
            }
            .frame(height: 4)
            Text((usage.level == .normal ? "" : tr("Mało miejsca: ")) + tr("\(ProgressFormat.bytes(usage.free)) wolne"))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zajęte \(Int(usage.usedFraction * 100)) procent, wolne \(ProgressFormat.bytes(usage.free)) z \(ProgressFormat.bytes(usage.total))")
    }
}
