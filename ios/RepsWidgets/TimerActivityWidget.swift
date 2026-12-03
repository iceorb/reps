import ActivityKit
import SwiftUI
import WidgetKit

/// The practice timer on the Lock Screen and in the Dynamic Island. Running time is drawn by
/// the system from dates, so it ticks while the app is suspended.
struct TimerActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerActivityBanner(face: TimerActivityFace(context))
                .activityBackgroundTint(Theme.stage)
                .activitySystemActionForegroundColor(Theme.inkBright)
                .widgetURL(TimerActivityAttributes.openURL)
        } dynamicIsland: { context in
            let face = TimerActivityFace(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TimerActivityMark(face: face)
                        .frame(width: ActivityMetrics.markInline.width, height: ActivityMetrics.markInline.height)
                        .padding(.leading, Theme.Spacing.s)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(face.mode)
                        .repsText(.label)
                        .foregroundStyle(face.isHeld ? Theme.inkBright : Theme.muted)
                        .fixedSize()
                        .padding(.trailing, Theme.Spacing.s)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // Clear of the island's round lower corners, which would clip the line's ends.
                    TimerActivityBody(face: face, timeSize: ActivityMetrics.timeIsland, showsTitle: true)
                        .padding(.horizontal, Theme.Spacing.s)
                        .padding(.bottom, Theme.Spacing.s)
                }
            } compactLeading: {
                TimerActivityMark(face: face, checksWhenFinished: true)
                    .frame(width: ActivityMetrics.markCompact.width, height: ActivityMetrics.markCompact.height)
                    .padding(.leading, Theme.Spacing.xxs)
            } compactTrailing: {
                TimerActivityTime(face: face, size: ActivityMetrics.timeCompact, fit: .trailing)
            } minimal: {
                TimerActivityMinimal(face: face)
            }
            .keylineTint(Theme.borderBright)
            .widgetURL(TimerActivityAttributes.openURL)
        }
    }
}

/// Sizes used only by the Live Activity.
private enum ActivityMetrics {
    static let markCompact = CGSize(width: 24, height: 16)
    static let markInline = CGSize(width: 30, height: 16)
    static let timeBanner: CGFloat = 46
    static let timeIsland: CGFloat = 40
    static let timeCompact: CGFloat = 15
    /// Line height of the condensed numerals, as a share of their size.
    static let timeLineHeight: CGFloat = 1.2
    static let button: CGFloat = 46
    static let ring: CGFloat = 20
    static let pausedOpacity: Double = 0.5
}

/// What every presentation reads from the activity.
struct TimerActivityFace {
    let attributes: TimerActivityAttributes
    let state: TimerActivityAttributes.ContentState
    /// A running countdown whose deadline has passed while the app could not end it.
    let isTimeUp: Bool

    init(_ context: ActivityViewContext<TimerActivityAttributes>) {
        attributes = context.attributes
        state = context.state
        isTimeUp = context.isStale && context.state.phase == .running && context.attributes.kind == .countdown
    }

    var isPaused: Bool { state.phase == .paused }
    var isFinished: Bool { state.phase == .finished }
    /// The mode line says something other than the timer's kind.
    var isHeld: Bool { isPaused || isTimeUp }

    var mode: String {
        if isFinished { return "Session saved" }
        if isTimeUp { return "Time's up" }
        if isPaused { return "Paused" }
        return attributes.kind == .countdown ? "Countdown" : "Open-ended"
    }

    /// The span the system ticks through, when running.
    var interval: ClosedRange<Date>? {
        guard state.phase == .running, let start = state.startedAt else { return nil }
        let end = state.endsAt ?? .distantFuture
        return start < end ? start...end : nil
    }
}

/// Lock Screen and banner presentation.
private struct TimerActivityBanner: View {
    let face: TimerActivityFace

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                TimerActivityMark(face: face)
                    .frame(width: ActivityMetrics.markInline.width, height: ActivityMetrics.markInline.height)
                Text(face.attributes.songTitle)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.s)
                Text(face.mode)
                    .foregroundStyle(face.isHeld ? Theme.inkBright : Theme.muted)
                    .fixedSize()
            }
            .repsText(.label)
            TimerActivityBody(face: face, timeSize: ActivityMetrics.timeBanner)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.l)
        // The system fixes the banner's height, so text stops growing before it clips.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Time with the two buttons beside it, over the countdown's progress line.
