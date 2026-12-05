import Foundation
import Testing
@testable import Reps

@Suite(.serialized)
@MainActor
struct SmartPracticeTimerTests {
    @MainActor struct Harness {
        let store = LibraryStore(directory: nil, seeds: [])
        let clock = SessionClock(fileURL: nil)
        let smart: SmartPracticeTimer
        let start = Date()
        let window = UUID()
        var context = SmartPracticeTimer.Context(songID: "song", title: "Song", localAudio: true,
                                                looping: false, practice: true, foreground: true)
        init() {
            smart = SmartPracticeTimer(defaults: UserDefaults(suiteName: UUID().uuidString)!)
            smart.attach(store: store, clock: clock)
            smart.update(context, window: window, at: start)
        }
        func tick(_ second: Int) { smart.tick(at: start.addingTimeInterval(Double(second))) }
        var seconds: Int { smart.history(in: store).reduce(0) { $0 + $1.seconds } }
        mutating func audio(_ value: Bool, at second: Int) {
            context.localAudio = value
            smart.update(context, window: window, at: start.addingTimeInterval(Double(second)))
        }
    }

    @Test func tabAndConditionalRestUseOneSession() {
        var h = Harness()
        (1...15).forEach(h.tick)
        h.audio(false, at: 15)
        (16...60).forEach(h.tick)
        #expect(h.seconds == 15)
        h.audio(true, at: 60)
        (61...120).forEach(h.tick)
        #expect(h.seconds == 120)
        h.audio(false, at: 120)
        (121...260).forEach(h.tick)
        #expect(h.seconds == 120)
        #expect(h.store.sessions.count == 1)
        h.audio(true, at: 261)
        (262...270).forEach(h.tick)
        #expect(h.seconds == 129)
        #expect(h.smart.history(in: h.store).count == 2)
    }

    @Test func cornerTotalMatchesSavedAndLiveTimeWhenLeavingPractice() {
        var h = Harness()
        func displayedTotal() -> Int {
            let now = h.smart.currentTime
            return PracticeStats.todaySeconds(h.smart.history(in: h.store), now: now)
        }
        (1...12).forEach(h.tick)
        #expect(h.smart.todaySeconds(in: h.store) == displayedTotal())
        h.context.practice = false
        h.smart.update(h.context, window: h.window, at: h.start.addingTimeInterval(12))
        (13...18).forEach(h.tick)
        #expect(h.smart.todaySeconds(in: h.store) == displayedTotal())
        h.audio(false, at: 18)
        h.tick(22)
        #expect(h.smart.todaySeconds(in: h.store) == displayedTotal())
    }

    @Test func leavesDrillAndManualTimeToExistingClock() {
        let h = Harness()
        (1...10).forEach(h.tick)
        h.clock.start(kind: .stopwatch, songID: "guitar", songTitle: "Guitar", now: h.start.addingTimeInterval(10))
        h.clock.onSessionFinished = { s in h.store.recordSession(s); return true }
        (11...30).forEach(h.tick)
        #expect(h.seconds == 30)
        h.clock.pause(now: h.start.addingTimeInterval(30))
        (31...35).forEach(h.tick)
        #expect(h.seconds == 30)
        h.clock.finish(now: h.start.addingTimeInterval(35))
        (36...45).forEach(h.tick)
        #expect(h.seconds == 40)
    }

    @Test func unattendedLoopStopsCreditingAtTenMinutes() {
        var h = Harness()
        h.context.looping = true
        h.smart.update(h.context, window: h.window, at: h.start)
        for at in stride(from: 5, through: 720, by: 5) { h.tick(at) }
        #expect(h.seconds == 600)
        #expect(h.smart.status.contains("unattended"))
        h.audio(false, at: 720)
        h.audio(true, at: 721)
        h.tick(725)
        #expect(h.seconds == 604)
    }

