import SwiftUI

/// Full-screen tuner: an arc that shows how far the plucked string is from its note, the note
/// itself, a strobe that stands still in tune, and the six strings to tick off.
struct TunerView: View {
    @State private var timerOwner = UUID()
    @State private var model: TunerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowControlsInset) private var windowControls

    private static let pegSize: CGFloat = 50
    private static let maxMeter: CGFloat = 640
    private static let strobeHeight: CGFloat = 54
    private static let holder = "tuner"

    init(tuning: GuitarTuning) {
        _model = State(initialValue: TunerModel(tuning: tuning))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let sideBySide = size.width > size.height && size.height < 560
            VStack(spacing: 0) {
                topBar
                switch model.engine.state {
                case .denied:
                    notice("Reps needs the microphone to hear your guitar.",
                           detail: "Turn on Microphone for Reps in Settings. Nothing is recorded.",
                           action: "Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                case .unavailable:
                    notice("The microphone is not available right now.",
                           detail: "Another app may be using it. Close that app, then try again.",
                           action: "Try again") { Task { await model.engine.start() } }
                case .idle, .starting, .listening:
                    if sideBySide {
                        HStack(spacing: Theme.Spacing.xxl) {
                            VStack(spacing: Theme.Spacing.s) {
                                meter(width: min(size.width * 0.46, Self.maxMeter, max(220, size.height * 0.95)))
                                strobe
                            }
                            VStack(spacing: Theme.Spacing.l) {
                                readout
                                strings
                                footer
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        Spacer(minLength: Theme.Spacing.s)
                        meter(width: min(size.width - Theme.Spacing.l * 2, Self.maxMeter, max(230, (size.height - 380) * 1.4)))
                        readout
                            .padding(.top, Theme.Spacing.xs)
                        strobe
                            .padding(.top, Theme.Spacing.l)
                        // Keeps the strings near the meter on a tall screen instead of at the far edge.
                        Spacer(minLength: Theme.Spacing.s)
                            .frame(maxHeight: Theme.Spacing.xxxl * 2)
                        strings
                        footer
                            .padding(.top, Theme.Spacing.m)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.stage.ignoresSafeArea())
        .presentationBackground(Theme.stage)
        .task { await listen() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await listen() } } else { model.engine.stop() }
        }
        .onAppear {
            KeepAwake.set(true, for: Self.holder)
            // The microphone would hear the recording.
            MusicPlayer.shared.suspend(for: Self.holder)
        }
        .onDisappear {
            model.engine.stop()
            SmartPracticeTimer.shared.tuner(false, owner: timerOwner)
            KeepAwake.set(false, for: Self.holder)
            MusicPlayer.shared.resume(for: Self.holder)
        }
    }

    private func listen() async {
        SmartPracticeTimer.shared.tuner(true, owner: timerOwner)
        #if DEBUG
        if let demo = DebugLaunch.string("RepsTuner"), demo != "live" {
            if demo == "locked" { model.lockedString = 1 }
            await model.runDemo(demo)
            return
        }
        #endif
        await model.engine.start()
    }

    // MARK: Top bar

    private var topBar: some View {
        ZStack {
            VStack(spacing: Theme.Spacing.xxs) {
                Text("Tuner")
                    .repsText(.eyebrow)
                    .foregroundStyle(Theme.muted)
                    .accessibilityAddTraits(.isHeader)
                Text(model.tuning.name + " · " + model.tuning.summary)
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            HStack {
                Button { dismiss() } label: {
                    RepsIconView(.shrink, size: 17)
                        .foregroundStyle(Theme.ink)
                        .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.reps(.bare, haptic: .tap))
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close tuner")
                .padding(.leading, max(0, windowControls.width - Theme.Spacing.l))
                Spacer()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Meter

    private func meter(width: CGFloat) -> some View {
        let heroSize = min(width * 0.44, 172)
        let height = max(TunerGaugeGeometry.height(width: width), TunerGaugeGeometry.crownClearance + heroSize * 1.12)
        return ZStack(alignment: .top) {
            TunerGauge(cents: model.isHearing ? model.reading?.cents : nil, isInTune: model.reading?.isInTune == true)
            hero(size: heroSize)
                .padding(.top, TunerGaugeGeometry.crownClearance)
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tuner reading")
        .accessibilityValue(spokenReading)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func hero(size: CGFloat) -> some View {
        let note = model.reading?.heard
        let lit = model.isHearing
        let inTune = lit && model.reading?.isInTune == true
        return ZStack {
            LockPulse(trigger: model.lockCount, size: size * 1.15)
            if let note {
                HStack(alignment: .top, spacing: size * 0.03) {
                    Text(note.letter)
                        .font(.custom(Typography.condensedPostScript, fixedSize: size))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(note.accidental.isEmpty ? " " : note.accidental)
                            .font(.system(size: size * 0.3, weight: .medium))
                            .padding(.top, size * 0.12)
                        Spacer(minLength: 0)
                        Text("\(note.octave)")
                            .font(.custom(Typography.condensedPostScript, fixedSize: size * 0.26))
                            .foregroundStyle(Theme.muted)
                            .padding(.bottom, size * 0.14)
                    }
                    .frame(width: size * 0.26, alignment: .leading)
                }
                // The side column sits right of the letter; shifting by half of it centres the letter.
                .offset(x: size * 0.145)
                .foregroundStyle(Theme.inkBright)
                .opacity(lit ? 1 : 0.32)
                .scaleEffect(inTune && !reduceMotion ? 1.05 : 1)
                .shadow(color: Theme.Wave.line.opacity(inTune ? 0.45 : 0), radius: 22)
                .id(note.midi)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
            } else {
                RepsIconView(.tuner, size: size * 0.34)
                    .foregroundStyle(Theme.borderStrong)
                    .transition(.opacity)
            }
        }
        .frame(height: size * 1.12)
        .animation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion), value: inTune)
        .animation(Theme.Motion.fade, value: note)
        .animation(Theme.Motion.fade, value: lit)
    }

    private var readout: some View {
        let inTune = model.isHearing && model.reading?.isInTune == true
        return VStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                if inTune {
                    RepsIconView(.check, size: 17).transition(.scale.combined(with: .opacity))
                }
                Text(model.hint)
                    .repsText(.title)
                    .contentTransition(.interpolate)
            }
            .foregroundStyle(model.isHearing ? Theme.inkBright : Theme.muted)
            Text(model.detail)
                .repsText(.callout)
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
        }
        .animation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion), value: inTune)
        .animation(Theme.Motion.fade, value: model.hint)
        .accessibilityHidden(true)
    }

    private var strobe: some View {
        TunerStrobe(cents: model.isHearing ? model.reading?.cents : nil,
                    isInTune: model.reading?.isInTune == true,
                    level: model.reading?.level ?? 0)
            .frame(maxWidth: Self.maxMeter)
            .frame(height: Self.strobeHeight)
    }

    private var spokenReading: String {
        guard let reading = model.reading, model.isHearing else { return model.hint }
        return "\(reading.heard.spoken) \(reading.heard.octave), \(model.hint), \(model.detail)"
    }

    // MARK: Strings

    private var strings: some View {
        HStack(spacing: 0) {
            ForEach(model.tuning.strings.indices, id: \.self) { index in
                peg(index)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: Self.maxMeter)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Strings, low to high")
    }

    private func peg(_ index: Int) -> some View {
        let note = model.tuning.strings[index]
        let isActive = model.isHearing && model.reading?.string == index
        let isTuned = model.tuned.contains(index)
        let isLocked = model.lockedString == index
        let isSounding = model.toneString == index
        return Button { model.playTone(index) } label: {
            VStack(spacing: Theme.Spacing.xs + 2) {
                Text(note.name)
                    .repsText(.title)
                    .foregroundStyle(isTuned ? Theme.onPrimary : isActive ? Theme.inkBright : Theme.ink)
                    .frame(width: Self.pegSize, height: Self.pegSize)
                    .background(isTuned ? Theme.primaryFill : isActive ? Theme.panelRaised : Theme.panel, in: Circle())
                    .overlay(Circle().strokeBorder(isActive || isLocked ? Theme.borderBright : Theme.border,
                                                   lineWidth: isLocked ? Theme.Stroke.focus : Theme.Stroke.hairline))
                    .overlay(alignment: .bottomTrailing) {
                        if isTuned {
                            RepsIconView(.check, size: 11)
                                .foregroundStyle(Theme.onPrimary)
                                .padding(3)
                                .background(Theme.inkBright, in: Circle())
                                .overlay(Circle().strokeBorder(Theme.stage, lineWidth: 2))
                                .offset(x: 4, y: 4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .scaleEffect((isActive || isSounding) && !reduceMotion ? 1.1 : 1)
                    .background {
                        // A ring leaves the peg while its note rings.
                        if isSounding, !reduceMotion {
                            Circle()
                                .stroke(Theme.Wave.line, lineWidth: 1.5)
                                .phaseAnimator([0.0, 1.0]) { ring, phase in
                                    ring.scaleEffect(1 + 0.55 * phase).opacity(0.7 * (1 - phase))
                                } animation: { _ in .easeOut(duration: 0.9) }
                        }
                    }
                Group {
                    if isLocked {
                        RepsIconView(.pin, size: 12)
                    } else {
                        Text("\(model.tuning.strings.count - index)").repsText(.caption).monospacedDigit()
                    }
                }
                .foregroundStyle(isLocked ? Theme.inkBright : Theme.muted)
                .frame(height: 16)
            }
            .frame(minWidth: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .select))
        .animation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion), value: isActive)
        .animation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion), value: isSounding)
        .animation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion), value: isTuned)
        .animation(Theme.Motion.fade, value: isLocked)
        .accessibilityLabel("String \(model.tuning.strings.count - index), \(note.spoken)")
        .accessibilityValue([isTuned ? "in tune" : nil, isLocked ? "staying on this string" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Plays the note and stays on this string")
        .accessibilityAddTraits(isLocked ? .isSelected : [])
    }

    private var footer: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text(model.footer)
                .repsText(.caption)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            if model.lockedString != nil {
                Chip(title: "Follow any string", isSelected: true) { model.lockedString = nil }
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.fade, value: model.footer)
    }

    // MARK: Notices

    private func notice(_ title: String, detail: String, action: String, perform: @escaping () -> Void) -> some View {
        VStack(spacing: Theme.Spacing.l) {
            RepsIconView(.tuner, size: Theme.Size.iconButton)
                .foregroundStyle(Theme.muted)
            VStack(spacing: Theme.Spacing.s) {
                Text(title)
                    .repsText(.title)
                    .foregroundStyle(Theme.inkBright)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .repsText(.callout)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action, action: perform).buttonStyle(.repsPrimary)
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A ring that opens out from the note each time a string settles in tune.
private struct LockPulse: View {
    let trigger: Int
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Ring {
        var scale = 0.7
        var opacity = 0.0
    }

    var body: some View {
        if !reduceMotion {
            KeyframeAnimator(initialValue: Ring(), trigger: trigger) { ring in
                Circle()
                    .strokeBorder(Theme.Wave.line, lineWidth: 2)
                    .frame(width: size, height: size)
                    .scaleEffect(ring.scale)
                    .opacity(ring.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(0.7, duration: 0.01)
                    CubicKeyframe(1.45, duration: 0.7)
                }
                KeyframeTrack(\.opacity) {
                    CubicKeyframe(0.55, duration: 0.05)
                    CubicKeyframe(0, duration: 0.66)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The Practice header's way into the tuner; the button zooms open into it.
struct TunerButton: View {
    let tuning: GuitarTuning
    @State private var isPresented = false
    @Namespace private var zoom

    var body: some View {
        Button { isPresented = true } label: {
            Label { Text("Tune") } icon: { RepsIconView(.tuner, size: 17) }
        }
        .buttonStyle(.repsPrimary)
        .accessibilityLabel("Tuner")
        .accessibilityValue(tuning.name + " tuning")
        .matchedTransitionSource(id: "tuner", in: zoom)
        .fullScreenCover(isPresented: $isPresented) {
            TunerView(tuning: tuning)
                .smartPracticeCorner()
                .measuresLayoutClass()
                .navigationTransition(.zoom(sourceID: "tuner", in: zoom))
        }
        #if DEBUG
        .onAppear { if DebugLaunch.string("RepsTuner") != nil { isPresented = true } }
        #endif
    }
}
