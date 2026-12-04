import SwiftUI
import UIKit

/// App-wide side effects of the session timer that `SessionClock` does not own: keeping the
/// screen awake, the background end-of-countdown notification, the Live Activity, the
/// last-ten-seconds ticks and the summary a finished session leaves behind for the cards and
/// the accessory to show.
@MainActor
@Observable
final class SessionCompanion {
    static let shared = SessionCompanion()

    struct Finish: Equatable, Identifiable {
        let id: String
        let kind: SessionClock.Kind
        let loggedSeconds: Int
        /// Numerals to hold while the summary shows.
        let displaySeconds: Int
        /// Wave time at the moment the timer stopped.
        let patternSeconds: Double
        let songTitle: String
        /// A countdown that ran to zero.
        let completed: Bool
        /// How far a countdown got, 0...1; nil for a stopwatch.
        let progress: Double?
        let at: Date

        var loggedText: String { "\(SessionCompanion.shortDuration(loggedSeconds)) logged" }
        var summary: String {
            completed ? "Time's up · \(SessionCompanion.shortDuration(loggedSeconds)) · \(songTitle)" : "\(loggedText) · \(songTitle)"
        }
    }

    /// The session that just ended; cleared after `ToolsMotion.summaryHold` or when a timer starts.
    private(set) var lastFinish: Finish?
    /// Bumps whenever a summary is cleared, when wave time jumps from the held moment back to live.
    private(set) var epoch = 0

    @ObservationIgnored private weak var clock: SessionClock?
    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private var previous: SessionClock.ActiveTimer?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var clearTask: Task<Void, Never>?
    @ObservationIgnored private var holdsSummary = false

    private init() {}

    /// Idempotent; `RootView` calls it at launch and every tools view on appear.
    func attach(clock: SessionClock, store: LibraryStore) {
        guard self.clock !== clock else { return }
        self.clock = clock
        self.store = store
        previous = clock.timer
        TimerActivityCenter.shared.attach(clock: clock)
        linkActivityButtons()
        syncSideEffects()
        observe()
        #if DEBUG
        runDemo()
        scrollForScreenshot()
        #endif
    }

    /// Diffs the clock against the last seen timer. Views call it from `onChange` so the finish
    /// summary exists in the same frame the timer disappears; the observation loop covers the rest.
    func timerChanged() {
        guard let clock else { return }
        let current = clock.timer
        guard current != previous else { return }
        let old = previous
        previous = current
        if let old, current == nil {
            finished(old, clock: clock)
        } else if old == nil, current != nil {
            dismissFinish()
        }
        syncSideEffects()
    }

    func dismissFinish() {
        clearTask?.cancel()
        guard lastFinish != nil else { return }
        lastFinish = nil
        epoch += 1
    }

    func refreshIdleTimer() {
        KeepAwake.set((clock?.isRunning ?? false) || MetronomeController.shared.engine.isPlaying, for: "session")
    }

    nonisolated static func shortDuration(_ seconds: Int) -> String { TimerActivityAttributes.shortDuration(seconds) }

    // MARK: Internals

    /// The Live Activity's Pause/Resume and Finish drive the same clock, then wait for the activity to catch up.
    private func linkActivityButtons() {
        TimerActivityActions.toggle = { [weak self] in
            guard let self, let clock = self.clock else { return }
            if clock.isRunning { clock.pause() } else { clock.resume() }
            self.timerChanged()
            await TimerActivityCenter.shared.settle()
        }
        TimerActivityActions.finish = { [weak self] in
            guard let self, let clock = self.clock else { return }
            clock.finish()
            self.timerChanged()
            await TimerActivityCenter.shared.settle()
        }
    }

