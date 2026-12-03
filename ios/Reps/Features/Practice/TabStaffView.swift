import SwiftUI

/// Where everything sits in one drawn system (web `renderSystem` + tabs.css), at a given size.
struct StaffGeometry {
    let system: TabSystem
    /// Zoom × Dynamic Type growth.
    let scale: CGFloat
    let size: CGSize
    let displayScale: CGFloat

    private typealias M = PracticeMetrics.Staff

    var gutter: CGFloat { M.gutter * scale }
    var row: CGFloat { M.stringRow * scale }
    var top: CGFloat { system.chords.isEmpty ? 0 : M.chordRow * scale }
    var em: CGFloat { M.fretSize * scale }
    var bodyWidth: CGFloat { max(0, size.width - gutter - Theme.Stroke.hairline) }

    func snap(_ value: CGFloat) -> CGFloat { (value * displayScale).rounded() / displayScale }
    func x(_ fraction: Double) -> CGFloat { gutter + CGFloat(fraction) * bodyWidth }
    func x(column: Int) -> CGFloat { x(system.fraction(ofColumn: Double(column) + 0.5)) }
    func y(string: Int) -> CGFloat { snap(top + (CGFloat(string) + 0.5) * row) }

    /// The knocked-out plate behind a fret number whose text is `textWidth` wide.
    func plate(column: Int, string: Int, textWidth: CGFloat) -> CGRect {
        CGRect(x: x(column: column) - M.fretShiftEm * em, y: y(string: string) - em / 2,
               width: textWidth + 2 * M.fretPadEm * em, height: em)
    }

    static func height(of system: TabSystem, scale: CGFloat) -> CGFloat {
        ((system.chords.isEmpty ? 0 : M.chordRow) + M.stringRow * CGFloat(system.strings.count)) * scale
    }

    static func minWidth(of system: TabSystem, scale: CGFloat) -> CGFloat {
        ((CGFloat(system.width) * M.columnMin).rounded() + M.minPadding) * scale
    }
}

/// The still part of a system: string names, six strings, bar lines, chord names and fret
/// numbers knocked out of the lines. Redrawn only when the system or its size changes.
struct StaffCanvas: View, Equatable {
    let system: TabSystem
    let scale: CGFloat
    let paper: Color
    @Environment(\.displayScale) private var displayScale

    nonisolated static func == (lhs: StaffCanvas, rhs: StaffCanvas) -> Bool {
        lhs.system == rhs.system && lhs.scale == rhs.scale && lhs.paper == rhs.paper
    }

    var body: some View {
        Canvas { context, size in
            let g = StaffGeometry(system: system, scale: scale, size: size, displayScale: displayScale)
            let line = GraphicsContext.Shading.color(Theme.Diagram.line)
            let hair = Theme.Stroke.hairline
            let strings = system.strings.count
            guard strings > 0 else { return }

            for string in 0..<strings {
                context.fill(Path(CGRect(x: g.gutter, y: g.y(string: string) - hair / 2, width: g.bodyWidth, height: hair)), with: line)
            }
            let barTop = g.y(string: 0) - hair / 2
            let barHeight = g.y(string: strings - 1) - g.y(string: 0) + hair
            for fraction in system.barFractions {
                context.fill(Path(CGRect(x: g.snap(g.x(fraction)), y: barTop, width: hair, height: barHeight)), with: line)
            }

            let nameFont = Typography.staff(size: PracticeMetrics.Staff.nameSize * scale, weight: .regular)
            let fretFont = Typography.staff(size: g.em)
            var resolved: [String: GraphicsContext.ResolvedText] = [:]
            for (index, string) in system.strings.enumerated() {
                let y = g.y(string: index)
                context.draw(Text(string.name).font(nameFont).foregroundStyle(Theme.muted), at: CGPoint(x: 0, y: y), anchor: .leading)
                for note in string.notes {
                    let text = resolved[note.text] ?? context.resolve(Text(note.text).font(fretFont).foregroundStyle(Theme.ink))
                    resolved[note.text] = text
                    let width = text.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
                    let plate = g.plate(column: note.column, string: index, textWidth: width)
                    context.fill(Path(plate), with: .color(paper))
                    context.draw(text, at: CGPoint(x: plate.minX + PracticeMetrics.Staff.fretPadEm * g.em, y: y), anchor: .leading)
                }
            }

            let chordFont = Typography.staff(size: PracticeMetrics.Staff.chordSize * scale, weight: .semibold)
            for chord in system.chords {
                context.draw(Text(chord.name).font(chordFont).foregroundStyle(Theme.inkBright),
                             at: CGPoint(x: g.x(column: chord.column), y: PracticeMetrics.Staff.chordInset * scale), anchor: .topLeading)
            }
        }
    }
}

