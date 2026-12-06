import SwiftUI

/// Metronome with tempo steppers, beat lights and tap tempo (web `.pt-metronome`). Every card
/// drives `MetronomeController.shared`; tempo is saved per song in `store.prefs.tempos`.
struct MetronomeCard: View {
    private let songID: String
    private let defaultBPM: Int
    private let meter: String
    private let compact: Bool
    private let readingControls: Bool
    @State private var expanded = false

    @Environment(LibraryStore.self) private var store
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressingPlay = false
    @State private var scrub: (start: Int, origin: CGFloat)?
    @State private var wheel: Double?

    init(song: Song, compact: Bool = false, readingControls: Bool = false) {
        self.init(songID: song.id, bpm: song.bpm, meter: song.meter, compact: compact, readingControls: readingControls)
    }

    init(songID: String, bpm: Int, meter: String, compact: Bool = false, readingControls: Bool = false) {
        self.compact = compact
        self.readingControls = readingControls
        self.songID = songID
        defaultBPM = bpm
        self.meter = meter
    }

    /// The metronome with nothing on the stand.
    static var freePractice: MetronomeCard {
        MetronomeCard(songID: FreePractice.id, bpm: FreePractice.bpm, meter: FreePractice.meter)
    }

    private var metronome: MetronomeController { .shared }
    private var range: ClosedRange<Int> { MetronomeEngine.bpmRange }
    private var songTempo: Int { min(range.upperBound, max(range.lowerBound, defaultBPM)) }
    private var savedTempo: Int { min(range.upperBound, max(range.lowerBound, store.prefs.tempos[songID] ?? defaultBPM)) }
    private var isMine: Bool { metronome.songID == songID }
    private var bpm: Int { isMine ? metronome.engine.bpm : savedTempo }
    private var isPlaying: Bool { isMine && metronome.engine.isPlaying }

    var body: some View {
        Group {
            if readingControls {
                readingBar
            } else if compact {
                if layoutClass.isCompact { compactBar } else { columnDock }
            } else {
                card
            }
        }
        .fullScreenCover(isPresented: $expanded) {
            fullScreen
        }
    }

    private var fullScreen: some View {
        VStack(spacing: 0) {
            Button("Back to score", systemImage: "chevron.backward") { expanded = false }
                .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
                .padding(.horizontal)
            GeometryReader { viewport in
                ScrollView {
                    instrumentControls
                        .padding()
                        .frame(maxWidth: 500, minHeight: viewport.size.height)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(Theme.stage.ignoresSafeArea())
        .smartPracticeCorner()
    }

    private var instrumentControls: some View {
        let signature = MetronomeController.parseMeter(meter)
        return VStack(spacing: Theme.Spacing.xl) {
            Text("Metronome").repsText(.eyebrow).foregroundStyle(Theme.muted)
            HStack {
                HoldStepper(icon: .minus, label: "Decrease tempo", step: { stepTempo(-1) }, onRelease: commitTempo)
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Text("\(bpm)").font(.system(size: 92, weight: .semibold, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.6)
                    Text("BPM").repsText(.label)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                HoldStepper(icon: .plus, label: "Increase tempo", step: { stepTempo(1) }, onRelease: commitTempo)
            }
            HStack(spacing: Theme.Spacing.s) {
                ForEach(0..<signature.beats, id: \.self) { beat in
                    Capsule().fill(isPlaying && metronome.engine.currentBeat == beat ? Theme.inkBright : Theme.borderStrong)
                        .frame(height: 8)
                }
            }
            .accessibilityHidden(true)
            Button(action: togglePlay) {
                Label(isPlaying ? "Stop metronome" : "Start metronome", systemImage: isPlaying ? "stop.fill" : "play.fill")
            }
            .buttonStyle(.repsPrimary)
            TapTempoPad(tap: tapTempo)
            resetTempoButton.buttonStyle(.repsBare)
        }
    }

    private var compactBar: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Button { expanded = true } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    RepsIconView(.metronome, size: 16)
                    Text("\(bpm) BPM").repsText(.bodyStrong).monospacedDigit()
                }
                .frame(minHeight: Theme.Size.minTouch)
            }
            .accessibilityLabel("Expand metronome, \(bpm) beats per minute")
            Spacer(minLength: 0)
            let beats = MetronomeController.parseMeter(meter).beats
            if beats <= 6 {
                BeatStrip(beats: beats, compound: false, activeBeat: isPlaying ? metronome.engine.currentBeat : nil,
                          beatCount: metronome.engine.beatCount)
                    .frame(maxWidth: 60)
            } else {
                Text("\(isPlaying ? (metronome.engine.currentBeat ?? 0) + 1 : 1)/\(beats)")
                    .repsText(.caption).monospacedDigit()
            }
            Spacer(minLength: 0)
            ForEach([-1, 1], id: \.self) { amount in
                Button {
                    _ = stepTempo(amount); commitTempo()
                } label: {
                    Image(systemName: amount < 0 ? "minus" : "plus")
                        .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                }
                .accessibilityLabel(amount < 0 ? "Decrease tempo" : "Increase tempo")
            }
            playButton
        }
        .padding(.horizontal, Theme.Spacing.m)
        .buttonStyle(.repsBare)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pinned metronome")
    }

