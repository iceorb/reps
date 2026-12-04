import SwiftUI

/// Chord diagrams for the chords the current section names (web `Fingerings.show`).
/// Hidden when empty. `sounding` highlights the chord under the playback cursor; tapping a
/// diagram strums it.
struct ChordFingeringsView: View {
    @Environment(PracticePlayback.self) private var playback
    let chords: [ChordDiagram]
    var capo: Int = 0
    var sounding: String?
    @State private var tapped: String?

    var body: some View {
        if !chords.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.m - 1) {
                Text("Chord fingerings")
                    .repsText(.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                FlowLayout(spacing: PracticeMetrics.Chords.gap) {
                    ForEach(chords, id: \.name) { chord in
                        Button { strum(chord) } label: {
                            ChordDiagramView(chord: chord, isSounding: chord.name == sounding || chord.name == tapped)
                        }
                        .buttonStyle(.reps(.bare, haptic: .tap))
                        .accessibilityLabel(chord.accessibilityDescription)
                        .accessibilityHint("Plays the chord")
                    }
                }
                Text("Lowest string on the left · ○ open · × mute · 1–4 index to pinky" + (capo > 0 ? " · Frets from capo \(capo)" : ""))
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: tapped) {
                guard tapped != nil else { return }
                try? await Task.sleep(for: .seconds(PracticeMetrics.Chords.ringSeconds))
                guard !Task.isCancelled else { return }
                tapped = nil
            }
        }
    }

    private func strum(_ chord: ChordDiagram) {
        ChordStrummer.shared.strum(chord, capo: capo, tone: playback.tone)
        tapped = chord.name
    }
}

/// One chord box, drawn on the web's 97×90 grid.
struct ChordDiagramView: View {
    let chord: ChordDiagram
    var isSounding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control - 1, style: .continuous)
        VStack(spacing: 0) {
            Text(chord.name).repsText(.bodyStrong)
            Canvas { context, size in
                let s = size.width / 97
                let x = { (i: Int) in (21 + CGFloat(i) * 12) * s }
                let y = { (fret: Int) in (25 + (CGFloat(fret - chord.baseFret) + 0.5) * 15) * s }
                var grid = Path()
                for i in 0..<6 { grid.move(to: CGPoint(x: x(i), y: 25 * s)); grid.addLine(to: CGPoint(x: x(i), y: 85 * s)) }
                for row in 1...ChordDiagram.fretRows {
                    grid.move(to: CGPoint(x: 21 * s, y: (25 + CGFloat(row) * 15) * s)); grid.addLine(to: CGPoint(x: 81 * s, y: (25 + CGFloat(row) * 15) * s))
                }
                context.stroke(grid, with: .color(Theme.Diagram.line), lineWidth: s)
                var nut = Path()
                nut.move(to: CGPoint(x: 21 * s, y: 25 * s)); nut.addLine(to: CGPoint(x: 81 * s, y: 25 * s))
                context.stroke(nut, with: .color(Theme.Diagram.line), lineWidth: (chord.baseFret == 1 ? 3 : 1) * s)
                if chord.baseFret > 1 {
                    context.draw(Text("\(chord.baseFret)").font(Typography.diagram(size: 11 * s)).foregroundStyle(Theme.Diagram.label), at: CGPoint(x: 8 * s, y: 32 * s))
                }
                for (i, fret) in chord.frets.enumerated() {
                    if fret <= 0 {
                        context.draw(Text(fret == 0 ? "○" : "×").font(Typography.diagram(size: 11 * s)).foregroundStyle(Theme.Diagram.label), at: CGPoint(x: x(i), y: 14 * s))
                    } else {
                        let r = 6.2 * s
                        context.fill(Path(ellipseIn: CGRect(x: x(i) - r, y: y(fret) - r, width: 2 * r, height: 2 * r)), with: .color(Theme.Diagram.dot))
                        context.draw(Text("\(chord.fingers[i])").font(Typography.diagram(size: 9 * s, bold: true)).foregroundStyle(Theme.Diagram.dotLabel), at: CGPoint(x: x(i), y: y(fret)))
                    }
                }
            }
            .aspectRatio(97 / 90, contentMode: .fit)
        }
        .foregroundStyle(isSounding ? Theme.inkBright : Theme.ink)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(width: PracticeMetrics.Chords.figureWidth)
        .background(isSounding ? Theme.track : Theme.panel, in: shape)
        .overlay(shape.strokeBorder(isSounding ? Theme.borderBright : Theme.border, lineWidth: Theme.Stroke.hairline))
        .scaleEffect(isSounding && !reduceMotion ? 1.04 : 1)
        .animation(isSounding ? Theme.Motion.pressDown : (reduceMotion ? .easeOut(duration: 0.2) : Theme.Motion.pressUp), value: isSounding)
        .contentShape(shape)
        .accessibilityElement()
        .accessibilityLabel(chord.accessibilityDescription)
        .accessibilityAddTraits(isSounding ? .isSelected : [])
    }
}
