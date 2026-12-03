import SwiftUI

/// The launch animation as a pure function of time: string in, pluck, ring down, wordmark, curtain open.
enum LaunchScore {
    enum Stage: Equatable { case opening, ringing, lifting, done }

    static let letters = ["R", "E", "P", "S"]

    // MARK: Timing, in seconds from the first frame
    static let lead = 0.1
    static let drawIn = 0.3
    static let pullStart = 0.3
    static let pluck = 0.48
    static let lettersStart = 0.62
    static let letterStagger = 0.065
    static let letterSettle = 0.38
    static let liftStart = 1.3
    static let liftDuration = 0.44

    /// Reduce Motion: the still mark fades in, holds, and fades out.
    enum Reduced {
        static let fadeIn = 0.3
        static let liftStart = 0.85
        static let liftDuration = 0.3
    }

    static func total(reduced: Bool) -> Double {
        reduced ? Reduced.liftStart + Reduced.liftDuration : liftStart + liftDuration
    }

    // MARK: String
    /// Where the string is plucked, 0...1 along its length.
    static let pluckPoint = 0.28
    static let fundamentalHertz = 6.5
    static let fundamentalDecay = 0.27
    /// Higher modes die sooner: mode n lasts `fundamentalDecay / n^overtoneDamping`.
    static let overtoneDamping = 1.25
    /// How far behind the lead each trailing strand rings.
    static let strandLags = [0.0, 0.017, 0.034, 0.052]

    struct Mode {
        let order: Double
        let weight: Double
        let decay: Double
    }

    /// Modes of a string pulled to a point: weights fall as sin(nπp)/n², scaled so the pulled shape peaks at 1.
    static let modes: [Mode] = {
        let raw = (1...4).map { n -> Mode in
            let order = Double(n)
            return Mode(order: order, weight: sin(order * .pi * pluckPoint) / (order * order),
                        decay: fundamentalDecay / pow(order, overtoneDamping))
        }
        let peak = stride(from: 0.0, through: 1, by: 0.005)
            .map { u in abs(raw.reduce(0) { $0 + $1.weight * sin($1.order * .pi * u) }) }
            .max() ?? 1
        return raw.map { Mode(order: $0.order, weight: $0.weight / peak, decay: $0.decay) }
    }()

    /// Displacement -1...1 at `u` along the string: held at `pull` until release, then ringing for `ring` seconds.
    static func displacement(at u: Double, pull: Double, ring: Double) -> Double {
        modes.reduce(0) { sum, mode in
            let shape = mode.weight * sin(mode.order * .pi * u)
            guard ring > 0 else { return sum + pull * shape }
            return sum + shape * cos(2 * .pi * fundamentalHertz * mode.order * ring) * exp(-ring / mode.decay)
        }
    }

    // MARK: Frame

    struct Frame: Equatable {
        var stage = Stage.opening
        var reduced = false
        var stringOpacity = 0.0
        /// 0...1 as the line draws out from the centre.
        var stringSpan = 0.0
        /// 0...1 as the string is drawn aside before release.
        var pull = 0.0
        /// Seconds since release; 0 before it.
        var ring = 0.0
        /// How much the string still glows, 0...1.
        var energy = 0.0
        /// Each letter's progress 0...1 toward its resting place.
        var letters = [Double](repeating: 0, count: LaunchScore.letters.count)
        /// Extra letter-spacing still to close, 1...0.
        var spread = 1.0
        /// 0...1 as the curtain opens.
        var lift = 0.0
    }

    /// The frame at `time`; `liftStart` moves earlier when a tap skips ahead.
    static func frame(at time: Double, liftStart skip: Double? = nil, reduced: Bool = false) -> Frame {
        var frame = Frame()
        frame.reduced = reduced
        let liftBegins = min(skip ?? .infinity, reduced ? Reduced.liftStart : liftStart)
        frame.lift = unit((time - liftBegins) / (reduced ? Reduced.liftDuration : liftDuration))

        if reduced {
            let shown = smooth(unit(time / Reduced.fadeIn))
            frame.stringOpacity = shown
            frame.stringSpan = 1
            frame.letters = frame.letters.map { _ in shown }
            frame.spread = 0
        } else {
            let drawn = unit((time - lead) / drawIn)
            frame.stringOpacity = smooth(drawn)
            frame.stringSpan = easeOut(drawn)
            frame.pull = smooth(unit((time - pullStart) / (pluck - pullStart)))
            frame.ring = max(0, time - pluck)
            frame.energy = frame.ring > 0 ? exp(-frame.ring / fundamentalDecay) : frame.pull
            frame.letters = frame.letters.indices.map {
                unit((time - lettersStart - Double($0) * letterStagger) / letterSettle)
            }
            let lettersEnd = Double(letters.count - 1) * letterStagger + letterSettle
            frame.spread = 1 - easeOut(unit((time - lettersStart) / lettersEnd))
        }

        if frame.lift >= 1 {
            frame.stage = .done
        } else if time >= liftBegins {
            frame.stage = .lifting
        } else if !reduced, time >= pluck {
            frame.stage = .ringing
        }
        return frame
    }

