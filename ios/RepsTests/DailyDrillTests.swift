import Foundation
import Testing
@testable import Reps

@MainActor
struct DailyDrillTests {
    @Test func advancingRequiresTwoDistinctCleanDays() throws {
        let base = try #require(LocalDay(key: "2026-03-07")).date()
        func entry(_ days: Int, _ level: Int, _ steady: Bool?, seconds: Int = 240) -> PracticeSession {
            let end = LocalDay(base).adding(days: days).date()
            return PracticeSession(songId: "song", songTitle: "Song", startedAt: end.addingTimeInterval(-Double(seconds)),
                                   endedAt: end, seconds: seconds, drill: DrillAttempt(level: level, steady: steady))
        }
        #expect(DailyDrill.levels.count == 6)
        #expect([0, 29, 30, 119, 120, 179, 180, 240].map(DailyDrill.phase(at:)) == [0, 0, 1, 1, 2, 2, 3, 3])
        let later = LocalDay(base).adding(days: 7).date()
        let first = entry(0, 2, true)
        let partial = entry(1, 2, true, seconds: 80)
        var history = [first, first, partial, entry(2, 2, false), entry(3, 2, true)]
        let plan = DailyDrill.Progress(sessions: history, now: later)
        #expect(plan.level == 2 && plan.cleanDays == 1 && !plan.canChooseStart)
        #expect(plan.today == nil)
        history.append(entry(7, 2, true))
        let next = DailyDrill.Progress(sessions: history.reversed(), now: later)
        #expect(next.level == 3 && next.today?.drill?.level == 2)
    }

    @Test func drillUsesTheSharedClockThroughPauseAndRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("clock.json")
        let start = Date()
        let clock = SessionClock(fileURL: file)
        let drill = DrillAttempt(level: 1, section: "Verse")
        clock.start(kind: .countdown, songID: "song", songTitle: "Song", drill: drill, now: start)
        #expect(clock.timer?.duration == 240 && clock.timerMinutes == 15)
        #expect(!clock.adjustCountdown(by: 60))
        clock.pause(now: start.addingTimeInterval(30))
        let reopened = SessionClock(fileURL: file)
        #expect(reopened.timer?.drill == drill && reopened.remaining() == 210)
        reopened.resume(now: start.addingTimeInterval(100))
        reopened.finish(completed: true)
        #expect(reopened.pending.count == 1 && reopened.pending.first?.seconds == 240)
        #expect(reopened.pending.first?.drill == drill)
    }
}
