import SwiftUI

/// Shared body of the stopwatch and practice timer cards: song line, rolling clock, dot strip,
/// start/pause and finish. Both cards drive the one app-wide `SessionClock`, and both show
/// whichever timer is running, as the web does.
struct TimerControls: View {
    /// Draws the card title beside the clock instead of above it (web ≤560px `.jr-live`).
    struct InlineHeader {
        let title: String
        let icon: RepsIcon
    }

    let kind: SessionClock.Kind
    let songID: String
    let songTitle: String
    var inlineHeader: InlineHeader?

    @Environment(SessionClock.self) private var clock
    @Environment(\.openTimerFocus) private var openTimerFocus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sweep: PatternSweep?
    @State private var settle = TimerSettle()
    @State private var scrubMinutes: Int?
    @State private var didScrub = false

    static func title(for kind: SessionClock.Kind) -> String {
        kind == .stopwatch ? "Session stopwatch" : "Practice timer"
    }

    var body: some View {
        let finish = SessionCompanion.shared.lastFinish
        VStack(spacing: Theme.Spacing.m) {
            if let inlineHeader {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: Theme.Spacing.s) {
                        VStack(alignment: .leading, spacing: 0) {
                            SectionHeader(title: inlineHeader.title, icon: inlineHeader.icon)
                            statusLine(finish, alignment: .leading)
                        }
                        clockText(finish).fixedSize()
                    }
                    VStack(spacing: Theme.Spacing.s) {
                        SectionHeader(title: inlineHeader.title, icon: inlineHeader.icon)
                        statusLine(finish, alignment: .center)
                        clockText(finish)
                    }
                }
            } else {
                statusLine(finish, alignment: .center)
                clockText(finish)
            }
            wave
            buttons
        }
        // A fixed height offer would let the scalable numerals take the squeeze for the whole card.
        .fixedSize(horizontal: false, vertical: true)
        .timerMoments(sweep: $sweep, settle: $settle)
    }

    // MARK: Song / summary line

    private func statusLine(_ finish: SessionCompanion.Finish?, alignment: Alignment) -> some View {
        let title = clock.timer?.songTitle ?? songTitle
        return ZStack(alignment: alignment) {
            if let finish {
                HStack(spacing: Theme.Spacing.xs + 1) {
                    RepsIconView(.check, size: Theme.Size.iconSmall)
                    Text(finish.summary)
                }
                .foregroundStyle(Theme.inkBright)
                .transition(ToolsMotion.swap(reduceMotion))
                .id(finish.id)
                .accessibilityElement(children: .combine)
            } else {
                Text(clock.isPaused ? "Paused · \(title)" : title)
                    .foregroundStyle(Theme.muted)
                    .transition(ToolsMotion.swap(reduceMotion))
                    .id(clock.isPaused)
            }
        }
        .repsText(.callout)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: alignment)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: finish?.id)
        .animation(Theme.Motion.fade, value: clock.isPaused)
    }

    // MARK: Clock

    /// The numerals: tap to open the full-screen timer; while idle on a countdown, drag sideways
    /// to change the session length.
    private func clockText(_ finish: SessionCompanion.Finish?) -> some View {
        let shownKind = finish?.kind ?? clock.kind ?? kind
        let idleCountdown = clock.timer == nil && kind == .countdown
        return Button {
            if didScrub { didScrub = false } else { openTimerFocus?() }
        } label: {
            TimelineView(.periodic(from: clock.tickAnchor, by: 1)) { context in
                let seconds = scrubMinutes.map { $0 * 60 } ?? finish?.displaySeconds
                    ?? clock.faceSeconds(at: context.date, idleKind: kind)
                let closing = finish == nil && clock.timer?.deadline != nil && (1...10).contains(seconds)
                RollingClockText(seconds: seconds, countsDown: shownKind == .countdown && scrubMinutes == nil)
                    .accessibilityLabel(shownKind == .stopwatch ? "Elapsed practice time" : "Time remaining")
                    .accessibilityValue(PracticeStats.formatDuration(seconds))
                    .keyframeAnimator(initialValue: 1.0, trigger: closing ? seconds : 0) { content, scale in
                        content.scaleEffect(reduceMotion ? 1 : scale)
                    } keyframes: { _ in
                        SpringKeyframe(closing ? 1.04 : 1, duration: 0.08, spring: .snappy)
                        SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                    }
            }
            .foregroundStyle(Theme.inkBright)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .breathing(clock.isPaused)
            .settles(settle, reduceMotion: reduceMotion)
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .none))
        .scrubsMinutes($scrubMinutes, didScrub: $didScrub, isEnabled: idleCountdown && finish == nil)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityHint("Opens the full-screen timer")
        .accessibilityActions {
            if idleCountdown {
                Button("One minute longer") { clock.timerMinutes += 1 }
                Button("One minute shorter") { clock.timerMinutes -= 1 }
            }
        }
    }

    // MARK: Wave

    private var wave: some View {
        TimerWave(kind: kind, sweep: sweep, landings: settle.landings)
            .frame(height: inlineHeader == nil ? ToolsMetrics.waveHeight : ToolsMetrics.waveHeightCompact)
    }

    // MARK: Buttons

    private var buttons: some View {
        let timer = clock.timer
        let running = timer?.isRunning ?? false
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.s - 2))
        return layout {
            Button(action: toggle) {
                HStack(spacing: Theme.Spacing.s - 1) {
                    ZStack {
                        RepsIconView(running ? .pause : .play, size: 16)
                            .id(running)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                    }
                    Text(timer == nil ? "Start session" : running ? "Pause timer" : "Resume timer")
                        .contentTransition(.interpolate)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransportButtonStyle(kind: .primary))
            if timer != nil {
                Button { clock.finish() } label: {
                    HStack(spacing: Theme.Spacing.xs + 2) {
                        RepsIconView(.stop, size: 14)
                        Text("Finish")
                    }
                    .frame(maxWidth: stacked ? .infinity : nil)
                }
                .buttonStyle(TransportButtonStyle(kind: .secondary))
                .accessibilityLabel("Finish and save session")
                .transition(reduceMotion ? .opacity : .scale(scale: 0.5, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.morph, value: timer == nil)
        .animation(reduceMotion ? Theme.Motion.fade : Theme.Motion.reflow, value: running)
    }

    private func toggle() {
        if clock.timer == nil { SessionCompanion.shared.dismissFinish() }
        clock.toggle(kind: kind, songID: songID, songTitle: songTitle)
    }
}

/// A brief bright edge on a timer card as a session lands, so a finished countdown is seen
/// as well as felt.
struct CompletionGlow: ViewModifier {
    @State private var count = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.borderBright, lineWidth: Theme.Stroke.hairline)
                    .phaseAnimator([0.0, 1.0, 0.0], trigger: count) { shape, opacity in
                        shape.opacity(opacity)
                    } animation: { opacity in
                        opacity == 1 ? .easeOut(duration: 0.14) : .easeOut(duration: 1.3)
                    }
                    .allowsHitTesting(false)
            }
            .onChange(of: SessionCompanion.shared.lastFinish?.id) { _, id in
                if id != nil { count += 1 }
            }
    }
}

extension View {
    func completionGlow() -> some View { modifier(CompletionGlow()) }
}
