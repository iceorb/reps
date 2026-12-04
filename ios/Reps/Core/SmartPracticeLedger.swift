import Foundation

/// Intervals are half-open. Midnight belongs to the following day, while a session ending at
/// midnight belongs to the day it just completed.
struct PracticeRange: Codable, Equatable, Sendable {
    var start: Date
    var end: Date

    static func sessions(_ intervals: [Self], id: String, songId: String, title: String, source: SessionSource,
                         calendar: Calendar = .current, drill: DrillAttempt? = nil) -> [PracticeSession] {
        var days: [(day: Date, start: Date, end: Date, seconds: TimeInterval)] = []
        var previousEnd = Date.distantPast
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            var start = max(interval.start, previousEnd)
            previousEnd = max(previousEnd, interval.end)
            while start < interval.end {
                guard let day = calendar.dateInterval(of: .day, for: start) else { break }
                let end = min(interval.end, day.end)
                guard end > start else { break }
                let displayEnd = min(end, day.end.addingTimeInterval(-0.001))
                if let last = days.indices.last, days[last].day == day.start {
                    days[last].seconds += end.timeIntervalSince(start)
                    days[last].end = displayEnd
                } else {
                    days.append((day.start, start, displayEnd, end.timeIntervalSince(start)))
                }
                start = end
            }
        }
        var cumulative: TimeInterval = 0
        var apportioned = 0
        var rows: [PracticeSession] = []
        for entry in days {
            cumulative += entry.seconds
            let rounded = Int(cumulative.rounded())
            let seconds = rounded - apportioned
            apportioned = rounded
            guard seconds > 0 else { continue }
            let key = rows.isEmpty ? id : "\(id)-\(Int(entry.day.timeIntervalSince1970))"
            rows.append(PracticeSession(id: key, songId: songId, songTitle: title, startedAt: entry.start,
                                        endedAt: entry.end, seconds: seconds, source: source))
        }
        if var drill, !rows.isEmpty {
            if rows.count > 1 { drill.priorDaySeconds = rows.dropLast().reduce(0) { $0 + $1.seconds } }
            rows[rows.count - 1].drill = drill
        }
        return rows
    }
}

/// Credits a short silence only when practice resumes. Keeping the end at the last confirmed
/// signal avoids counting a break twice or crediting the first minute of a walk-away.
struct SmartPracticeSpan {
    static let grace: TimeInterval = 90
    static let unattendedLoop: TimeInterval = 600

    let id: String
    let songID: String
    let title: String
    private(set) var range: PracticeRange

    init(songID: String, title: String, start: Date, end: Date) {
        id = UUID().uuidString.lowercased()
        self.songID = songID
        self.title = title
        range = PracticeRange(start: start, end: end)
    }

    mutating func extend(song: String, from start: Date, to end: Date) -> Bool {
        guard song == songID, end >= range.end, start.timeIntervalSince(range.end) <= Self.grace else { return false }
        range.end = end
        return true
    }

    var sessions: [PracticeSession] {
        PracticeRange.sessions([range], id: id, songId: songID, title: title, source: .smart)
    }
}
