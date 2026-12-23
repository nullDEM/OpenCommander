import SwiftUI
import OpenCommanderCore

extension ServerColor {
    var style: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        }
    }
}

/// Wybór koloru połączenia: kropki z podpisem wybranego koloru (kolor nigdy nie jest jedyną informacją).
struct ServerColorPicker: View {
    let profile: ConnectionProfile
    @Binding var colorName: String?

    var body: some View {
        LabeledContent("Kolor") {
            HStack(spacing: 7) {
                Text(profile.color.title + (colorName == nil ? tr(" (automatyczny)") : "")).foregroundStyle(.secondary)
                ForEach(ServerColor.allCases) { c in
                    Button { colorName = c.rawValue } label: {
                        Circle().fill(c.style).frame(width: 15, height: 15)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(profile.color == c ? 0.9 : 0.15), lineWidth: profile.color == c ? 2 : 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(c.title)
                    .accessibilityLabel(c.title)
                    .accessibilityAddTraits(profile.color == c ? .isSelected : [])
                }
            }
        }
    }
}

/// Plakietka serwera w nagłówku panelu: kolor, symbol i nazwa połączenia.
struct ServerBadge: View {
    let profile: ConnectionProfile

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(profile.color.style).frame(width: 8, height: 8)
            Text(profile.proto.rawValue.uppercased()).font(.caption2.weight(.bold))
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(Capsule().fill(profile.color.style.opacity(0.22)))
        .overlay(Capsule().strokeBorder(profile.color.style.opacity(0.7), lineWidth: 1))
        .fixedSize()
        .help("\(profile.name) — \(profile.displayAddress)")
        .accessibilityLabel("Serwer \(profile.name)")
    }
}
