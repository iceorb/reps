import SwiftUI

/// The app's living graphic: a few thin strands of one smooth wave that flow with practice time,
/// settle to a calm line when paused, and swell with the guitar during playback.
struct FlowWave: View {
    var isActive: Bool
    /// Wave time in seconds at a given instant, e.g. `{ clock.elapsed(at: $0) }`. Frozen time holds the wave.
    var seconds: (Date) -> Double
    /// Optional energy 0...1 across the width, left to right (TabPlayer.levels).
    var bands: ((Date) -> [Float])?
    /// Optional 0...1 progress: the wave is bright up to it and a bead rides the line there.
    var progress: ((Date) -> Double?)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = Motion()
    @State private var settled = true

    init(
        isActive: Bool,
        seconds: @escaping (Date) -> Double,
        bands: ((Date) -> [Float])? = nil,
        progress: ((Date) -> Double?)? = nil
    ) {
        self.isActive = isActive
        self.seconds = seconds
        self.bands = bands
        self.progress = progress
    }

    /// Fixed frame at a given time (idle cards, previews).
    init(seconds: Double) {
        self.init(isActive: false, seconds: { _ in seconds })
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || (!isActive && settled))) { timeline in
            let frame = motion.advance(
                to: timeline.date,
                active: isActive && !reduceMotion,
                time: reduceMotion ? 0 : seconds(timeline.date),
                bands: reduceMotion ? nil : bands?(timeline.date),
                progress: progress?(timeline.date)
            )
            Canvas { context, size in
                FlowWaveRenderer.paint(&context, size: size, frame: frame)
            }
        }
        .task(id: isActive) {
            if isActive {
                settled = false
            } else {
                // Keep drawing long enough for the wave to ease down before the timeline pauses.
                try? await Task.sleep(for: .seconds(Theme.Wave.settleSeconds))
                if !Task.isCancelled { settled = true }
            }
        }
        .accessibilityHidden(true)
    }

    struct Frame {
        var time: Double = 0
        var amplitude: Double = Theme.Wave.restAmplitude
        var bands: [Double] = []
        /// How much the bands shape the wave, eased so playback starting or stopping never steps.
        var bandMix: Double = 0
        var progress: Double?
    }

    /// Eases amplitude and band energy between frames so nothing in the wave ever steps.
    final class Motion {
        private var frame = Frame()
        private var last: Date?

        func advance(to date: Date, active: Bool, time: Double, bands: [Float]?, progress: Double?) -> Frame {
            let dt = min(0.1, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
            last = date
            let ease = 1 - exp(-dt * Theme.Wave.easeRate)
            var target = active ? 1 : Theme.Wave.restAmplitude
            if active, let bands, !bands.isEmpty {
                if frame.bands.count != bands.count { frame.bands = [Double](repeating: 0, count: bands.count) }
                var total = 0.0
                for index in bands.indices {
                    let level = min(1, max(0, (Double(bands[index]) - Theme.Wave.bandFloor) / (1 - Theme.Wave.bandFloor)))
                    frame.bands[index] += (level - frame.bands[index]) * ease
                    total += frame.bands[index]
                }
                target = Theme.Wave.restAmplitude + (1 - Theme.Wave.restAmplitude) * min(1, total / Double(bands.count) * 1.6)
                frame.bandMix += (1 - frame.bandMix) * ease
            } else if !frame.bands.isEmpty {
                frame.bandMix *= 1 - ease
                if frame.bandMix < 0.002 {
                    frame.bands = []
                    frame.bandMix = 0
                }
            }
            frame.amplitude += (target - frame.amplitude) * ease
            frame.time = time
            frame.progress = progress.map { min(1, max(0, $0)) }
            return frame
        }
    }
}

enum FlowWaveRenderer {
    private struct Strand {
        let cycles: Double
        let speed: Double
        let scale: Double
        let opacity: Double
        let width: CGFloat
        let offset: Double
    }

