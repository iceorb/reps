import Foundation
import UIKit

/// The single practice timer shared by every window (web `practice-tools.js` timer state).
/// Date-based, so it keeps time across backgrounding and relaunch; only one timer runs at a time.
@MainActor
@Observable
final class SessionClock {
    enum Kind: String, Codable, Sendable {
        /// Free-running, owned by the Journal.
        case stopwatch
        /// Counts down `timerMinutes`, owned by the Practice room.
        case countdown
    }

    struct ActiveTimer: Codable, Equatable, Sendable {
        var id: String
        var kind: Kind
        var songId: String
        var songTitle: String
        var startedAt: Date
        var drill: DrillAttempt?
        /// Countdown length.
        var duration: TimeInterval = 0
        /// Countdown time left while paused.
        var remaining: TimeInterval = 0
        /// Countdown end while running.
        var deadline: Date?
        /// Stopwatch time banked before the current run.
        var elapsedBanked: TimeInterval = 0
        /// Stopwatch run start while running.
        var resumedAt: Date?

        /// Older saved timers have no segment history and retain their original accounting.
        var completedRanges: [PracticeRange]?
        var runStart: Date?

        func sessions(at now: Date) -> [PracticeSession] {
            let end = min(now, deadline ?? now)
            guard elapsed(at: end) > 0 else { return [] }
            if var ranges = completedRanges {
                if let runStart, end > runStart { ranges.append(PracticeRange(start: runStart, end: end)) }
                let rows = PracticeRange.sessions(ranges, id: id, songId: songId, title: songTitle, source: .timer, drill: drill)
                if !rows.isEmpty { return rows }
            }
            return [PracticeSession(id: id, songId: songId, songTitle: songTitle, startedAt: startedAt,
                                    endedAt: end, seconds: max(1, Int(elapsed(at: end).rounded())), source: .timer, drill: drill)]
        }

        var isRunning: Bool { deadline != nil || resumedAt != nil }

        func elapsed(at now: Date) -> TimeInterval {
            switch kind {
            case .stopwatch: elapsedBanked + (resumedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
            case .countdown: duration - remainingTime(at: now)
            }
        }

        func remainingTime(at now: Date) -> TimeInterval {
            deadline.map { max(0, $0.timeIntervalSince(now)) } ?? remaining
        }
    }

    private struct Persisted: Codable {
        var timer: ActiveTimer?
        var pending: [PracticeSession]
        var timerMinutes: Int?
    }

    private(set) var timer: ActiveTimer?
    /// Finished sessions not yet accepted by `onSessionFinished`.
    private(set) var pending: [PracticeSession] = []
    /// Countdown length for the next timer, 1...240 (web `settings.minutes`).
    var timerMinutes: Int = 15 {
        didSet {
            let range = DevicePrefs.timerMinutesRange
            let clamped = min(range.upperBound, max(range.lowerBound, timerMinutes))
            // Under @Observable a self-assignment re-enters didSet, so only reassign when it changes.
            if clamped != timerMinutes {
                timerMinutes = clamped
                return
            }
            guard timerMinutes != oldValue else { return }
            save()
        }
    }
    /// Receives each finished session; return true once it is stored.
    @ObservationIgnored var onSessionFinished: ((PracticeSession) -> Bool)? {
        didSet { deliverPending() }
    }

    @ObservationIgnored var onOwnershipChange: ((Bool, Date) -> Void)?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?

