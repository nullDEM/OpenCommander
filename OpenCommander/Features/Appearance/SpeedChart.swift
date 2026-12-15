import SwiftUI
import OpenCommanderCore

/// Wykres ostatnich próbek prędkości zadania (najnowsza po prawej; szczyt = najwyższa próbka).
struct SpeedChart: View {
    let samples: [Double]
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            guard samples.count > 1, let top = samples.max(), top > 0 else { return }
            let step = size.width / CGFloat(OperationCenter.Job.maxSpeedSamples - 1)
            let startX = size.width - step * CGFloat(samples.count - 1)
            let points = samples.enumerated().map { i, v in
                CGPoint(x: startX + step * CGFloat(i), y: 1 + (size.height - 2) * (1 - CGFloat(v / top)))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: startX, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [theme.accent.opacity(0.45), theme.accent.opacity(0.05)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)   // prędkość jest obok jako tekst
    }
}