    static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
    static func smooth(_ value: Double) -> Double { value * value * (3 - 2 * value) }
    static func easeOut(_ value: Double) -> Double { 1 - pow(1 - value, 3) }
}

/// Sizes for the launch mark, scaled from the window's shorter side so it reads the same in any window.
struct LaunchLayout {
    private static let referenceSide: CGFloat = 390
    private static let scaleRange: ClosedRange<CGFloat> = 0.8...1.75
    private static let fontSize: CGFloat = 66
    private static let stringLength: CGFloat = 520
    private static let stringMargin: CGFloat = 24
    private static let amplitude: CGFloat = 28
    /// Wordmark centre above, and string below, the window centre, in ems.
    private static let textRise: CGFloat = 0.22
    private static let stringDrop: CGFloat = 0.44
    /// Share of the window height over which the opening curtain fades.
    private static let feather: CGFloat = 0.45

    let size: CGSize
    let scale: CGFloat
    let fontSize: CGFloat
    let stringStart: CGFloat
    let stringLength: CGFloat
    let stringY: CGFloat
    let textY: CGFloat
    let amplitude: CGFloat
    let feather: CGFloat

    init(size: CGSize) {
        self.size = size
        scale = min(Self.scaleRange.upperBound, max(Self.scaleRange.lowerBound, min(size.width, size.height) / Self.referenceSide))
        fontSize = Self.fontSize * scale
        stringLength = max(1, min(size.width - 2 * Self.stringMargin, Self.stringLength * scale))
        stringStart = (size.width - stringLength) / 2
        stringY = (size.height / 2 + Self.stringDrop * fontSize).rounded()
        textY = size.height / 2 - Self.textRise * fontSize
        amplitude = Self.amplitude * scale
        feather = Self.feather * size.height
    }
}

enum LaunchRenderer {
    private struct Strand {
        let opacity: Double
        let width: CGFloat
    }

    /// Lead first; the rest trail it by `LaunchScore.strandLags`.
    private static let strands = [
        Strand(opacity: 1, width: 2),
        Strand(opacity: 0.46, width: 1.25),
        Strand(opacity: 0.26, width: 1),
        Strand(opacity: 0.14, width: 1),
    ]
    private static let restTracking: CGFloat = 0.15
    private static let spreadTracking: CGFloat = 0.2
    private static let letterRise: CGFloat = 0.14
    private static let letterBlur: CGFloat = 9
    private static let liftScale: CGFloat = 0.05
    private static let line = Theme.Wave.line

    static func paint(_ context: inout GraphicsContext, size: CGSize, frame: LaunchScore.Frame) {
        guard size.width > 4, size.height > 4 else { return }
        let layout = LaunchLayout(size: size)
        let bounds = CGRect(origin: .zero, size: size)
        context.fill(Path(bounds), with: .color(Theme.stage))

        var mark = context
        if !frame.reduced, frame.lift > 0 {
            let grow = 1 + liftScale * LaunchScore.smooth(frame.lift)
            mark.translateBy(x: size.width / 2, y: size.height / 2)
            mark.scaleBy(x: grow, y: grow)
            mark.translateBy(x: -size.width / 2, y: -size.height / 2)
        }
        paintString(&mark, layout: layout, frame: frame)
        paintWordmark(&mark, layout: layout, frame: frame)

        if frame.reduced {
            context.blendMode = .destinationOut
            context.fill(Path(bounds), with: .color(.black.opacity(LaunchScore.smooth(frame.lift))))
        } else {
            openCurtain(&context, layout: layout, lift: frame.lift)
        }
    }