    /// Inline transport for the pinned phrase header in a narrow reading view.
    private var readingBar: some View {
        HStack(spacing: Theme.Spacing.xs) {
            tempoExpandButton
            playButton.frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
        }
        .fixedSize(horizontal: true, vertical: false)
        .buttonStyle(.repsBare)
        .foregroundStyle(Theme.inkBright)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Metronome")
    }

    private var tempoExpandButton: some View {
        Button { expanded = true } label: {
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                RepsIconView(.metronome, size: 18).foregroundStyle(Theme.muted)
                if !readingControls || !typeSize.isAccessibilitySize {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(bpm)").repsText(.bodyStrong).monospacedDigit()
                        Text("BPM").repsText(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Expand metronome, \(bpm) beats per minute")
    }

    /// One row in the iPad tools column. The tempo opens the full metronome,
    /// while tempo steps and start/stop remain directly reachable from the score.
    private var columnDock: some View {
        let step = Theme.Size.minTouch
        return HStack(spacing: 0) {
            tempoExpandButton
            Spacer(minLength: Theme.Spacing.xs)
            ViewThatFits(in: .horizontal) {
                let signature = MetronomeController.parseMeter(meter)
                if signature.beats <= 6 {
                    BeatStrip(beats: signature.beats, compound: signature.unit == 8 && signature.beats == 6,
                              activeBeat: isPlaying ? metronome.engine.currentBeat : nil,
                              beatCount: metronome.engine.beatCount)
                        .frame(width: 66)
                }
                EmptyView()
            }
            Spacer(minLength: 0)
            ForEach([-1, 1], id: \.self) { amount in
                Button {
                    if stepTempo(amount) { commitTempo() }
                } label: {
                    Image(systemName: amount < 0 ? "minus" : "plus")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: step, height: step)
                        .contentShape(Rectangle())
                }
                .disabled(amount < 0 ? bpm <= range.lowerBound : bpm >= range.upperBound)
                .accessibilityLabel(amount < 0 ? "Decrease tempo" : "Increase tempo")
            }
            playButton
        }
        .buttonStyle(.repsBare)
        .foregroundStyle(Theme.inkBright)
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.s)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pinned metronome")
    }

    private var card: some View {
        let signature = MetronomeController.parseMeter(meter)
        let compound = signature.unit == 8 && signature.beats >= 6 && signature.beats % 3 == 0
        return Card(padding: EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)) {
            VStack(alignment: .leading, spacing: 3) {
                SectionHeader(title: "Metronome", icon: .metronome) {
                    if !expanded {
                        Button { expanded = true } label: { RepsIconView(.expand, size: 16) }
                            .buttonStyle(.repsIcon)
                            .accessibilityLabel("Expand metronome")
                    }
                    playButton
                }
                tempoControl
                BeatStrip(beats: signature.beats, compound: compound,
                          activeBeat: isPlaying ? metronome.engine.currentBeat : nil,
                          beatCount: metronome.engine.beatCount)
                HStack(spacing: Theme.Spacing.s) {
                    Text("\(signature.beats)/\(signature.unit)" + (metronome.hapticsOnly ? " · silent" : ""))
                        .repsText(.caption).foregroundStyle(Theme.muted)
                        .accessibilityLabel("\(signature.beats)/\(signature.unit) time")
                    Spacer(minLength: 0)
                    Button("Tap tempo", action: tapTempo)
                        .accessibilityHint("Tap in time to set the tempo")
                    resetTempoButton
                }
                .repsText(.caption)
                .buttonStyle(.repsBare)
                .frame(minHeight: Theme.Size.minTouch)
                if metronome.failed, isMine {
                    Text("Metronome audio could not start. Check audio access and try again.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.danger)
                }
            }
        }
        .onAppear {
            adopt(loadSaved: true)
            #if DEBUG
            if SessionCompanion.demo == "metronome", !metronome.engine.isPlaying {
                metronome.hapticsOnly = true
                metronome.toggle()
            }
            #endif
        }
        .onChange(of: savedTempo) { adopt(loadSaved: true) }
        .onChange(of: meter) { adopt() }
    }

    // MARK: Play

    private var playButton: some View {
        ZStack {
            RepsIconView(isPlaying ? .pause : .play, size: 17)
                .id(isPlaying)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
        }
        .foregroundStyle(Theme.inkBright)
        .frame(width: Theme.Size.stepButton, height: Theme.Size.stepButton)
        .background(isPlaying ? Theme.panelRaised : Theme.panel, in: Circle())
        .overlay(Circle().strokeBorder(isPlaying ? Theme.inkBright : Theme.border, lineWidth: Theme.Stroke.hairline))
        .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
        .contentShape(Rectangle())
        .padding(.horizontal, -(Theme.Size.minTouch - Theme.Size.stepButton) / 2)
        .hoverEffect(.highlight)
        .pressResponse(pressingPlay, haptic: .tap)
        .onTapGesture(perform: togglePlay)
        .onLongPressGesture(minimumDuration: 0.45) {
            metronome.toggleHapticsOnly()
        } onPressingChanged: { pressingPlay = $0 }
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.pop, value: isPlaying)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isPlaying ? "Stop metronome" : "Start metronome")
        .accessibilityValue(metronome.hapticsOnly ? "Silent, haptics only" : "")
        .accessibilityAction(.default, togglePlay)
        .accessibilityAction(named: metronome.hapticsOnly ? "Turn click sound on" : "Haptics only") { metronome.toggleHapticsOnly() }
    }

    private func togglePlay() {
        adopt()
        metronome.toggle()
    }

    // MARK: Tempo

    private var tempoControl: some View {
        HStack(spacing: Theme.Spacing.s) {
            HoldStepper(icon: .minus, label: "Decrease tempo", step: { stepTempo(-1) }, onRelease: commitTempo)
                .disabled(bpm <= range.lowerBound)
            Spacer(minLength: 0)
            VStack(spacing: Theme.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs + 1) {
                    Text("\(bpm)")
                        .repsText(.numeralLarge)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(bpm)))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: bpm)
                    Text("BPM").repsText(.label).foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                TempoWheel(position: wheel ?? Double(bpm), range: range)
                    .opacity(scrub == nil ? 0.6 : 1)
                    .animation(reduceMotion ? nil : Theme.Motion.reflow, value: wheel ?? Double(bpm))
            }
            .scaleEffect(scrub != nil && !reduceMotion ? 1.04 : 1)
            .animation(Theme.Motion.pressUp, value: scrub != nil)
            .contentShape(Rectangle())
            .gesture(scrubGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tempo")
            .accessibilityValue("\(bpm) beats per minute")
            .accessibilityHint("Drag sideways to change")
            .accessibilityAdjustableAction { direction in
                if stepTempo(direction == .increment ? 1 : -1) { commitTempo() }
            }
            Spacer(minLength: 0)
            HoldStepper(icon: .plus, label: "Increase tempo", step: { stepTempo(1) }, onRelease: commitTempo)
                .disabled(bpm >= range.upperBound)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The tick strip under the numerals is a tape: it follows the finger, so dragging left
    /// brings higher tempos under the needle.
    private var scrubGesture: HorizontalScrub {
        HorizontalScrub(onChange: { x in
            if scrub == nil {
                adopt()
                scrub = (bpm, x)
                Haptics.shared.select()
            }
            guard let scrub else { return }
            let travel = Double(scrub.origin - x) / Double(ToolsMetrics.scrubPointsPerBPM)
            let exact = min(Double(range.upperBound), max(Double(range.lowerBound), Double(scrub.start) + travel))
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { wheel = exact }
            setTempo(Int(exact.rounded()))
        }, onEnd: {
            guard scrub != nil else { return }
            scrub = nil
            wheel = nil
            commitTempo()
        })
    }

    /// Returns false when the tempo is at its limit and did not move.
    @discardableResult
    private func setTempo(_ value: Int) -> Bool {
        adopt()
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        guard clamped != metronome.engine.bpm else { return false }
        metronome.engine.setTempo(clamped)
        Haptics.shared.stepTick(intensity: clamped % 10 == 0 ? 0.95 : 0.4)
        return true
    }

    private func stepTempo(_ delta: Int) -> Bool { setTempo(bpm + delta) }

    private func commitTempo() {
        guard isMine, metronome.engine.bpm != savedTempo else { return }
        store.prefs.tempos[songID] = metronome.engine.bpm
    }

    private var resetTempoButton: some View {
        Button("Reset to \(songTempo) BPM") {
            adopt()
            metronome.engine.resetTempo(to: songTempo)
            commitTempo()
        }
        .disabled(bpm == songTempo)
    }

    private func tapTempo() {
        adopt()
        if metronome.engine.tap() { commitTempo() }
    }

    /// Points the shared engine at this card's song. Uncommitted edits survive unless `loadSaved`.
    private func adopt(loadSaved: Bool = false) {
        if loadSaved, scrub != nil { return }
        metronome.adopt(songID: songID, tempo: isMine && !loadSaved ? metronome.engine.bpm : savedTempo, meter: meter)
    }
}