    private static let strands = [
        Strand(cycles: 0.8, speed: 0.31, scale: 0.85, opacity: 0.14, width: 1, offset: 4.1),
        Strand(cycles: 2.3, speed: 0.74, scale: 0.40, opacity: 0.26, width: 1, offset: 2.4),
        Strand(cycles: 1.7, speed: -0.42, scale: 0.64, opacity: 0.46, width: 1.25, offset: 1.1),
        Strand(cycles: 1.15, speed: 0.58, scale: 1.0, opacity: 1.0, width: 2, offset: 0),
    ]

    static func paint(_ context: inout GraphicsContext, size: CGSize, frame: FlowWave.Frame) {
        let width = Double(size.width), height = Double(size.height)
        guard width > 4, height > 4 else { return }
        let reach = height * 0.42 * frame.amplitude
        let fade = Gradient(stops: [
            .init(color: Theme.Wave.line.opacity(0), location: 0),
            .init(color: Theme.Wave.line, location: 0.16),
            .init(color: Theme.Wave.line, location: 0.84),
            .init(color: Theme.Wave.line.opacity(0), location: 1),
        ])
        let shading = GraphicsContext.Shading.linearGradient(
            fade, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: width, y: 0))

        func level(of strand: Strand, at u: Double) -> Double {
            let taper = pow(sin(.pi * u), 2)
            let energy = frame.bands.isEmpty ? 1 : 1 + frame.bandMix * (0.7 * band(frame.bands, at: u) - 0.7)
            let phase = strand.offset + frame.time * strand.speed * 2
            let wave = sin(2 * .pi * strand.cycles * u + phase) * 0.76
                + sin(2 * .pi * strand.cycles * 1.9 * u - phase * 1.3) * 0.24
            return height / 2 + reach * strand.scale * taper * energy * wave
        }

        func path(_ strand: Strand) -> Path {
            var path = Path()
            let steps = max(24, Int(width / 2))
            for step in 0...steps {
                let u = Double(step) / Double(steps)
                let point = CGPoint(x: u * width, y: level(of: strand, at: u))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }

        guard let lead = strands.last else { return }
        let leadPath = path(lead)
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: Theme.Wave.glowRadius))
            glow.opacity = 0.22 * frame.amplitude
            glow.stroke(leadPath, with: shading, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        for strand in strands.dropLast() {
            context.opacity = strand.opacity
            context.stroke(path(strand), with: shading, style: StrokeStyle(lineWidth: strand.width, lineCap: .round, lineJoin: .round))
        }
        let leadStyle = StrokeStyle(lineWidth: lead.width, lineCap: .round, lineJoin: .round)
        guard let progress = frame.progress else {
            context.opacity = 1
            context.stroke(leadPath, with: shading, style: leadStyle)
            return
        }
        context.opacity = 0.3
        context.stroke(leadPath, with: shading, style: leadStyle)
        context.opacity = 1
        context.drawLayer { done in
            done.clip(to: Path(CGRect(x: 0, y: 0, width: width * progress, height: height)))
            done.stroke(leadPath, with: shading, style: leadStyle)
        }
        let u = min(0.98, max(0.02, progress))
        let bead = CGPoint(x: u * width, y: level(of: lead, at: u))
        let radius = Theme.Wave.beadRadius
        context.fill(
            Path(ellipseIn: CGRect(x: bead.x - radius, y: bead.y - radius, width: radius * 2, height: radius * 2)),
            with: .color(Theme.Wave.line))
    }

    private static func band(_ bands: [Double], at u: Double) -> Double {
        let position = u * Double(bands.count - 1)
        let low = Int(position)
        let high = min(bands.count - 1, low + 1)
        let mix = position - Double(low)
        let smooth = mix * mix * (3 - 2 * mix)
        return bands[low] + (bands[high] - bands[low]) * smooth
    }
}