    @Test func hiddenRoomCannotAccrueMicOrPlaybackAndMultipleScenesDoNotDuplicate() {
        var h = Harness()
        let second = UUID()
        h.smart.update(h.context, window: second, at: h.start)
        (1...5).forEach(h.tick)
        #expect(h.seconds == 5)
        h.context.foreground = false
        h.smart.update(h.context, window: second, at: h.start.addingTimeInterval(5))
        h.smart.update(h.context, window: h.window, at: h.start.addingTimeInterval(5))
        (6...115).forEach(h.tick)
        #expect(h.seconds == 5)
    }

    @Test func splitAtMidnightUnionsOverlapAndUsesTheCorrectLocalDate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let midnight = try #require(calendar.date(from: .init(year: 2026, month: 3, day: 8)))
        let a = PracticeRange(start: midnight.addingTimeInterval(-15), end: midnight.addingTimeInterval(10))
        let b = PracticeRange(start: midnight.addingTimeInterval(-3), end: midnight.addingTimeInterval(15))
        let rows = PracticeRange.sessions([b, a], id: "stable", songId: "s", title: "S", source: .smart, calendar: calendar)
        #expect(rows.map(\.seconds) == [15, 15])
        #expect(rows.map { LocalDay($0.endedAt, calendar: calendar).day } == [7, 8])
        #expect(Set(rows.map(\.id)).count == 2)
    }

    @Test func persistedDaySplitPreservesAnOvernightDrillAndItsGrade() throws {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: Date()).addingTimeInterval(86_400 * 4)
        let midnight = calendar.startOfDay(for: day)
        let timer = SessionClock(fileURL: nil)
        var saved: [PracticeSession] = []
        timer.onSessionFinished = { saved.append($0); return true }
        timer.start(kind: .countdown, songID: DailyDrill.songID, songTitle: "Étude",
                    drill: .init(level: 0, steady: true), now: midnight.addingTimeInterval(-100))
        timer.finish(completed: true, now: midnight.addingTimeInterval(260))
        #expect(saved.map(\.seconds) == [100, 260])
        #expect(saved.last?.drill?.priorDaySeconds == 100)
        #expect(DailyDrill.Progress(sessions: saved, level: 0).passed.contains(0))
    }

    @Test func remoteDeletionOfAnOpenSessionSurvivesCheckpoint() throws {
        var h = Harness()
        (1...10).forEach(h.tick)
        let existing = try #require(h.store.sessions.first)
        h.store.deleteSession(id: existing.id)
        (11...20).forEach(h.tick)
        h.audio(false, at: 20)
        #expect(!h.store.sessions.contains { $0.id == existing.id })
        #expect(h.seconds < 10)
    }

    @Test func manualAndAutomaticGoalCrossingsCelebrateOnlyOnce() {
        let h = Harness()
        h.store.prefs.dailyGoalMinutes = 1
        h.clock.start(kind: .stopwatch, songID: "s", songTitle: "S", now: h.start)
        h.clock.onSessionFinished = { s in h.store.recordSession(s); return true }
        (1...62).forEach(h.tick)
        let notice = h.store.goalCelebration
        #expect(notice != nil)
        h.clock.finish(now: h.start.addingTimeInterval(63))
        #expect(h.store.goalCelebration == notice)
    }

    @Test func micRejectsClickAndSteadyHum() {
        var gate = GuitarActivityGate()
        let start = Date()
        let click = TunerSample(frequency: 760, clarity: 0.96, level: 0.5)
        let note = TunerSample(frequency: 196, clarity: 0.94, level: 0.38)
        func heard(_ sample: TunerSample?, _ delay: Double = 0, click: Bool = true) -> Bool {
            gate.hearsGuitar(sample, at: start.addingTimeInterval(delay), audibleClick: click)
        }
        for _ in 0..<8 { #expect(!heard(click)) }
        for _ in 0..<3 { #expect(!heard(note)) }
        #expect(heard(note))
        #expect(!heard(note, 10, click: false))
        #expect(!heard(nil, 11, click: false))
    }
}
