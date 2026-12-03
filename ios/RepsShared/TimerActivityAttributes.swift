import ActivityKit
import Foundation

/// The practice timer as a Live Activity: the app starts and updates it, the widget extension draws it.
struct TimerActivityAttributes: ActivityAttributes {
    enum Kind: String, Codable, Hashable, Sendable {
        case countdown, stopwatch
    }

    struct ContentState: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Hashable, Sendable {
            case running, paused, finished
        }

        var phase: Phase
        /// Running: when the count began; a stopwatch's is moved back by the time it had banked.
        var startedAt: Date?
        /// Running countdown: the deadline.
        var endsAt: Date?
        /// Paused: seconds on the face. Finished: seconds logged.
        var seconds = 0
        /// Countdown progress 0...1 while paused or finished.
        var progress: Double?
    }

    /// The clock's timer id, so a relaunch can match activities to the clock.
    var timerID: String
    var kind: Kind
    var songTitle: String

    /// Opens Reps on the Practice tab's timer.
    static let openURL = URL(string: "reps://timer")!

    /// "12 min", "1 hr 5 min", "40 sec".
    static func shortDuration(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes >= 60 { return "\(minutes / 60) hr" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "") }
        return minutes > 0 ? "\(minutes) min" : "\(max(0, seconds)) sec"
    }
}

extension TimerActivityAttributes.ContentState {
    /// "3:17", the way the system writes a ticking timer, so pausing does not reshape the numerals.
    var clockText: String {
        let total = max(0, seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var loggedText: String { "Logged \(TimerActivityAttributes.shortDuration(seconds))" }
}
