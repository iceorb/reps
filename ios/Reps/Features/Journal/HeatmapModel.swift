import SwiftUI

/// Everything the heatmap draws for one period.
struct HeatmapModel: Equatable {
    struct Slot: Hashable {
        var week: Int
        /// 0 for Monday … 6 for Sunday.
        var row: Int
    }

    let period: HeatmapPeriod
    let weeks: [HeatmapWeek]
    let totals: [LocalDay: Int]
    let today: LocalDay
    /// Grid position of every day in the period that is not in the future.
    let slots: [LocalDay: Slot]
    let weekHasPractice: [Bool]

    init(sessions: [PracticeSession], period: HeatmapPeriod, now: Date = Date(), calendar: Calendar = .current) {
        self.period = period
        weeks = PracticeStats.heatmap(sessions, period: period, now: now, calendar: calendar)
        totals = PracticeStats.dailySeconds(sessions, calendar: calendar)
        today = LocalDay(now, calendar: calendar)
        var slots: [LocalDay: Slot] = [:]
        for week in weeks {
            for (row, cell) in week.days.enumerated() {
                if let cell, !cell.isFuture { slots[cell.day] = Slot(week: week.index, row: row) }
            }
        }
        self.slots = slots
        weekHasPractice = weeks.map { $0.days.contains { ($0?.seconds ?? 0) > 0 } }
    }

    func cell(at slot: Slot) -> HeatmapCell? {
        guard weeks.indices.contains(slot.week), (0..<7).contains(slot.row) else { return nil }
        return weeks[slot.week].days[slot.row]
    }

    /// The selectable day closest to a grid position, looking in that week first.
    func nearestDay(to slot: Slot) -> LocalDay? {
        guard !weeks.isEmpty else { return nil }
        let week = min(weeks.count - 1, max(0, slot.week))
        for distance in 0..<weeks.count {
            for candidate in [week - distance, week + distance] where weeks.indices.contains(candidate) {
                let rows = weeks[candidate].days.enumerated().compactMap { row, cell in
                    cell.flatMap { $0.isFuture ? nil : (row, $0.day) }
                }
                if let best = rows.min(by: { abs($0.0 - slot.row) < abs($1.0 - slot.row) }) { return best.1 }
            }
        }
        return nil
    }

    /// The picked day while it is in this period, else today, else the latest day shown (web `active`).
    func day(preferring picked: LocalDay?) -> LocalDay? {
        if let picked, slots[picked] != nil { return picked }
        if slots[today] != nil { return today }
        return slots.keys.max()
    }
}

/// Cell size and positions for a given plot width.
struct HeatmapGeometry: Equatable {
    static let gap: CGFloat = 3
    static let minCell: CGFloat = 11
    static let maxCell: CGFloat = 24
    /// How far the lifted cell and pulse ring may draw past the grid.
    static let overflow: CGFloat = 12

    var cell: CGFloat
    var weekCount: Int

    var gap: CGFloat { Self.gap }
    var pitch: CGFloat { cell + gap }
    var radius: CGFloat { cell * 0.2 }
    var width: CGFloat { CGFloat(weekCount) * pitch - gap }
    var height: CGFloat { 7 * pitch - gap }

    /// The largest square cell that shows every week in `width`, within the size limits.
    static func fitting(width: CGFloat, weekCount: Int) -> HeatmapGeometry {
        let ideal = (width + gap) / CGFloat(max(1, weekCount)) - gap
        let snapped = (ideal * 2).rounded(.down) / 2
        return HeatmapGeometry(cell: min(maxCell, max(minCell, snapped)), weekCount: weekCount)
    }

    func center(_ slot: HeatmapModel.Slot) -> CGPoint {
        CGPoint(x: CGFloat(slot.week) * pitch + cell / 2, y: CGFloat(slot.row) * pitch + cell / 2)
    }

    func slot(at point: CGPoint) -> HeatmapModel.Slot {
        HeatmapModel.Slot(week: min(weekCount - 1, max(0, Int((point.x / pitch).rounded(.down)))),
                          row: min(6, max(0, Int((point.y / pitch).rounded(.down)))))
    }
}

/// Keeps the last model so scrubbing does not redo calendar maths on every tick.
final class HeatmapCache {
    private var sessions: [PracticeSession] = []
    private var period: HeatmapPeriod?
    private var today: LocalDay?
    private var model: HeatmapModel?
    private var byDay: [LocalDay: [PracticeSession]] = [:]

    func model(sessions: [PracticeSession], period: HeatmapPeriod, now: Date = Date()) -> HeatmapModel {
        let today = LocalDay(now)
        if let model, self.period == period, self.today == today, self.sessions == sessions { return model }
        let fresh = HeatmapModel(sessions: sessions, period: period, now: now)
        self.sessions = sessions
        self.period = period
        self.today = today
        model = fresh
        byDay = Dictionary(grouping: PracticeStats.valid(sessions)) { LocalDay($0.endedAt) }
        return fresh
    }

    /// Sessions that ended on `day`, most recent first. Valid after `model(sessions:period:now:)`.
    func sessions(on day: LocalDay) -> [PracticeSession] { byDay[day] ?? [] }
}
