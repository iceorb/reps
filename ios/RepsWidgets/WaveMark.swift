import SwiftUI

/// The app's wave held still: three strands of one line, pinched to a point at both ends.
struct WaveMark: View {
    private struct Strand: Identifiable {
        let id: Int
        let cycles: Double
        let scale: Double
        let phase: Double
        let opacity: Double
        let width: CGFloat
    }

    private static let strands = [
        Strand(id: 0, cycles: 2.3, scale: 0.45, phase: 2.4, opacity: 0.35, width: 1),
        Strand(id: 1, cycles: 1.7, scale: 0.7, phase: 1.1, opacity: 0.6, width: 1),
        Strand(id: 2, cycles: 1.15, scale: 1, phase: 0, opacity: 1, width: 1.5),
    ]

    var body: some View {
        ZStack {
            ForEach(Self.strands) { strand in
                WaveStrand(cycles: strand.cycles, scale: strand.scale, phase: strand.phase)
                    .stroke(Theme.Wave.line.opacity(strand.opacity),
                            style: StrokeStyle(lineWidth: strand.width, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct WaveStrand: Shape {
    let cycles: Double
    let scale: Double
    let phase: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = max(16, Int(rect.width))
        let reach = Double(rect.height) * 0.46 * scale
        for step in 0...steps {
            let u = Double(step) / Double(steps)
            let taper = pow(sin(.pi * u), 2)
            let wave = sin(2 * .pi * cycles * u + phase) * 0.76 + sin(2 * .pi * cycles * 1.9 * u - phase * 1.3) * 0.24
            let point = CGPoint(x: rect.minX + u * rect.width, y: rect.midY + reach * taper * wave)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
