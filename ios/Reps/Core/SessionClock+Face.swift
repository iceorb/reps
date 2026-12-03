import Foundation

/// What a timer face reads from the clock: when to tick, what to show, and whether it is held.
extension SessionClock {
    /// A date on a whole-second boundary of the running timer, so a `TimelineView(.periodic(from:by:))`
    /// changes the numerals exactly as each second lands instead of up to a second late.
    var tickAnchor: Date {
        guard let timer else { return Date(timeIntervalSinceReferenceDate: 0) }
        if let deadline = timer.deadline { return deadline.addingTimeInterval(-86_400) }
        if let resumedAt = timer.resumedAt {
            return resumedAt.addingTimeInterval(-timer.elapsedBanked.truncatingRemainder(dividingBy: 1))
        }
        return Date(timeIntervalSinceReferenceDate: 0)
    }

    /// Seconds a timer face shows at a timeline tick.
    func faceSeconds(at date: Date, idleKind: Kind) -> Int {
        displaySeconds(at: date.addingTimeInterval(0.005), idleKind: idleKind)
    }

    var isPaused: Bool { timer.map { !$0.isRunning } ?? false }
}
