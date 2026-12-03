import SwiftUI

/// The practice timer (web `.pt-timer`): a countdown or an open-ended stopwatch, logged against
/// the song on the stand, or as free practice with nothing on it.
struct PracticeTimerCard: View {
    let songID: String
    let songTitle: String
    @Environment(SessionClock.self) fileprivate var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State fileprivate var editingDuration = false
    @AppStorage("reps.timerOpenEnded") private var openEnded = false

    init(song: Song) {
        self.init(songID: song.id, songTitle: song.title)
    }

    init(songID: String, songTitle: String) {
        self.songID = songID
        self.songTitle = songTitle
    }

    static var freePractice: PracticeTimerCard {
        PracticeTimerCard(songID: FreePractice.id, songTitle: FreePractice.title)
    }

    private var mode: SessionClock.Kind { openEnded ? .stopwatch : .countdown }

    var body: some View {
        let finish = SessionCompanion.shared.lastFinish
        let shownKind = finish?.kind ?? clock.kind ?? mode
        Card {
            // In a narrow column the expand button gives way to the title; the numerals open the full screen too.
            ViewThatFits(in: .horizontal) {
                header(shownKind, expands: true)
                header(shownKind, expands: false)
            }
            if clock.timer == nil, finish == nil {
                HStack(spacing: Theme.Spacing.s) {
                    Chip(title: "Countdown", isSelected: !openEnded) { openEnded = false }
                    Chip(title: "Open-ended", isSelected: openEnded) { openEnded = true }
                }
                .frame(maxWidth: .infinity)
                .transition(.opacity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Timer type")
            }
            TimerControls(kind: mode, songID: songID, songTitle: songTitle)
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: clock.timer == nil)
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: openEnded)
        .popover(isPresented: $editingDuration, attachmentAnchor: .point(.topTrailing), arrowEdge: .top) { TimerDurationEditor() }
        .completionGlow()
        .timerFocus(kind: mode, songID: songID, songTitle: songTitle)
        .onChange(of: clock.timer != nil) { _, active in
            if active { editingDuration = false }
        }
        #if DEBUG
        .onAppear { if SessionCompanion.demo == "duration" { editingDuration = true } }
        #endif
    }
}

private extension PracticeTimerCard {
    func header(_ shownKind: SessionClock.Kind, expands: Bool) -> some View {
        SectionHeader(title: TimerControls.title(for: shownKind), icon: .timer) {
            HStack(spacing: 0) {
                if shownKind == .countdown {
                    Button { editingDuration = true } label: { RepsIconView(.adjust, size: 17) }
                        .buttonStyle(.repsIcon)
                        .disabled(clock.timer != nil)
                        .accessibilityLabel("Change timer duration")
                        .accessibilityHint(clock.timer == nil ? "" : "Finish this session to change the duration")
                }
                if expands { TimerFocusButton() }
            }
            .padding(.trailing, -(Theme.Size.minTouch - Theme.Size.icon) / 2)
        }
    }
}

/// Session length picker (web `.pt-settings`, 1–240 minutes): a popover on wide windows, a
/// short sheet on compact ones.
struct TimerDurationEditor: View {
    static let presets = [5, 10, 15, 20, 30, 45, 60]

    @Environment(SessionClock.self) private var clock
    @State private var height: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs + 2) {
                Text("Session length").repsText(.title).foregroundStyle(Theme.inkBright)
                Text("minutes").repsText(.caption).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            MinuteEditor(initial: clock.timerMinutes, range: DevicePrefs.timerMinutesRange, presets: Self.presets,
                         unit: "min", title: "Session length") { minutes in
                if clock.timerMinutes != minutes { clock.timerMinutes = minutes }
            }
        }
        .padding(Theme.Spacing.xl)
        .padding(.top, Theme.Spacing.s)
        .frame(idealWidth: ToolsMetrics.editorIdealWidth)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCompactAdaptation(.sheet)
        // Matte like every other sheet; the system's default short sheet is glass.
        .presentationBackground(Theme.panel)
    }
}
