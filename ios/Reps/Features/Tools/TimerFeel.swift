import SwiftUI

/// A short spell during which the wave is kept flowing regardless of the clock: the swell a
/// finished session leaves before the line goes still.
struct PatternSweep: Equatable {
    let start: Date
    let duration: TimeInterval

    static func finishing(at date: Date) -> PatternSweep { PatternSweep(start: date, duration: ToolsMotion.flourish) }

    var remaining: TimeInterval { duration - Date().timeIntervalSince(start) }
}

/// A one-off scale the numerals settle from: under 1 as a timer is set in motion, over 1 as it lands.
struct TimerSettle: Equatable {
    var count = 0
    var from = 1.0
    /// Sessions that have landed; each one swells the wave once.
    var landings = 0
}

/// What a timer face needs to feel its four moments apart: start (the numerals spring out as the
/// wave swells from flat), pause (everything holds), resume (a smaller spring) and finish (the
/// numerals land and the wave swells once before going still).
struct TimerMoments: ViewModifier {
    @Binding var sweep: PatternSweep?
    @Binding var settle: TimerSettle
    @Environment(SessionClock.self) private var clock

    func body(content: Content) -> some View {
        let finish = SessionCompanion.shared.lastFinish
        content
            .linksSessionCompanion()
            .onChange(of: clock.timer) { old, new in
                guard let new else { return }
                if old == nil {
                    settle = TimerSettle(count: settle.count + 1, from: 0.94, landings: settle.landings)
                } else if old?.isRunning == false, new.isRunning {
                    settle = TimerSettle(count: settle.count + 1, from: 0.97, landings: settle.landings)
                }
            }
            .onChange(of: finish?.id) { _, id in
                guard id != nil, let finish else { return }
                sweep = .finishing(at: finish.at)
                settle = TimerSettle(count: settle.count + 1, from: 1.07, landings: settle.landings + 1)
            }
            .task(id: sweep) {
                guard let current = sweep else { return }
                if current.remaining > 0 { try? await Task.sleep(for: .seconds(current.remaining)) }
                if !Task.isCancelled, sweep == current { sweep = nil }
            }
    }
}

extension View {
    func timerMoments(sweep: Binding<PatternSweep?>, settle: Binding<TimerSettle>) -> some View {
        modifier(TimerMoments(sweep: sweep, settle: settle))
    }

    /// Plays `settle` on the numerals; Reduce Motion keeps them still.
    func settles(_ settle: TimerSettle, reduceMotion: Bool) -> some View {
        keyframeAnimator(initialValue: 1.0, trigger: settle.count) { content, scale in
            content.scaleEffect(reduceMotion ? 1 : scale)
        } keyframes: { _ in
            SpringKeyframe(settle.from, duration: 0.12, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.6, spring: .bouncy)
        }
    }
}

/// The wave on every timer face: flows with the running clock, rests as a calm line when paused
/// or idle, carries countdown progress as a bead, and swells once when a session lands.
struct TimerWave: View {
    /// The kind the face shows when idle; an idle countdown rests its bead at the start.
    let kind: SessionClock.Kind
    var sweep: PatternSweep?
    var landings = 0

    @Environment(SessionClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let companion = SessionCompanion.shared
        let finish = clock.timer == nil ? companion.lastFinish : nil
        let running = clock.isRunning
        let idleCountdown = clock.timer == nil && finish == nil && kind == .countdown
        let level = clock.timer == nil && finish == nil ? ToolsMetrics.idlePatternOpacity : 1
        let clock = clock
        ZStack {
            FlowWave(isActive: running || sweep != nil,
                     seconds: { date in
                         guard let finish else { return clock.elapsed(at: date) }
                         return finish.patternSeconds + min(ToolsMotion.flourish, max(0, date.timeIntervalSince(finish.at)))
                     },
                     progress: { date in
                         if let finish { return finish.progress }
                         return clock.progress(at: date) ?? (idleCountdown ? 0 : nil)
                     })
                // Wave time jumps when a summary clears; a new identity cross-fades instead.
                .id(companion.epoch)
                .transition(.opacity)
        }
        .keyframeAnimator(initialValue: 1.0, trigger: landings) { content, swell in
            content.scaleEffect(x: 1, y: reduceMotion ? 1 : swell)
        } keyframes: { _ in
            SpringKeyframe(1.5, duration: 0.25, spring: .smooth)
            SpringKeyframe(1.0, duration: 0.8, spring: .smooth)
        }
        .opacity(level)
        .animation(.easeInOut(duration: 0.5), value: companion.epoch)
        .animation(ToolsMotion.settle, value: level)
    }
}

/// Sideways drag on the idle countdown numerals: one minute per detent, right is longer.
/// Shows the draft through `minutes` and writes `clock.timerMinutes` when the finger lifts.
struct MinuteScrub: ViewModifier {
    let isEnabled: Bool
    @Binding var minutes: Int?
    /// Set while a scrub is in flight and briefly after, so an enclosing tap can ignore it.
    @Binding var didScrub: Bool

    @Environment(SessionClock.self) private var clock
    @State private var origin: (minutes: Int, x: CGFloat)?

    func body(content: Content) -> some View {
        content.gesture(HorizontalScrub(isEnabled: isEnabled, onChange: scrub, onEnd: finish))
    }

    private func scrub(_ x: CGFloat) {
        if origin == nil {
            origin = (clock.timerMinutes, x)
            didScrub = true
            Haptics.shared.select()
        }
        guard let origin else { return }
        let range = DevicePrefs.timerMinutesRange
        let steps = Int(((x - origin.x) / ToolsMetrics.scrubPointsPerMinute).rounded())
        let next = min(range.upperBound, max(range.lowerBound, origin.minutes + steps))
        guard next != (minutes ?? origin.minutes) else { return }
        minutes = next
        Haptics.shared.stepTick(intensity: next % 5 == 0 ? 0.9 : 0.4)
    }

    /// Runs on lift and on cancellation, so a touch the system takes away cannot strand a draft.
    private func finish() {
        guard origin != nil else { return }
        origin = nil
        if let minutes, clock.timer == nil, clock.timerMinutes != minutes { clock.timerMinutes = minutes }
        minutes = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { didScrub = false }
    }
}

extension View {
    func scrubsMinutes(_ minutes: Binding<Int?>, didScrub: Binding<Bool>, isEnabled: Bool) -> some View {
        modifier(MinuteScrub(isEnabled: isEnabled, minutes: minutes, didScrub: didScrub))
    }
}