    init(fileURL: URL? = LibraryStore.defaultDirectory?.appendingPathComponent("clock.json")) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? RepsJSON.decoder().decode(Persisted.self, from: data) {
            timer = saved.timer
            pending = saved.pending
            timerMinutes = saved.timerMinutes ?? 15
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDeadline() }
        }
        checkDeadline()
    }

    // MARK: Reading

    var isRunning: Bool { timer?.isRunning ?? false }
    var kind: Kind? { timer?.kind }

    func elapsed(at now: Date = Date()) -> TimeInterval { timer?.elapsed(at: now) ?? 0 }

    func remaining(at now: Date = Date()) -> TimeInterval {
        timer?.remainingTime(at: now) ?? TimeInterval(timerMinutes * 60)
    }

    /// Whole seconds to show: elapsed (floored) for a stopwatch, remaining (ceiled) for a countdown.
    /// With no timer, `idleKind` decides between 00:00 and the full countdown length.
    func displaySeconds(at now: Date = Date(), idleKind: Kind = .countdown) -> Int {
        switch timer?.kind ?? idleKind {
        case .stopwatch: Int(elapsed(at: now).rounded(.down))
        case .countdown: Int(remaining(at: now).rounded(.up))
        }
    }

    func displayText(at now: Date = Date(), idleKind: Kind = .countdown) -> String {
        PracticeStats.clockText(displaySeconds(at: now, idleKind: idleKind))
    }

    /// Countdown progress 0...1, or nil for a stopwatch / no timer.
    func progress(at now: Date = Date()) -> Double? {
        guard let timer, timer.kind == .countdown, timer.duration > 0 else { return nil }
        return min(1, max(0, timer.elapsed(at: now) / timer.duration))
    }

    // MARK: Controls

    /// Start when idle, otherwise pause or resume whatever timer exists (web `toggleTimer`).
    func toggle(kind: Kind, songID: String, songTitle: String, now: Date = Date()) {
        guard let current = timer else {
            start(kind: kind, songID: songID, songTitle: songTitle, now: now)
            return
        }
        if current.isRunning { pause(now: now) } else { resume(now: now) }
    }

    func start(kind: Kind, songID: String, songTitle: String, drill: DrillAttempt? = nil, now: Date = Date()) {
        guard timer == nil else { return }
        var next = ActiveTimer(id: UUID().uuidString.lowercased(), kind: kind, songId: songID, songTitle: songTitle, startedAt: now, drill: drill)
        next.completedRanges = []
        next.runStart = now
        switch kind {
        case .stopwatch:
            next.resumedAt = now
        case .countdown:
            next.duration = TimeInterval(drill == nil ? timerMinutes * 60 : DailyDrill.seconds)
            next.remaining = next.duration
            next.deadline = now.addingTimeInterval(next.duration)
        }
        onOwnershipChange?(true, now)
        timer = next
        Haptics.shared.timerStart()
        didChange()
    }

    func pause(now: Date = Date()) {
        guard var current = timer, current.isRunning else { return }
        if let deadline = current.deadline, deadline <= now { return finish(completed: true, now: now) }
        if let start = current.runStart, now > start {
            current.completedRanges?.append(PracticeRange(start: start, end: now))
        }
        current.runStart = nil
        if current.deadline != nil {
            current.remaining = current.remainingTime(at: now)
            current.deadline = nil
        } else {
            current.elapsedBanked = current.elapsed(at: now)
            current.resumedAt = nil
        }
        timer = current
        Haptics.shared.timerPause()
        didChange()
    }

    func resume(now: Date = Date()) {
        guard var current = timer, !current.isRunning else { return }
        if current.completedRanges != nil { current.runStart = now }
        switch current.kind {
        case .stopwatch: current.resumedAt = now
        case .countdown: current.deadline = now.addingTimeInterval(current.remaining)
        }
        timer = current
        Haptics.shared.timerStart()
        didChange()
    }

    /// Ends the timer and logs the time practiced so far; `completed` ends a countdown at its deadline.
    func finish(completed: Bool = false, now: Date = Date()) {
        guard let current = timer else { return }
        let end = completed ? (current.deadline ?? now) : now
        onOwnershipChange?(false, now)
        pending.append(contentsOf: current.sessions(at: end))
        timer = nil
        Haptics.shared.timerFinish()
        didChange()
        deliverPending()
    }

    /// Drops the timer without logging.
    func discard() {
        guard timer != nil else { return }
        onOwnershipChange?(false, Date())
        timer = nil
        didChange()
    }

    /// Adds or removes time on the active countdown; elapsed practice time is unchanged.
    @discardableResult
    func adjustCountdown(by delta: TimeInterval, now: Date = Date()) -> Bool {
        guard var current = timer, current.kind == .countdown, current.drill == nil else { return false }
        let remaining = current.remainingTime(at: now) + delta
        let duration = current.duration + delta
        guard remaining >= 1, duration <= TimeInterval(DevicePrefs.timerMinutesRange.upperBound * 60) else { return false }
        current.duration = duration
        if current.deadline != nil {
            current.deadline = now.addingTimeInterval(remaining)
        } else {
            current.remaining = remaining
        }
        timer = current
        didChange()
        return true
    }

    // MARK: Internals

    private func didChange() {
        save()
        scheduleDeadline()
    }

    private func checkDeadline(now: Date = Date()) {
        if let deadline = timer?.deadline, deadline <= now {
            finish(completed: true, now: now)
        } else {
            scheduleDeadline()
        }
        deliverPending()
    }

    private func scheduleDeadline() {
        deadlineTask?.cancel()
        guard let deadline = timer?.deadline else { return }
        deadlineTask = Task { [weak self] in
            let wait = max(0, deadline.timeIntervalSinceNow)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.checkDeadline()
        }
    }

    private func deliverPending() {
        guard let onSessionFinished, !pending.isEmpty else { return }
        let before = pending.count
        pending.removeAll { onSessionFinished($0) }
        if pending.count != before { save() }
    }

    private func save() {
        guard let fileURL else { return }
        let state = Persisted(timer: timer, pending: pending, timerMinutes: timerMinutes)
        guard let data = try? RepsJSON.encoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