/// One mark per beat: the downbeat a square, the rest dots; compound meters sit in threes.
/// The sounding beat pops and decays.
struct BeatStrip: View {
    let beats: Int
    let compound: Bool
    let activeBeat: Int?
    let beatCount: Int

    @State private var hits: [Int: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<beats, id: \.self) { index in
                BeatMark(isDownbeat: index == 0, isPulse: compound && index % 3 == 0,
                         isCurrent: activeBeat == index, hit: hits[index] ?? 0)
                    .padding(.leading, index == 0 ? 0 : ToolsMetrics.beatGap + (compound && index % 3 == 0 ? ToolsMetrics.beatGroupGap : 0))
            }
            Spacer(minLength: 0)
        }
        .frame(height: ToolsMetrics.beatMark * 1.6)
        .onChange(of: beatCount) { _, count in
            if let activeBeat { hits[activeBeat] = count }
        }
        .accessibilityHidden(true)
    }
}

private struct BeatMark: View {
    private struct Pop {
        var scale = 1.0
        var flash = 0.0
    }

    let isDownbeat: Bool
    let isPulse: Bool
    let isCurrent: Bool
    let hit: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isDownbeat ? Theme.Radius.small / 2 : ToolsMetrics.beatMark, style: .continuous)
        shape
            .fill(isDownbeat ? Theme.Pattern.square : isPulse ? Theme.borderStrong : Theme.trackOnLight)
            .overlay(shape.fill(Theme.inkBright).opacity(isCurrent ? 0.55 : 0))
            .animation(.easeOut(duration: isCurrent ? 0.04 : 0.28), value: isCurrent)
            .keyframeAnimator(initialValue: Pop(), trigger: hit) { mark, pop in
                mark
                    .overlay(shape.fill(Theme.inkBright).opacity(pop.flash))
                    .scaleEffect(reduceMotion ? 1 : pop.scale)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(isDownbeat ? 1.55 : 1.4, duration: 0.07, spring: .snappy)
                    SpringKeyframe(1, duration: 0.32, spring: .bouncy)
                }
                KeyframeTrack(\.flash) {
                    LinearKeyframe(1, duration: 0.03)
                    CubicKeyframe(0, duration: 0.3)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: ToolsMetrics.beatMark)
    }
}

