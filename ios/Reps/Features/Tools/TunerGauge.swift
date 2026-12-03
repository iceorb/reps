import SwiftUI

/// The tuner's arc: ticks from 50 cents flat to 50 sharp, and a bead that glides to where the
/// string is. Ticks near the bead light up; the centre blooms when the string is in tune.
struct TunerGauge: View {
    /// Cents from the target string; nil while nothing is heard.
    var cents: Double?
    var isInTune: Bool

    @State private var motion = TunerMotion()

    var body: some View {
        TimelineView(.animation) { timeline in
            let frame = motion.advance(to: timeline.date, cents: cents, isInTune: isInTune, level: 0)
            Canvas { context, size in
                TunerGaugeRenderer.paint(&context, size: size, frame: frame)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A band of wave strands that drifts left while the string is flat, right while it is sharp,
/// and stands still as one bright line when it is in tune.
struct TunerStrobe: View {
    var cents: Double?
    var isInTune: Bool
    var level: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = TunerMotion()

    var body: some View {
        TimelineView(.animation) { timeline in
            let frame = motion.advance(to: timeline.date, cents: cents, isInTune: isInTune, level: level, drifts: !reduceMotion)
            Canvas { context, size in
                TunerStrobeRenderer.paint(&context, size: size, frame: frame)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Per-frame easing shared by the gauge and the strobe, so neither ever steps.
final class TunerMotion {
    struct Frame {
        /// Displayed cents, sprung toward the reading.
        var value = 0.0
        var velocity = 0.0
        /// 0 with nothing heard, 1 while a string rings.
        var activity = 0.0
        /// 0...1 as the string settles in tune.
        var lock = 0.0
        var level = 0.0
        var phase = 0.0
    }

    private static let stiffness = 170.0
    private static let damping = 2 * 170.0.squareRoot() * 0.82
    private static let driftPerCent = 0.3

    private var frame = Frame()
    private var last: Date?

    func advance(to date: Date, cents: Double?, isInTune: Bool, level: Double, drifts: Bool = true) -> Frame {
        let elapsed = min(0.1, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        let target = cents.map { min(50, max(-50, $0)) }
        var remaining = elapsed
        while remaining > 0 {
            let dt = min(remaining, 1.0 / 240)
            remaining -= dt
            if let target {
                frame.velocity += (Self.stiffness * (target - frame.value) - Self.damping * frame.velocity) * dt
            } else {
                frame.velocity *= exp(-dt * 9)
            }
            frame.value += frame.velocity * dt
        }
        let hearing = cents != nil
        frame.activity += ((hearing ? 1 : 0) - frame.activity) * (1 - exp(-elapsed * 7))
        frame.lock += ((hearing && isInTune ? 1 : 0) - frame.lock) * (1 - exp(-elapsed * 9))
        frame.level += ((hearing ? level : 0) - frame.level) * (1 - exp(-elapsed * 6))
        if drifts { frame.phase += elapsed * frame.value * Self.driftPerCent * frame.activity }
        return frame
    }
}

struct TunerGaugeGeometry {
    private static let sweep = 55.0 * .pi / 180
    /// Room around the arc so the bead's glow fades out before the canvas edge.
    private static let inset: CGFloat = 34
    private static let top: CGFloat = 46

    let center: CGPoint
    let radius: CGFloat

    init(size: CGSize) {
        radius = max(40, (size.width / 2 - Self.inset) / CGFloat(sin(Self.sweep)))
        center = CGPoint(x: size.width / 2, y: Self.top + radius)
    }

    func point(_ cents: Double, inset: CGFloat = 0) -> CGPoint {
        let angle = -Double.pi / 2 + cents / 50 * Self.sweep
        let reach = Double(radius - inset)
        return CGPoint(x: center.x + reach * cos(angle), y: center.y + reach * sin(angle))
    }

    func arc(from start: Double, to end: Double, inset: CGFloat = 0) -> Path {
        var path = Path()
        let steps = max(2, Int(abs(end - start) / 1.5))
        for step in 0...steps {
            let point = point(start + (end - start) * Double(step) / Double(steps), inset: inset)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// Height the arc occupies for a given width, down to its two ends.
    static func height(width: CGFloat) -> CGFloat {
        let radius = max(40, (width / 2 - inset) / CGFloat(sin(sweep)))
        return top + radius * CGFloat(1 - cos(sweep)) + 40
    }

    /// Where content under the arc's crown can start without touching the ticks.
    static let crownClearance: CGFloat = top + 34
}

enum TunerGaugeRenderer {
    private static let line = Theme.Wave.line

    static func paint(_ context: inout GraphicsContext, size: CGSize, frame: TunerMotion.Frame) {
        let geometry = TunerGaugeGeometry(size: size)
        let round = StrokeStyle(lineWidth: 1, lineCap: .round)

        context.stroke(geometry.arc(from: -50, to: 50), with: .color(line.opacity(0.14)), style: round)

        for step in -10...10 {
            let cents = Double(step) * 5
            let isMajor = step % 5 == 0
            let length: CGFloat = step == 0 ? 22 : isMajor ? 14 : 8
            let near = exp(-pow((cents - frame.value) / 7, 2)) * frame.activity
            var opacity = min(1, (isMajor ? 0.42 : 0.24) + 0.8 * near)
            if abs(cents) <= 5 { opacity = max(opacity, frame.lock) }
            var tick = Path()
            tick.move(to: geometry.point(cents, inset: 7))
            tick.addLine(to: geometry.point(cents, inset: 7 + length))
            context.stroke(tick, with: .color(line.opacity(opacity)),
                           style: StrokeStyle(lineWidth: step == 0 ? 2.5 : 1.5, lineCap: .round))
        }

        // The mark above the crown that the bead is aiming for.
        let tip = geometry.point(0, inset: -5), base = geometry.point(0, inset: -14)
        var notch = Path()
        notch.move(to: tip)
        notch.addLine(to: CGPoint(x: base.x - 5, y: base.y))
        notch.addLine(to: CGPoint(x: base.x + 5, y: base.y))
        notch.closeSubpath()
        context.fill(notch, with: .color(line.opacity(0.4 + 0.6 * frame.lock)))

        for (cents, glyph) in [(-50.0, "♭"), (50.0, "♯")] {
            let label = Text(glyph).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.muted)
            context.draw(label, at: geometry.point(cents, inset: 38))
        }

        if frame.lock > 0.01 {
            let centre = geometry.arc(from: -5, to: 5)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 9))
                glow.stroke(centre, with: .color(line.opacity(0.8 * frame.lock)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            }
            context.stroke(centre, with: .color(line.opacity(frame.lock)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }

        // A short tail behind the bead while it moves.
        let trail = min(14, max(-14, frame.velocity * 0.05))
        if abs(trail) > 0.4 {
            context.stroke(geometry.arc(from: frame.value - trail, to: frame.value),
                           with: .color(line.opacity(0.45 * frame.activity)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }

        let bead = geometry.point(frame.value)
        let glowRadius = 9 + 6 * frame.lock
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: 8 + 10 * frame.lock))
            glow.opacity = (0.45 + 0.45 * frame.lock) * frame.activity
            glow.fill(circle(at: bead, radius: glowRadius), with: .color(line))
        }
        context.fill(circle(at: bead, radius: 6), with: .color(line.opacity(0.3 + 0.7 * frame.activity)))
    }

    private static func circle(at point: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
    }
}

enum TunerStrobeRenderer {
    private struct Strand {
        let cycles: Double
        let parallax: Double
        let scale: Double
        let opacity: Double
        let width: CGFloat
    }

    private static let strands = [
        Strand(cycles: 3.1, parallax: 0.45, scale: 0.55, opacity: 0.2, width: 1),
        Strand(cycles: 2.2, parallax: 0.7, scale: 0.8, opacity: 0.4, width: 1.25),
        Strand(cycles: 1.4, parallax: 1, scale: 1, opacity: 1, width: 2),
    ]

    static func paint(_ context: inout GraphicsContext, size: CGSize, frame: TunerMotion.Frame) {
        let width = Double(size.width), height = Double(size.height)
        guard width > 4, height > 4 else { return }
        // Strands spread while the string is off and fold into one line as it locks.
        let spread = 0.1 + frame.activity * (0.5 + 0.4 * frame.level) * (1 - 0.85 * frame.lock)
        let reach = height * 0.42 * spread
        let line = Theme.Wave.line
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: line.opacity(0), location: 0), .init(color: line, location: 0.18),
                .init(color: line, location: 0.82), .init(color: line.opacity(0), location: 1),
            ]),
            startPoint: .zero, endPoint: CGPoint(x: width, y: 0))

        func path(_ strand: Strand) -> Path {
            var path = Path()
            let steps = max(24, Int(width / 2))
            for step in 0...steps {
                let u = Double(step) / Double(steps)
                let taper = pow(sin(.pi * u), 2)
                let wave = sin(2 * .pi * strand.cycles * u - frame.phase * strand.parallax)
                let point = CGPoint(x: u * width, y: height / 2 + reach * strand.scale * taper * wave)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }

        guard let lead = strands.last else { return }
        let leadPath = path(lead)
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: 6 + 6 * frame.lock))
            glow.opacity = 0.2 + 0.5 * frame.lock
            glow.stroke(leadPath, with: shading, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        let dim = 0.35 + 0.65 * frame.activity
        for strand in strands.dropLast() {
            context.opacity = strand.opacity * dim * (1 - frame.lock)
            context.stroke(path(strand), with: shading, style: StrokeStyle(lineWidth: strand.width, lineCap: .round, lineJoin: .round))
        }
        context.opacity = dim
        context.stroke(leadPath, with: shading, style: StrokeStyle(lineWidth: lead.width, lineCap: .round, lineJoin: .round))
    }
}