private struct TimerActivityBody: View {
    let face: TimerActivityFace
    let timeSize: CGFloat
    /// The island's regions beside the camera are too narrow for a song title, so it sits after the time.
    var showsTitle = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                if face.isFinished {
                    HStack(spacing: Theme.Spacing.s) {
                        RepsIconView(.check, size: timeSize * 0.5)
                        Text(face.state.loggedText)
                            .font(.custom(Typography.condensedPostScript, fixedSize: timeSize * 0.72))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .layoutPriority(1)
                        title
                    }
                    .foregroundStyle(Theme.inkBright)
                    Spacer(minLength: 0)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                        TimerActivityTime(face: face, size: timeSize, fit: showsTitle ? .leading : nil).layoutPriority(1)
                        title
                    }
                    Spacer(minLength: 0)
                    if !face.isTimeUp {
                        Button(intent: ToggleTimerIntent()) {
                            ActivityButtonLabel(icon: face.isPaused ? .play : .pause, isPrimary: true)
                        }
                        .accessibilityLabel(face.isPaused ? "Resume timer" : "Pause timer")
                    }
                    Button(intent: FinishTimerIntent()) {
                        ActivityButtonLabel(icon: .stop, isPrimary: face.isTimeUp)
                    }
                    .accessibilityLabel("Finish and save session")
                }
            }
            .buttonStyle(.plain)
            // One height in every state, so the progress line does not move when the session ends.
            .frame(height: max(ActivityMetrics.button, timeSize * ActivityMetrics.timeLineHeight))
            TimerActivityProgress(face: face)
        }
    }

    @ViewBuilder
    private var title: some View {
        if showsTitle {
            Text(face.attributes.songTitle)
                .repsText(.label)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
    }
}

private struct ActivityButtonLabel: View {
    let icon: RepsIcon
    let isPrimary: Bool

    var body: some View {
        RepsIconView(icon, size: Theme.Size.icon)
            .foregroundStyle(isPrimary ? Theme.onPrimary : Theme.inkBright)
            .frame(width: ActivityMetrics.button, height: ActivityMetrics.button)
            .background(isPrimary ? Theme.primaryFill : Theme.track, in: Circle())
    }
}

/// The time: ticking while running, still and dimmed while paused.
private struct TimerActivityTime: View {
    let face: TimerActivityFace
    let size: CGFloat
    /// Holds the time to the width of the widest value it can show, aligned this way. A ticking
    /// text otherwise takes all the width there is, leaving none for what sits beside it.
    var fit: Alignment?

    var body: some View {
        Group {
            if let fit {
                Text(template).hidden().overlay(alignment: fit) { time }
            } else {
                time
            }
        }
        // Numerals keep their size: the system fixes the height they have to fit in.
        .font(.custom(Typography.condensedPostScript, fixedSize: size).monospacedDigit())
        .foregroundStyle(Theme.inkBright)
        .opacity(face.isPaused ? ActivityMetrics.pausedOpacity : 1)
        .lineLimit(1)
    }

    @ViewBuilder
    private var time: some View {
        if face.isFinished {
            Text(TimerActivityAttributes.shortDuration(face.state.seconds))
        } else if let interval = face.interval {
            Text(timerInterval: interval, countsDown: face.attributes.kind == .countdown, showsHours: false)
                .multilineTextAlignment(fit == .trailing ? .trailing : .leading)
        } else {
            Text(face.state.clockText)
        }
    }

    /// Digits for the longest time this state can reach before the app next updates it.
    private var template: String {
        if face.isFinished { return TimerActivityAttributes.shortDuration(face.state.seconds) }
        let seconds: TimeInterval
        if let interval = face.interval {
            seconds = face.attributes.kind == .countdown
                ? interval.upperBound.timeIntervalSince(interval.lowerBound)
                : Date().timeIntervalSince(interval.lowerBound) + 600
        } else {
            seconds = TimeInterval(face.state.seconds)
        }
        return seconds >= 6000 ? "000:00" : seconds >= 600 ? "00:00" : "0:00"
    }
}

/// A thin line that fills as a countdown runs; nothing for a stopwatch.
private struct TimerActivityProgress: View {
    let face: TimerActivityFace

    var body: some View {
        if face.attributes.kind == .countdown {
            Group {
                if let interval = face.interval, !face.isTimeUp {
                    ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                } else {
                    ProgressView(value: face.isTimeUp ? 1 : face.state.progress ?? 0)
                }
            }
            .progressViewStyle(.linear)
            .tint(Theme.inkBright)
            .opacity(face.isPaused ? ActivityMetrics.pausedOpacity : 1)
            .accessibilityHidden(true)
        }
    }
}

/// The wave, or a pause glyph while paused. Where there is no room to say "Logged", a check once saved.
private struct TimerActivityMark: View {
    let face: TimerActivityFace
    var checksWhenFinished = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                if face.isFinished, checksWhenFinished {
                    RepsIconView(.check, size: side)
                } else if face.isPaused {
                    RepsIconView(.pause, size: side)
                } else {
                    WaveMark()
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        .foregroundStyle(Theme.inkBright)
        .accessibilityHidden(true)
    }
}

/// The smallest island: a ring that fills with a countdown, the mark otherwise.
private struct TimerActivityMinimal: View {
    let face: TimerActivityFace

    var body: some View {
        if face.attributes.kind == .countdown, !face.isFinished {
            Group {
                if let interval = face.interval, !face.isTimeUp {
                    ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                } else {
                    ProgressView(value: face.isTimeUp ? 1 : face.state.progress ?? 0)
                }
            }
            .progressViewStyle(.circular)
            .tint(Theme.inkBright)
            .frame(width: ActivityMetrics.ring, height: ActivityMetrics.ring)
            .opacity(face.isPaused ? ActivityMetrics.pausedOpacity : 1)
        } else {
            TimerActivityMark(face: face, checksWhenFinished: true)
                .frame(width: ActivityMetrics.markCompact.width, height: ActivityMetrics.markCompact.height)
        }
    }
}