/// The thumbwheel under the tempo: one tick per BPM, taller on tens, sliding under a fixed needle.
private struct TempoWheel: View, Animatable {
    var position: Double
    let range: ClosedRange<Int>

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let spacing = Double(ToolsMetrics.scrubPointsPerBPM), middle = Double(size.width) / 2
            let span = Int(middle / spacing) + 1
            let nearest = Int(position.rounded())
            for value in (nearest - span)...(nearest + span) where range.contains(value) {
                let x = middle + (Double(value) - position) * spacing
                let tall = value % 10 == 0
                let height = Double(size.height) * (tall ? 0.8 : 0.4)
                let fade = max(0, 1 - abs(x - middle) / middle)
                let rect = CGRect(x: x - 0.5, y: Double(size.height) - height, width: 1, height: height)
                context.fill(Path(rect), with: .color((tall ? Theme.muted : Theme.borderStrong).opacity(fade)))
            }
            let needle = CGRect(x: middle - 0.75, y: 0, width: 1.5, height: Double(size.height))
            context.fill(Path(roundedRect: needle, cornerRadius: 0.75), with: .color(Theme.inkBright))
        }
        .frame(minWidth: ToolsMetrics.scrubPointsPerBPM * 8, maxWidth: ToolsMetrics.scrubPointsPerBPM * 26)
        .frame(height: Theme.Spacing.m)
        .accessibilityHidden(true)
    }
}