    private static func paintString(_ context: inout GraphicsContext, layout: LaunchLayout, frame: LaunchScore.Frame) {
        guard frame.stringOpacity > 0.001 else { return }
        let centre = layout.size.width / 2
        let reach = layout.stringLength / 2 * (0.3 + 0.7 * frame.stringSpan)
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: line.opacity(0), location: 0), .init(color: line, location: 0.16),
                .init(color: line, location: 0.84), .init(color: line.opacity(0), location: 1),
            ]),
            startPoint: CGPoint(x: centre - reach, y: 0), endPoint: CGPoint(x: centre + reach, y: 0))

        func path(lag: Double) -> Path {
            var path = Path()
            let steps = max(24, Int(layout.stringLength / 2))
            for step in 0...steps {
                let u = Double(step) / Double(steps)
                let shift = LaunchScore.displacement(at: u, pull: frame.pull, ring: max(0, frame.ring - lag))
                let point = CGPoint(x: layout.stringStart + u * layout.stringLength, y: layout.stringY + layout.amplitude * shift)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }

        let weight = layout.scale.squareRoot()
        let leadPath = path(lag: 0)
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: Theme.Wave.glowRadius * layout.scale))
            glow.opacity = (0.14 + 0.5 * frame.energy) * frame.stringOpacity
            glow.stroke(leadPath, with: shading, style: StrokeStyle(lineWidth: 6 * weight, lineCap: .round, lineJoin: .round))
        }
        // Trails only exist once the string moves; at rest they would thicken the line.
        if frame.ring > 0 {
            for (strand, lag) in zip(strands, LaunchScore.strandLags).dropFirst().reversed() {
                context.opacity = strand.opacity * frame.stringOpacity * min(1, frame.energy * 6)
                context.stroke(path(lag: lag), with: shading,
                               style: StrokeStyle(lineWidth: strand.width * weight, lineCap: .round, lineJoin: .round))
            }
        }
        context.opacity = frame.stringOpacity
        context.stroke(leadPath, with: shading, style: StrokeStyle(lineWidth: strands[0].width * weight, lineCap: .round, lineJoin: .round))
        context.opacity = 1
    }

    private static func paintWordmark(_ context: inout GraphicsContext, layout: LaunchLayout, frame: LaunchScore.Frame) {
        guard frame.letters.contains(where: { $0 > 0.001 }) else { return }
        let font = Font.custom(Typography.condensedPostScript, fixedSize: layout.fontSize)
        let glyphs = LaunchScore.letters.map { context.resolve(Text($0).font(font).foregroundStyle(Theme.inkBright)) }
        let widths = glyphs.map { $0.measure(in: layout.size).width }
        let tracking = layout.fontSize * (restTracking + spreadTracking * frame.spread)
        var x = (layout.size.width - widths.reduce(0, +) - tracking * CGFloat(glyphs.count - 1)) / 2
        let fade = 1 - LaunchScore.smooth(LaunchScore.unit(frame.lift * 1.6))

        for (index, glyph) in glyphs.enumerated() {
            let progress = frame.letters[index]
            let settle = LaunchScore.easeOut(progress)
            let point = CGPoint(x: x + widths[index] / 2,
                                y: layout.textY + (frame.reduced ? 0 : (1 - settle) * letterRise * layout.fontSize))
            x += widths[index] + tracking
            guard progress > 0.001 else { continue }
            context.drawLayer { layer in
                layer.opacity = (frame.reduced ? progress : LaunchScore.smooth(LaunchScore.unit(progress * 1.5))) * fade
                let blur = frame.reduced ? 0 : (1 - settle) * letterBlur * layout.scale
                if blur > 0.05 { layer.addFilter(.blur(radius: blur)) }
                layer.draw(glyph, at: point)
            }
        }
    }

    /// Erases the curtain in a soft band that widens from the string to the top and bottom edges.
    private static func openCurtain(_ context: inout GraphicsContext, layout: LaunchLayout, lift: Double) {
        guard lift > 0 else { return }
        let farthest = max(layout.stringY, layout.size.height - layout.stringY)
        let reach = LaunchScore.smooth(lift) * (farthest + layout.feather)
        guard reach > 0.5 else { return }
        let peak = min(1, reach / layout.feather)
        let edge = min(0.5, layout.feather / (2 * reach))
        let ramp = [0.0, 0.25, 0.5, 0.75, 1].map { ($0 * edge, peak * LaunchScore.smooth($0)) }
        let stops = ramp.map { Gradient.Stop(color: .black.opacity($0.1), location: $0.0) }
            + ramp.reversed().map { Gradient.Stop(color: .black.opacity($0.1), location: 1 - $0.0) }
        context.blendMode = .destinationOut
        context.fill(
            Path(CGRect(x: 0, y: layout.stringY - reach, width: layout.size.width, height: reach * 2)),
            with: .linearGradient(Gradient(stops: stops),
                                  startPoint: CGPoint(x: 0, y: layout.stringY - reach),
                                  endPoint: CGPoint(x: 0, y: layout.stringY + reach)))
    }
}