/// The moving part: the playhead and the fret numbers lighting up as they sound. Only mounted
/// while the cursor is in (or has just left) this system.
struct StaffPlayhead: View {
    let system: TabSystem
    let index: Int
    let scale: CGFloat
    let paper: Color
    let playback: PracticePlayback
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = PracticeMetrics.Staff

    var body: some View {
        TimelineView(.animation) { _ in
            // Read out here so each tick hands the canvas a new value and it redraws.
            let cursor = playback.cursor()
            Canvas { context, size in
                guard let cursor else { return }
                let g = StaffGeometry(system: system, scale: scale, size: size, displayScale: displayScale)
                drawPops(&context, g, cursor)
                if cursor.system == index { drawCursor(&context, g, cursor) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawCursor(_ context: inout GraphicsContext, _ g: StaffGeometry, _ cursor: PracticePlayback.Cursor) {
        var fraction = cursor.x
        if reduceMotion {
            // Steps from note to note instead of sweeping.
            let sounded = system.strings.flatMap(\.notes).map { system.fraction(ofColumn: Double($0.column) + 0.5) }
                .filter { $0 <= cursor.x + 0.0005 }.max()
            fraction = sounded ?? cursor.x
        }
        let x = g.x(fraction)
        let top = g.y(string: 0) - M.cursorOverhang * scale
        let bottom = g.y(string: system.strings.count - 1) + M.cursorOverhang * scale
        if !reduceMotion {
            let trail = CGRect(x: x - M.cursorTrail * scale, y: top, width: M.cursorTrail * scale, height: bottom - top)
            context.fill(Path(trail), with: .linearGradient(
                Gradient(colors: [Theme.inkBright.opacity(0), Theme.inkBright.opacity(0.14)]),
                startPoint: CGPoint(x: trail.minX, y: 0), endPoint: CGPoint(x: trail.maxX, y: 0)))
        }
        let bar = CGRect(x: x - M.cursorWidth / 2, y: top, width: M.cursorWidth, height: bottom - top)
        context.fill(Path(roundedRect: bar, cornerRadius: M.cursorWidth / 2), with: .color(Theme.inkBright))
    }

    private func drawPops(_ context: inout GraphicsContext, _ g: StaffGeometry, _ cursor: PracticePlayback.Cursor) {
        let onsets = playback.onsets(inSystem: index)
        let font = Typography.staff(size: g.em)
        for (stringIndex, string) in system.strings.enumerated() {
            guard let times = onsets[safe: stringIndex] else { continue }
            for (noteIndex, note) in string.notes.enumerated() {
                guard let onset = times[safe: noteIndex], let age = cursor.age(ofOnset: onset), age < M.popSeconds else { continue }
                let fade = 1 - age / M.popSeconds
                let glow = fade * fade
                let lit = context.resolve(Text(note.text).font(font).foregroundStyle(Theme.onPrimary))
                let ink = context.resolve(Text(note.text).font(font).foregroundStyle(Theme.ink))
                let width = ink.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
                let plate = g.plate(column: note.column, string: stringIndex, textWidth: width)
                let origin = CGPoint(x: plate.minX + M.fretPadEm * g.em, y: plate.midY)

                var layer = context
                let grow = reduceMotion ? 1 : 1 + M.popScale * CGFloat(glow)
                layer.translateBy(x: plate.midX, y: plate.midY)
                layer.scaleBy(x: grow, y: grow)
                layer.translateBy(x: -plate.midX, y: -plate.midY)
                let pad = plate.insetBy(dx: -g.em * 0.1, dy: 0)
                layer.fill(Path(pad), with: .color(paper))
                layer.draw(ink, at: origin, anchor: .leading)
                layer.opacity = glow
                layer.fill(Path(roundedRect: pad, cornerRadius: Theme.Radius.small * scale * 0.75), with: .color(Theme.primaryFill))
                layer.draw(lit, at: origin, anchor: .leading)
            }
        }
    }
}

/// One system: scrolls sideways when its columns would get too tight, fades the edge that has
/// more to show, and keeps the playhead in view while it plays.
struct TabSystemView: View {
    let system: TabSystem
    /// Position among the section's systems.
    let index: Int
    let count: Int
    var selected = true
    var zoom: CGFloat = 1
    var paper: Color = Theme.tabPaper
    var firstBar: Int = 1
    var inkData: StaffDrawing?
    var inkTool: TabInkTool?
    var saveInk: (StaffDrawing?) -> Void = { _ in }
    var onBarTap: ((Int) -> Void)?

    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var typeScale: CGFloat = 1
    @State private var position = ScrollPosition(edge: .leading)
    @State private var viewport = Viewport()
    @State private var overflow = Overflow()
    @State private var lingers = false

    private final class Viewport {
        var offset: CGFloat = 0
        var width: CGFloat = 0
        var content: CGFloat = 0
    }

    private struct Overflow: Equatable {
        var leading = false
        var trailing = false
    }

    private var scale: CGFloat { zoom * min(typeScale, PracticeMetrics.Staff.maxTypeScale) }

    var body: some View {
        let scale = scale
        let isActive = selected && playback.activeSystem == index
        let followsCursor = isActive && inkTool == nil
        ScrollView(.horizontal) {
            StaffCanvas(system: system, scale: scale, paper: paper)
                .equatable()
                .overlay {
                    if selected && (isActive || lingers) {
                        StaffPlayhead(system: system, index: index, scale: scale, paper: paper, playback: playback)
                    }
                }
                .frame(height: StaffGeometry.height(of: system, scale: scale))
                .containerRelativeFrame(.horizontal) { length, _ in
                    max(length, StaffGeometry.minWidth(of: system, scale: scale))
                }
                .overlay {
                    if inkTool != nil || inkData != nil {
                        StaffInk(drawing: inkData, tool: inkTool, save: saveInk)
                            .padding(.leading, PracticeMetrics.Staff.gutter * scale)
                            .padding(.trailing, Theme.Stroke.hairline)
                            .allowsHitTesting(inkTool != nil)
                            .accessibilityHidden(true)
                    }
                    if inkTool == nil, let onBarTap {
                        GeometryReader { proxy in
                            Color.clear.contentShape(Rectangle()).onTapGesture { point in
                                let gutter = PracticeMetrics.Staff.gutter * scale
                                let fraction = Double((point.x - gutter) / max(1, proxy.size.width - gutter - Theme.Stroke.hairline))
                                guard fraction >= 0 else { return }
                                let boundaries = system.barFractions.dropFirst().dropLast()
                                onBarTap(boundaries.prefix { $0 <= fraction }.count)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                }
        }
        .scrollPosition($position)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: [CGFloat].self) { geometry in
            [geometry.contentOffset.x, geometry.containerSize.width, geometry.contentSize.width]
        } action: { _, values in
            viewport.offset = values[0]
            viewport.width = values[1]
            viewport.content = values[2]
        }
        .onScrollGeometryChange(for: Overflow.self) { geometry in
            Overflow(leading: geometry.contentOffset.x > 1,
                     trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1)
        } action: { _, value in
            overflow = value
        }
        .mask { edgeFades }
        .animation(.easeOut(duration: 0.2), value: overflow)
        .task(id: followsCursor) {
            if followsCursor {
                lingers = true
                await followCursor(scale: scale)
            } else if lingers {
                // Lets the last notes finish fading after the cursor moves on.
                try? await Task.sleep(for: .seconds(PracticeMetrics.Staff.popSeconds + 0.1))
                lingers = false
            }
        }
        .accessibilityElement()
        .accessibilityLabel("System \(index + 1) of \(count)")
        .accessibilityValue(spokenContent)
        .accessibilityActions { barNoteActions }
        .contextMenu { barNoteActions }
    }

    @ViewBuilder private var barNoteActions: some View {
        if inkTool == nil, let onBarTap {
            ForEach(0...system.barColumns.count, id: \.self) { offset in
                Button("Add note to bar \(firstBar + offset)", systemImage: "square.and.pencil") {
                    onBarTap(offset)
                }
            }
        }
    }

    private var edgeFades: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [Theme.stage.opacity(overflow.leading ? 0 : 1), Theme.stage], startPoint: .leading, endPoint: .trailing)
                .frame(width: PracticeMetrics.Staff.edgeFade)
            Theme.stage
            LinearGradient(colors: [Theme.stage, Theme.stage.opacity(overflow.trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: PracticeMetrics.Staff.edgeFade)
        }
    }

    /// Port of the scroll rule in playback.js `draw`: jump ahead when the cursor nears the
    /// trailing edge, and back when a loop restarts.
    private func followCursor(scale: CGFloat) async {
        typealias M = PracticeMetrics.Staff
        while !Task.isCancelled {
            if let cursor = playback.cursor(), cursor.system == index, viewport.content > viewport.width + 1 {
                let body = viewport.content - M.gutter * scale - Theme.Stroke.hairline
                let x = M.gutter * scale + CGFloat(cursor.x) * body
                if x - viewport.offset > viewport.width - M.scrollMargin || x < viewport.offset {
                    let target = min(max(0, x - viewport.width * M.scrollLead), viewport.content - viewport.width)
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { position.scrollTo(x: target) }
                }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private var spokenContent: String {
        var parts: [String] = []
        let bars = system.barColumns.count + 1
        parts.append(bars == 1 ? "1 bar" : "\(bars) bars")
        if !system.chords.isEmpty { parts.append("Chords " + system.chords.map(\.name).joined(separator: ", ")) }
        for string in system.strings where !string.notes.isEmpty {
            parts.append("\(string.name) string " + string.notes.map { $0.isMuted ? "muted hit" : $0.text }.joined(separator: " "))
        }
        return parts.joined(separator: ". ")
    }
}
