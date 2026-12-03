import ActivityKit
import UIKit

extension TimerActivityAttributes {
    init(timer: SessionClock.ActiveTimer) {
        self.init(timerID: timer.id, kind: timer.kind == .countdown ? .countdown : .stopwatch, songTitle: timer.songTitle)
    }
}

extension TimerActivityAttributes.ContentState {
    /// What the activity shows for a live timer. A running one carries dates, so the system ticks it.
    init(timer: SessionClock.ActiveTimer) {
        switch timer.kind {
        case .countdown:
            if let deadline = timer.deadline {
                self.init(phase: .running, startedAt: deadline.addingTimeInterval(-timer.duration), endsAt: deadline)
            } else {
                self.init(phase: .paused, seconds: Int(timer.remaining.rounded(.up)),
                          progress: Self.fraction(timer.duration - timer.remaining, of: timer.duration))
            }
        case .stopwatch:
            if let resumedAt = timer.resumedAt {
                self.init(phase: .running, startedAt: resumedAt.addingTimeInterval(-timer.elapsedBanked))
            } else {
                self.init(phase: .paused, seconds: Int(timer.elapsedBanked.rounded(.down)))
            }
        }
    }

    /// The closing state of a timer that logged `loggedSeconds`.
    static func finished(_ timer: SessionClock.ActiveTimer, loggedSeconds: Int) -> Self {
        Self(phase: .finished, seconds: loggedSeconds,
             progress: timer.kind == .countdown ? fraction(TimeInterval(loggedSeconds), of: timer.duration) : nil)
    }

    /// When the system redraws the activity as stale: a running countdown's deadline.
    var staleDate: Date? { phase == .running ? endsAt : nil }

    private static func fraction(_ part: TimeInterval, of whole: TimeInterval) -> Double? {
        whole > 0 ? min(1, max(0, part / whole)) : nil
    }
}

/// Keeps the timer's Live Activity in step with the clock. ActivityKit calls run one after
/// another, so a quick pause and resume land in order.
@MainActor
final class TimerActivityCenter {
    static let shared = TimerActivityCenter()
    /// How long the "Logged" state stays in the Dynamic Island, and then again on the Lock Screen.
    static let finishHold: TimeInterval = {
        #if DEBUG
        // `-RepsActivityHold <seconds>` keeps the finished state up long enough to screenshot.
        if let hold = DebugLaunch.int("RepsActivityHold") { return TimeInterval(hold) }
        #endif
        return 4
    }()

    private weak var clock: SessionClock?
    private var work: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    /// The activity this launch started; the system's list can trail a request.
    private var started: Activity<TimerActivityAttributes>?

    private init() {}

    /// Idempotent. Reconciles now and whenever the app comes forward, the only time an activity can start.
    func attach(clock: SessionClock) {
        guard self.clock !== clock else { return }
        self.clock = clock
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcile() }
        }
        reconcile()
    }

    /// Ends activities that belong to no current timer, and starts or updates the one that does.
    func reconcile() { show(clock?.timer) }

    func show(_ timer: SessionClock.ActiveTimer?) {
        enqueue {
            let live = self.liveActivities
            for activity in live where activity.attributes.timerID != timer?.id {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard let timer else { return }
            let state = TimerActivityAttributes.ContentState(timer: timer)
            let content = ActivityContent(state: state, staleDate: state.staleDate)
            if let activity = live.first(where: { $0.attributes.timerID == timer.id }) {
                if activity.content.state != state { await activity.update(content) }
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                self.started = try? Activity.request(attributes: TimerActivityAttributes(timer: timer), content: content)
            }
        }
    }

    /// Closes a timer's activity: at once when it was discarded, through a "Logged" state when it logged time.
    func finish(_ timer: SessionClock.ActiveTimer, loggedSeconds: Int?) {
        guard let loggedSeconds else {
            enqueue {
                for activity in self.liveActivities where activity.attributes.timerID == timer.id {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            return
        }
        let content = ActivityContent(state: TimerActivityAttributes.ContentState.finished(timer, loggedSeconds: loggedSeconds),
                                      staleDate: nil)
        enqueue {
            for activity in self.liveActivities where activity.attributes.timerID == timer.id {
                await activity.update(content)
            }
        }
        // Ending takes the activity out of the island at once, so it is shown there first. The
        // assertion keeps an app that leaves the foreground alive until the activity has ended.
        let assertion = UIApplication.shared.beginBackgroundTask(withName: "reps.timer-activity")
        closing = Task {
            try? await Task.sleep(for: .seconds(Self.finishHold))
            enqueue {
                for activity in self.liveActivities where activity.attributes.timerID == timer.id {
                    await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(Self.finishHold)))
                }
            }
            await work?.value
            UIApplication.shared.endBackgroundTask(assertion)
        }
    }

    /// Returns once every change so far has reached the system, a finished activity's ending included.
    /// The Live Activity buttons wait on it: their intent is all that keeps a backgrounded app running.
    func settle() async {
        await work?.value
        await closing?.value
    }

    private var liveActivities: [Activity<TimerActivityAttributes>] {
        var all = Activity<TimerActivityAttributes>.activities
        if let started, !all.contains(where: { $0.id == started.id }) { all.append(started) }
        return all.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            await operation()
        }
    }
}