    private func observe() {
        withObservationTracking {
            _ = clock?.timer
            _ = MetronomeController.shared.engine.isPlaying
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.timerChanged()
                self?.refreshIdleTimer()
                self?.observe()
            }
        }
    }

    private func finished(_ old: SessionClock.ActiveTimer, clock: SessionClock) {
        clearTask?.cancel()
        let parts = ((store?.sessions ?? []) + clock.pending).filter { $0.id == old.id || $0.id.hasPrefix(old.id + "-") }
        let logged = Dictionary(parts.map { ($0.id, $0.seconds) }, uniquingKeysWith: max).values.reduce(0, +)
        TimerActivityCenter.shared.finish(old, loggedSeconds: parts.isEmpty ? nil : logged)
        guard let session = parts.max(by: { $0.endedAt < $1.endedAt }) else {
            dismissFinish()
            return
        }
        let completed = old.kind == .countdown && logged >= Int(old.duration.rounded())
        let display = old.kind == .countdown
            ? (completed ? 0 : Int(old.remainingTime(at: session.endedAt).rounded(.up)))
            : Int(old.elapsed(at: session.endedAt).rounded(.down))
        let finish = Finish(id: old.id, kind: old.kind, loggedSeconds: logged, displaySeconds: display,
                            patternSeconds: old.elapsed(at: session.endedAt), songTitle: old.songTitle,
                            completed: completed,
                            progress: old.kind == .countdown && old.duration > 0
                                ? (completed ? 1 : min(1, max(0, old.elapsed(at: session.endedAt) / old.duration))) : nil,
                            at: Date())
        lastFinish = finish
        AccessibilityNotification.Announcement(finish.summary).post()
        guard !holdsSummary else { return }
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ToolsMotion.summaryHold))
            guard !Task.isCancelled, self?.lastFinish?.id == finish.id else { return }
            self?.dismissFinish()
        }
    }

    private func syncSideEffects() {
        refreshIdleTimer()
        scheduleTicks()
        if let timer = clock?.timer { TimerActivityCenter.shared.show(timer) }
        guard notificationsAllowed else { return }
        if let timer = clock?.timer, timer.kind == .countdown, let deadline = timer.deadline {
            TimerNotifications.schedule(deadline: deadline, minutes: Int((timer.duration / 60).rounded()), songTitle: timer.songTitle)
        } else {
            TimerNotifications.cancel()
        }
    }

    /// One tick per second over a countdown's last ten seconds, growing toward zero.
    private func scheduleTicks() {
        tickTask?.cancel()
        guard let deadline = clock?.timer?.deadline else { return }
        tickTask = Task {
            for left in stride(from: 10, through: 1, by: -1) {
                let moment = deadline.addingTimeInterval(-Double(left))
                let wait = moment.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                guard moment.timeIntervalSinceNow > -0.3, UIApplication.shared.applicationState == .active else { continue }
                Haptics.shared.stepTick(intensity: 0.15 + 0.085 * Double(10 - left))
            }
        }
    }

    private var notificationsAllowed: Bool {
        #if DEBUG
        Self.demo == nil || Self.demo == "notify"
        #else
        true
        #endif
    }

    #if DEBUG
    /// `simctl launch … -RepsToolsDemo <state>` puts the tools in a state for screenshots.
    static let demo = UserDefaults.standard.string(forKey: "RepsToolsDemo")

    private func runDemo() {
        guard let demo = Self.demo, let clock, let store else { return }
        let song = store.song(id: store.prefs.selectedSongID) ?? store.songs.first
        let songID = song?.id ?? FreePractice.id, title = song?.title ?? FreePractice.title
        let length = TimeInterval(clock.timerMinutes * 60)
        clock.discard()
        timerChanged()
        func countdown(_ elapsed: TimeInterval) {
            clock.start(kind: .countdown, songID: songID, songTitle: title, now: Date().addingTimeInterval(-elapsed))
        }
        func stopwatch(_ elapsed: TimeInterval) {
            clock.start(kind: .stopwatch, songID: FreePractice.id, songTitle: FreePractice.title, now: Date().addingTimeInterval(-elapsed))
        }
        switch demo {
        case "countdown", "notify": countdown(197)
        case "countdownPaused": countdown(197); clock.pause()
        case "countdownFinished": holdsSummary = true; countdown(length - 1.5)
        case "last10": countdown(length - 9)
        case "stopwatch": stopwatch(723)
        case "stopwatchPaused": stopwatch(723); clock.pause()
        case "stopwatchFinished":
            holdsSummary = true
            stopwatch(723)
            Task {
                try? await Task.sleep(for: .seconds(1))
                clock.finish()
            }
        case "goalReached":
            let seconds = store.prefs.dailyGoalMinutes * 60
            Task {
                try? await Task.sleep(for: .seconds(1))
                store.recordSession(PracticeSession(songId: FreePractice.id, songTitle: FreePractice.title,
                                                    startedAt: Date().addingTimeInterval(-TimeInterval(seconds)), endedAt: Date(),
                                                    seconds: seconds, source: .manual))
            }
        default: break
        }
        timerChanged()
    }

    /// `-RepsToolsScroll <points>` scrolls the visible screen so a screenshot can reach cards below the fold.
    private func scrollForScreenshot() {
        if UserDefaults.standard.bool(forKey: "RepsToolsLandscape") {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
        }
        let offset = UserDefaults.standard.double(forKey: "RepsToolsScroll")
        guard offset > 0 else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            func visit(_ view: UIView) {
                if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1, scroll.window != nil {
                    let limit = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(offset, limit)), animated: false)
                }
                view.subviews.forEach(visit)
            }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.windows.forEach(visit)
            }
        }
    }
    #endif
}

/// Attaches the companion and keeps it in step with the clock from any tools view.
struct SessionCompanionLink: ViewModifier {
    @Environment(SessionClock.self) private var clock
    @Environment(LibraryStore.self) private var store

    func body(content: Content) -> some View {
        content
            .onAppear { SessionCompanion.shared.attach(clock: clock, store: store) }
            .onChange(of: clock.timer) { SessionCompanion.shared.timerChanged() }
    }
}

extension View {
    func linksSessionCompanion() -> some View { modifier(SessionCompanionLink()) }
}