/// A wide pad to tap the tempo on. It answers on touch-down with a ripple from the fingertip.
private struct TapTempoPad: View {
    private struct Ripple: Identifiable {
        let id = UUID()
        let point: CGPoint
    }

    let tap: () -> Void
    @State private var touch: CGPoint?
    @State private var ripples: [Ripple] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        Text("Tap tempo")
            .repsText(.callout)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(touch == nil ? Theme.muted : Theme.inkBright)
            .animation(.easeOut(duration: touch == nil ? 0.38 : 0.02), value: touch == nil)
            .padding(.horizontal, Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: ToolsMetrics.tapPadHeight)
            .background(Theme.body, in: shape)
            .overlay {
                ForEach(ripples) { ripple in
                    RippleRing(reduceMotion: reduceMotion).position(ripple.point)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(touch == nil ? Theme.border : Theme.borderStrong, lineWidth: Theme.Stroke.hairline))
            .contentShape(shape)
            .hoverEffect(.highlight)
            .pressResponse(touch != nil, haptic: .tap)
            .gesture(TouchDown(onDown: { touch = $0 }, onUp: { touch = nil }))
            .onChange(of: touch) { old, new in
                guard old == nil, let new else { return }
                land(at: new)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Tap tempo")
            .accessibilityHint("Tap in time to set the tempo")
            .accessibilityAction(.default, tap)
    }

    private func land(at point: CGPoint) {
        tap()
        let ripple = Ripple(point: point)
        ripples.append(ripple)
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            ripples.removeAll { $0.id == ripple.id }
        }
    }
}

private struct RippleRing: View {
    let reduceMotion: Bool
    @State private var spread = false

    var body: some View {
        Circle()
            .strokeBorder(Theme.inkBright, lineWidth: Theme.Stroke.focus)
            .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
            .scaleEffect(reduceMotion ? 1 : (spread ? 5 : 0.4))
            .opacity(spread ? 0 : 0.8)
            .onAppear {
                withAnimation(.easeOut(duration: 0.55)) { spread = true }
            }
            .allowsHitTesting(false)
    }
}
