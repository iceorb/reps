import SwiftUI

extension EnvironmentValues {
    /// Opens the full-screen timer for the card this view sits in; nil outside a timer card.
    @Entry var openTimerFocus: (() -> Void)?
}

/// Makes a timer card the source of the full-screen timer: the card zooms open into
/// `TimerFocusView` and a drag down (or pinch) brings it back.
struct TimerFocusHost: ViewModifier {
    let kind: SessionClock.Kind
    let songID: String
    let songTitle: String

    @State private var isPresented = false
    @Namespace private var zoom

    func body(content: Content) -> some View {
        content
            .environment(\.openTimerFocus) { isPresented = true }
            .matchedTransitionSource(id: kind, in: zoom)
            .fullScreenCover(isPresented: $isPresented) {
                TimerFocusView(kind: kind, songID: songID, songTitle: songTitle)
                    .smartPracticeCorner()
                    // Measured inside the cover: it fills the window even when the card sat beside a sidebar.
                    .measuresLayoutClass()
                    .navigationTransition(.zoom(sourceID: kind, in: zoom))
            }
            #if DEBUG
            .onAppear { if UserDefaults.standard.bool(forKey: "RepsToolsFocus") { isPresented = true } }
            #endif
    }
}

extension View {
    func timerFocus(kind: SessionClock.Kind, songID: String, songTitle: String) -> some View {
        modifier(TimerFocusHost(kind: kind, songID: songID, songTitle: songTitle))
    }
}

/// The expand affordance in a timer card's header.
struct TimerFocusButton: View {
    @Environment(\.openTimerFocus) private var open

    var body: some View {
        Button { open?() } label: { RepsIconView(.expand, size: 17) }
            .buttonStyle(.repsIcon)
            .accessibilityLabel("Full-screen timer")
    }
}

/// The immersive timer: giant rolling numerals over a living field of the wave, with
/// floating glass controls. It is another face of the one `SessionClock`, so the card and the
/// tab bar accessory stay in step with it.
struct TimerFocusView: View {
    let kind: SessionClock.Kind
    let songID: String
    let songTitle: String

