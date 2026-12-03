import SwiftUI

/// The session pill in the tab bar accessory: live wave, song, rolling time, pause/resume
/// and finish. Tapping it opens the tab that owns the timer. Inline (minimised tab bar) it keeps
/// only pattern, time and pause. A loaded music track shares the pill, taking the right half beside a timer.
struct SessionAccessory: View {
    @Environment(SessionClock.self) private var clock
    @Environment(AppRouter.self) private var router
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inline = placement == .inline
        let timer = clock.timer
        let finish = timer == nil ? SessionCompanion.shared.lastFinish : nil
        let hasMusic = MusicPlayer.shared.hasTrack
        let hasSession = timer != nil || finish != nil
        Group {
            if hasMusic, hasSession {
                shared(inline: inline, timer: timer, finish: finish)
            } else if hasMusic {
                music(inline: inline)
            } else {
                session(inline: inline, timer: timer, finish: finish)
            }
        }
        .padding(.leading, Theme.Spacing.l)
        .padding(.trailing, Theme.Spacing.xs)
        // The bar has a fixed height, like the tab bar under it.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.morph, value: timer == nil)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: finish?.id)
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.morph, value: hasMusic)
        .linksSessionCompanion()
    }

    private func session(inline: Bool, timer: SessionClock.ActiveTimer?, finish: SessionCompanion.Finish?) -> some View {
        HStack(spacing: inline ? Theme.Spacing.s : Theme.Spacing.m) {
            timerButton(timer: timer, finish: finish) {
                HStack(spacing: inline ? Theme.Spacing.s : Theme.Spacing.m) {
                    pattern(inline: inline, finish: finish)
                    if !inline {
                        title(timer: timer, finish: finish)
                    }
                    Spacer(minLength: 0)
                    time(finish: finish)
                }
            }
            controls(inline: inline, timer: timer)
        }
    }

    private func music(inline: Bool) -> some View {
        HStack(spacing: 0) {
            MusicAccessoryLabel(showsTime: inline, coverSize: inline ? MusicMetrics.accessoryCoverInline : MusicMetrics.accessoryCover)
            if !inline { MusicBackButton() }
            MusicToggleButton()
        }
        .transition(.opacity)
    }

    /// Timer left, music right; as room runs out the music title goes first, then the timer's song, never the time.
    @ViewBuilder
    private func shared(inline: Bool, timer: SessionClock.ActiveTimer?, finish: SessionCompanion.Finish?) -> some View {
        if inline {
            HStack(spacing: Theme.Spacing.s) {
                timerButton(timer: timer, finish: finish) {
                    HStack(spacing: 0) {
                        time(finish: finish)
                        Spacer(minLength: 0)
                    }
                }
                // The cover says whose play/pause this is.
                MusicAccessoryLabel(showsText: false, coverSize: MusicMetrics.accessoryCoverInline).fixedSize()
                MusicToggleButton()
            }
        } else {
            ViewThatFits(in: .horizontal) {
                split(timer: timer, finish: finish, showsSong: true, showsTrack: true)
                split(timer: timer, finish: finish, showsSong: false, showsTrack: true)
                // On a phone the wave gives its room to the track title, which says more.
                split(timer: timer, finish: finish, showsSong: false, showsTrack: true, showsWave: false)
                split(timer: timer, finish: finish, showsSong: false, showsTrack: false)
            }
        }
    }

    private func split(timer: SessionClock.ActiveTimer?, finish: SessionCompanion.Finish?,
                       showsSong: Bool, showsTrack: Bool, showsWave: Bool = true) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            timerButton(timer: timer, finish: finish) {
                HStack(spacing: Theme.Spacing.s + 2) {
                    if showsWave { pattern(inline: true, finish: finish) }
                    if showsSong {
                        title(timer: timer, finish: finish)
                            .frame(maxWidth: MusicMetrics.accessoryLabelMax, alignment: .leading)
                    }
                    time(finish: finish)
                }
            }
            .layoutPriority(1)
            controls(inline: false, timer: timer)
            if !showsTrack { Spacer(minLength: 0) }
            Theme.borderStrong
                .frame(width: Theme.Stroke.hairline, height: MusicMetrics.dividerHeight)
                .padding(.horizontal, Theme.Spacing.xs)
            if showsTrack {
                MusicAccessoryLabel(textIdeal: showsSong ? MusicMetrics.accessoryTitleIdeal : MusicMetrics.accessoryTitleMin)
            } else {
                // With no room for a title the two halves sit at the bar's ends, with the slack between them.
                MusicAccessoryLabel(showsText: false).fixedSize()
            }
            MusicToggleButton()
        }
    }

    private func timerButton<Label: View>(timer: SessionClock.ActiveTimer?, finish: SessionCompanion.Finish?,
                                           @ViewBuilder label: () -> Label) -> some View {
        Button { router.showTimerOwner(clock) } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(timer.map { "\($0.songTitle) session" } ?? finish?.summary ?? "No session running")
        .accessibilityValue(timer == nil ? "" : PracticeStats.formatDuration(clock.displaySeconds(idleKind: .stopwatch)))
        .accessibilityHint(timer == nil ? "" : "Opens the timer")
    }

    private func pattern(inline: Bool, finish: SessionCompanion.Finish?) -> some View {
        let size = inline ? ToolsMetrics.accessoryPatternInline : ToolsMetrics.accessoryPattern
        return TimerWave(kind: .stopwatch).frame(width: size.width, height: size.height)
    }

    private func title(timer: SessionClock.ActiveTimer?, finish: SessionCompanion.Finish?) -> some View {
        ZStack(alignment: .leading) {
            if let finish {
                HStack(spacing: Theme.Spacing.xs + 1) {
                    RepsIconView(.check, size: Theme.Size.iconSmall)
                    Text(finish.loggedText)
                }
                .foregroundStyle(Theme.inkBright)
                .transition(ToolsMotion.swap(reduceMotion))
            } else {
                Text(timer?.songTitle ?? "No session")
                    .foregroundStyle(Theme.muted)
                    .transition(ToolsMotion.swap(reduceMotion))
                    .id(timer?.songTitle)
            }
        }
        .repsText(.label)
        .lineLimit(1)
    }

    private func time(finish: SessionCompanion.Finish?) -> some View {
        return TimelineView(.periodic(from: clock.tickAnchor, by: 1)) { context in
            RollingClockText(seconds: finish?.displaySeconds
                                ?? clock.faceSeconds(at: context.date, idleKind: .stopwatch),
                             style: .numeral, countsDown: (finish?.kind ?? clock.kind) == .countdown)
        }
        .foregroundStyle(Theme.inkBright)
        .lineLimit(1)
        .fixedSize()
        .breathing(clock.isPaused)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func controls(inline: Bool, timer: SessionClock.ActiveTimer?) -> some View {
        if let timer {
            HStack(spacing: 0) {
                Button { clock.toggle(kind: timer.kind, songID: timer.songId, songTitle: timer.songTitle) } label: {
                    ZStack {
                        RepsIconView(timer.isRunning ? .pause : .play)
                            .id(timer.isRunning)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                    }
                    .foregroundStyle(Theme.inkBright)
                    .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.pop, value: timer.isRunning)
                }
                .buttonStyle(.reps(.icon, haptic: .none))
                .accessibilityLabel(timer.isRunning ? "Pause timer" : "Resume timer")
                if !inline {
                    Button { clock.finish() } label: {
                        RepsIconView(.stop, size: 15).foregroundStyle(Theme.ink)
                    }
                    .buttonStyle(.reps(.icon, haptic: .none))
                    .accessibilityLabel("Finish and save session")
                }
            }
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
        } else if SessionCompanion.shared.lastFinish == nil {
            // iOS 26.0 cannot hide the accessory, so idle it offers the stopwatch.
            Button { clock.start(kind: .stopwatch, songID: FreePractice.id, songTitle: FreePractice.title) } label: {
                RepsIconView(.play).foregroundStyle(Theme.inkBright)
            }
            .buttonStyle(.reps(.icon, haptic: .none))
            .accessibilityLabel("Start session stopwatch")
            .transition(.opacity)
        }
    }
}
