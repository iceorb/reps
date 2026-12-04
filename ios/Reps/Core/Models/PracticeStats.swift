import Foundation

/// A local calendar day. `key` is `yyyy-MM-dd`, which sorts chronologically (web `localKey`).
struct LocalDay: Hashable, Comparable, Sendable, Identifiable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }

    init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    init?(key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    var id: String { key }
    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Local noon on this day, which survives DST shifts when stepping by days.
    func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    func adding(days: Int, calendar: Calendar = .current) -> LocalDay {
        LocalDay(calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar), calendar: calendar)
    }

    /// 0 for Monday … 6 for Sunday.
    func mondayIndex(calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date(calendar: calendar)) + 5) % 7
    }

    func startOfWeek(calendar: Calendar = .current) -> LocalDay { adding(days: -mondayIndex(calendar: calendar), calendar: calendar) }

    static func < (lhs: LocalDay, rhs: LocalDay) -> Bool { lhs.key < rhs.key }
}

enum SummaryRange: String, CaseIterable, Identifiable, Sendable {
    case all, week, month
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All time"
        case .week: "This week"
        case .month: "This month"
        }
    }
}

enum HeatmapPeriod: Hashable, Sendable, Identifiable {
    case rollingWeeks(Int)
    case year(Int)
    var id: String { title }
    var title: String {
        switch self {
        case .rollingWeeks(let weeks): "Last \(weeks) weeks"
        case .year(let year): String(year)
        }
    }
}

struct RangeSummary: Equatable, Sendable {
    var seconds: Int
    var sessions: Int
    var daysPracticed: Int
}

struct RankedPractice: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var seconds: Int
}

struct HeatmapCell: Hashable, Sendable, Identifiable {
    var day: LocalDay
    var seconds: Int
    var level: Int
    var isToday: Bool
    var isFuture: Bool
    var id: String { day.key }
}

struct HeatmapWeek: Hashable, Sendable, Identifiable {
    var index: Int
    /// Monday through Sunday; nil outside the period.
    var days: [HeatmapCell?]
    /// Short month name when a label starts at this column.
    var monthLabel: String?
    var id: Int { index }
}

/// Pure journal statistics. Every function takes `now` and a calendar so it is testable.
enum PracticeStats {
    static let heatThresholds = [300, 600, 1800]
    static let rankingLimit = 5

    static func valid(_ sessions: [PracticeSession]) -> [PracticeSession] {
        sessions.filter { $0.seconds > 0 }.sorted { $0.endedAt > $1.endedAt }
    }

    /// Seconds practiced per local day, keyed by the day each session ended.
    static func dailySeconds(_ sessions: [PracticeSession], calendar: Calendar = .current) -> [LocalDay: Int] {
        valid(sessions).reduce(into: [:]) { totals, session in
            totals[LocalDay(session.endedAt, calendar: calendar), default: 0] += session.seconds
        }
    }

    static func todaySeconds(_ sessions: [PracticeSession], now: Date = Date(), calendar: Calendar = .current) -> Int {
        dailySeconds(sessions, calendar: calendar)[LocalDay(now, calendar: calendar)] ?? 0
    }

    /// Consecutive local days with practice, counting back from today, or from yesterday while
    /// today has no practice yet.
    static func streak(_ sessions: [PracticeSession], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let totals = dailySeconds(sessions, calendar: calendar)
        let today = LocalDay(now, calendar: calendar)
        var cursor = totals[today] != nil ? today : today.adding(days: -1, calendar: calendar)
        var count = 0
        while totals[cursor] != nil {
            count += 1
            cursor = cursor.adding(days: -1, calendar: calendar)
        }
        return count
    }

    static func summary(_ sessions: [PracticeSession], range: SummaryRange, now: Date = Date(), calendar: Calendar = .current) -> RangeSummary {
        let today = LocalDay(now, calendar: calendar)
        let start: LocalDay? = switch range {
        case .all: nil
        case .week: today.startOfWeek(calendar: calendar)
        case .month: LocalDay(year: today.year, month: today.month, day: 1)
        }
        let records = valid(sessions).filter {
            let day = LocalDay($0.endedAt, calendar: calendar)
            return (start.map { day >= $0 } ?? true) && day <= today
        }
        return RangeSummary(seconds: records.reduce(0) { $0 + $1.seconds }, sessions: records.count,
                            daysPracticed: Set(records.map { LocalDay($0.endedAt, calendar: calendar) }).count)
    }

    struct Passport {
        var firstSong: PracticeSession?
        var songCount: Int
        var dayCount: Int
    }