    @Environment(SessionClock.self) private var clock
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowControlsInset) private var windowControls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @State private var sweep: PatternSweep?
    @State private var settle = TimerSettle()
    @State private var scrubMinutes: Int?
    @State private var didScrub = false
    @State private var refusals = 0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let finish = SessionCompanion.shared.lastFinish
            let fieldHeight = size.height * ToolsMetrics.focusFieldShare
            ZStack(alignment: .bottom) {
                Theme.stage.ignoresSafeArea()
                field(finish)
                    .frame(height: fieldHeight + proxy.safeAreaInsets.bottom)
                    .padding(.bottom, -proxy.safeAreaInsets.bottom)
                    .padding(.horizontal, -max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing))
                VStack(spacing: 0) {
                    topBar(finish)
                    readout(size: size, finish: finish)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    controls(width: size.width, finish: finish)
                        .padding(.bottom, Theme.Spacing.l)
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.s)
            }
        }
        #if DEBUG
        .frame(maxWidth: Self.debugWidth, maxHeight: Self.debugHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.debugWidth == nil && Self.debugHeight == nil ? Theme.stage : Theme.panelRaised)
        #endif
        .background(Theme.stage)
        .presentationBackground(Theme.stage)
        .timerMoments(sweep: $sweep, settle: $settle)
    }

    #if DEBUG
    /// `-RepsToolsFocusWidth 320 -RepsToolsFocusHeight 400` letterboxes the view to a split-pane size.
    private static let debugWidth = debugSize("RepsToolsFocusWidth")
    private static let debugHeight = debugSize("RepsToolsFocusHeight")

    private static func debugSize(_ key: String) -> CGFloat? {
        let value = UserDefaults.standard.double(forKey: key)
        return value > 0 ? CGFloat(value) : nil
    }
    #endif

    private var shownKind: SessionClock.Kind { SessionCompanion.shared.lastFinish?.kind ?? clock.kind ?? kind }

    // MARK: Top bar

    private func topBar(_ finish: SessionCompanion.Finish?) -> some View {
        ZStack {
            Text(TimerControls.title(for: shownKind))
                .repsText(.eyebrow)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button { dismiss() } label: {
                    RepsIconView(.shrink, size: 17)
                        .foregroundStyle(Theme.ink)
                        .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.reps(.bare, haptic: .tap))
                .accessibilityLabel("Close full-screen timer")
                .padding(.leading, max(0, windowControls.width - Theme.Spacing.l))
                Spacer()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Readout

    private func readout(size: CGSize, finish: SessionCompanion.Finish?) -> some View {
        // Five condensed glyphs are about 2.2 em wide; the numerals fill the width until height runs short.
        let fontSize = max(44, min((size.width - 2 * Theme.Spacing.xxl) / 2.2, size.height * 0.27))
        let title = clock.timer?.songTitle ?? songTitle
        return VStack(spacing: Theme.Spacing.s) {
            ZStack {
                if let finish {
                    HStack(spacing: Theme.Spacing.xs + 2) {
                        RepsIconView(.check, size: Theme.Size.icon)
                        Text(finish.completed ? "Time's up" : "Session logged")
                    }
                    .repsText(.title)
                    .foregroundStyle(Theme.inkBright)
                    .transition(ToolsMotion.swap(reduceMotion))
                    .id(finish.id)
                } else {
                    Text(clock.isPaused ? "Paused · \(title)" : title)
                        .repsText(.body)
                        .foregroundStyle(Theme.muted)
                        .transition(ToolsMotion.swap(reduceMotion))
                        .id(clock.isPaused)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: finish?.id)
            .animation(Theme.Motion.fade, value: clock.isPaused)

            numerals(fontSize: fontSize, finish: finish)

            ZStack {
                if let finish {
                    Text("\(finish.loggedText) · \(finish.songTitle)")
                        .repsText(.body)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .transition(ToolsMotion.swap(reduceMotion))
                }
            }
            .frame(minHeight: Theme.Spacing.xxl)
            .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: finish?.id)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.bottom, size.height * ToolsMetrics.focusFieldShare * 0.5)
    }

    private func numerals(fontSize: CGFloat, finish: SessionCompanion.Finish?) -> some View {
        let idleCountdown = clock.timer == nil && kind == .countdown && finish == nil
        return TimelineView(.periodic(from: clock.tickAnchor, by: 1)) { context in
            let seconds = scrubMinutes.map { $0 * 60 } ?? finish?.displaySeconds
                ?? clock.faceSeconds(at: context.date, idleKind: kind)
            let closing = finish == nil && clock.timer?.deadline != nil && (1...10).contains(seconds)
            Text(PracticeStats.clockText(seconds))
                .font(Font.custom(Typography.condensedPostScript, fixedSize: fontSize).monospacedDigit())
                .tracking(RepsTextStyle.numeralHero.trackingEm * fontSize)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: shownKind == .countdown && scrubMinutes == nil))
                .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: seconds)
                .keyframeAnimator(initialValue: 1.0, trigger: closing ? seconds : 0) { content, scale in
                    content.scaleEffect(reduceMotion ? 1 : scale)
                } keyframes: { _ in
                    SpringKeyframe(closing ? 1.03 : 1, duration: 0.08, spring: .snappy)
                    SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                }
                .accessibilityLabel(shownKind == .stopwatch ? "Elapsed practice time" : "Time remaining")
                .accessibilityValue(PracticeStats.formatDuration(seconds))
                .accessibilityAddTraits(.updatesFrequently)
        }
        .foregroundStyle(Theme.inkBright)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .frame(maxWidth: .infinity)
        .breathing(clock.isPaused)
        .settles(settle, reduceMotion: reduceMotion)
        .contentShape(Rectangle())
        .scrubsMinutes($scrubMinutes, didScrub: $didScrub, isEnabled: idleCountdown)
    }

    // MARK: Wave field

    private func field(_ finish: SessionCompanion.Finish?) -> some View {
        TimerWave(kind: kind, sweep: sweep, landings: settle.landings)
    }

    // MARK: Controls

    private func controls(width: CGFloat, finish: SessionCompanion.Finish?) -> some View {
        let timer = clock.timer
        let running = timer?.isRunning ?? false
        let roomy = width >= Theme.Layout.regularMinWidth * 0.7
        let adjustable = shownKind == .countdown && finish == nil && timer?.drill == nil
        return GlassEffectContainer(spacing: Theme.Spacing.s) {
            HStack(spacing: roomy ? Theme.Spacing.m : Theme.Spacing.s) {
                if adjustable { adjustButton(-1) }
                Button(action: toggle) {
                    HStack(spacing: Theme.Spacing.s) {
                        ZStack {
                            RepsIconView(running ? .pause : .play, size: 18)
                                .id(running)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                        }
                        Text(timer == nil ? "Start session" : running ? "Pause" : "Resume")
                            .repsText(.button)
                            .contentTransition(.interpolate)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .frame(maxWidth: roomy ? 240 : .infinity, minHeight: ToolsMetrics.focusControl)
                    .glassEffect(.regular.tint(Theme.primaryFill).interactive(), in: Capsule())
                    .glassEffectID("primary", in: glass)
                }
                .buttonStyle(.reps(.bare, haptic: .none))
                if timer != nil {
                    Button { clock.finish() } label: {
                        HStack(spacing: Theme.Spacing.s - 1) {
                            RepsIconView(.stop, size: 15)
                            if roomy { Text("Finish").repsText(.button) }
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, roomy ? Theme.Spacing.xl : 0)
                        .frame(minWidth: ToolsMetrics.focusControl, minHeight: ToolsMetrics.focusControl)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .glassEffectID("finish", in: glass)
                    }
                    .buttonStyle(.reps(.bare, haptic: .none))
                    .accessibilityLabel("Finish and save session")
                }
                if adjustable { adjustButton(1) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.morph, value: timer == nil)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.morph, value: adjustable)
        .animation(reduceMotion ? Theme.Motion.fade : Theme.Motion.reflow, value: running)
    }

    private func adjustButton(_ minutes: Int) -> some View {
        Button { adjust(minutes) } label: {
            VStack(spacing: 0) {
                Text(minutes > 0 ? "+\(minutes)" : "−\(-minutes)").repsText(.title)
                Text("min").repsText(.caption)
            }
            .foregroundStyle(Theme.ink)
            .frame(width: ToolsMetrics.focusControl, height: ToolsMetrics.focusControl)
            .glassEffect(.regular.interactive(), in: Circle())
            .glassEffectID(minutes, in: glass)
        }
        .buttonStyle(.reps(.bare, haptic: .none))
        .keyframeAnimator(initialValue: 0.0, trigger: refusals) { content, x in
            content.offset(x: reduceMotion ? 0 : x)
        } keyframes: { _ in
            SpringKeyframe(minutes > 0 ? 6.0 : -6.0, duration: 0.07, spring: .snappy)
            SpringKeyframe(0.0, duration: 0.4, spring: .init(duration: 0.3, bounce: 0.7))
        }
        .accessibilityLabel(minutes > 0 ? "Add one minute" : "Remove one minute")
    }

    /// ±1 min: the next session's length while idle, the running countdown's remaining time otherwise.
    private func adjust(_ minutes: Int) {
        let landed: Bool
        if clock.timer == nil {
            let next = clock.timerMinutes + minutes
            landed = DevicePrefs.timerMinutesRange.contains(next)
            if landed { clock.timerMinutes = next }
        } else {
            landed = clock.adjustCountdown(by: TimeInterval(minutes * 60))
        }
        if landed {
            Haptics.shared.stepTick(intensity: 0.7)
        } else {
            Haptics.shared.warning()
            refusals += 1
        }
    }

    private func toggle() {
        if clock.timer == nil { SessionCompanion.shared.dismissFinish() }
        clock.toggle(kind: kind, songID: songID, songTitle: songTitle)
    }
}