    static func passport(_ sessions: [PracticeSession], through today: LocalDay, calendar: Calendar = .current) -> Passport {
        let entries = valid(sessions).filter { LocalDay($0.endedAt, calendar: calendar) <= today }
        let songs = entries.filter {
            !$0.songId.isEmpty && $0.songId != FreePractice.id && !$0.songId.hasPrefix(FreePractice.customExercisePrefix)
                && !DailyDrill.isCourse($0.songId) && $0.drill == nil
        }
        let recordings = Set(songs.map { Artwork.catalog[$0.songId]?.url.absoluteString ?? $0.songId })
        let first = songs.min { ($0.endedAt, $0.startedAt, $0.id) < ($1.endedAt, $1.startedAt, $1.id) }
        return Passport(firstSong: first, songCount: recordings.count,
                        dayCount: Set(entries.map { LocalDay($0.endedAt, calendar: calendar) }).count)
    }

    /// Most practiced songs and exercises, grouped by song id.
    static func ranking(_ sessions: [PracticeSession]) -> [RankedPractice] {
        var groups: [String: RankedPractice] = [:]
        var order: [String] = []
        for session in valid(sessions) {
            if groups[session.songId] == nil {
                groups[session.songId] = RankedPractice(id: session.songId, name: session.songTitle, seconds: 0)
                order.append(session.songId)
            }
            groups[session.songId]?.seconds += session.seconds
        }
        return order.compactMap { groups[$0] }.enumerated()
            .sorted { $0.element.seconds != $1.element.seconds ? $0.element.seconds > $1.element.seconds : $0.offset < $1.offset }
            .prefix(rankingLimit).map(\.element)
    }

    /// Half-hour and longer days use the brightest level, with more detail for short sessions.
    static func heatLevel(_ seconds: Int) -> Int {
        guard seconds > 0 else { return 0 }
        return 1 + heatThresholds.filter { seconds >= $0 }.count
    }

    static func heatmapPeriods(_ sessions: [PracticeSession], now: Date = Date(), calendar: Calendar = .current) -> [HeatmapPeriod] {
        let year = LocalDay(now, calendar: calendar).year
        let years = Set([year, year - 1] + sessions.map { LocalDay($0.endedAt, calendar: calendar).year })
        return [.rollingWeeks(4), .rollingWeeks(12)] + years.sorted(by: >).map(HeatmapPeriod.year)
    }

    /// Week columns for the heatmap, Monday-first, matching the web grid and month labels.
    static func heatmap(_ sessions: [PracticeSession], period: HeatmapPeriod, now: Date = Date(),
                        calendar: Calendar = .current) -> [HeatmapWeek] {
        let totals = dailySeconds(sessions, calendar: calendar)
        let today = LocalDay(now, calendar: calendar)
        let start: LocalDay, end: LocalDay
        switch period {
        case .rollingWeeks(let count):
            start = today.startOfWeek(calendar: calendar).adding(days: -7 * (max(1, count) - 1), calendar: calendar)
            end = today
        case .year(let year):
            start = LocalDay(year: year, month: 1, day: 1)
            end = LocalDay(year: year, month: 12, day: 31)
        }
        let monday = start.startOfWeek(calendar: calendar)
        let span = calendar.dateComponents([.day], from: monday.date(calendar: calendar), to: end.date(calendar: calendar)).day ?? 0
        let weekCount = span / 7 + 1
        let monthFormat = Date.FormatStyle(calendar: calendar).month(.abbreviated)
        var weeks: [HeatmapWeek] = []
        var previousMonth = -1
        var labelWeek = -3
        for w in 0..<weekCount {
            let weekStart = monday.adding(days: w * 7, calendar: calendar)
            let monthDay = w == 0 ? start : weekStart
            var label: String?
            if monthDay.month != previousMonth, w - labelWeek >= 2, w < weekCount - 1 {
                label = monthDay.date(calendar: calendar).formatted(monthFormat)
                previousMonth = monthDay.month
                labelWeek = w
            }
            let days: [HeatmapCell?] = (0..<7).map { d in
                let day = weekStart.adding(days: d, calendar: calendar)
                guard day >= start, day <= end else { return nil }
                let seconds = totals[day] ?? 0
                return HeatmapCell(day: day, seconds: seconds, level: heatLevel(seconds), isToday: day == today, isFuture: day > today)
            }
            weeks.append(HeatmapWeek(index: w, days: days, monthLabel: label))
        }
        return weeks
    }

    /// "1 hr 5 min", "12 min 3 sec", "40 sec", "0 min" (web `duration`).
    static func formatDuration(_ rawSeconds: Int) -> String {
        let seconds = max(0, rawSeconds)
        let minutes = seconds / 60
        if minutes >= 60 { return "\(minutes / 60) hr" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "") }
        if minutes > 0 { return "\(minutes) min" + (seconds % 60 > 0 ? " \(seconds % 60) sec" : "") }
        return seconds > 0 ? "\(seconds) sec" : "0 min"
    }

    /// "MM:SS" clock text; minutes keep counting past 59 like the web timer.
    static func clockText(_ totalSeconds: Int) -> String {
        let total = max(0, totalSeconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
