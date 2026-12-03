import Foundation
import Testing
@testable import Reps

struct PracticeReminderPlanTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func date(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        let day = LocalDay(key: day)!
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
    }

    func plan(now: Date, isEnabled: Bool = true, minuteOfDay: Int = 19 * 60, goalMinutes: Int = 30, todaySeconds: Int = 0,
              streak: Int = 0, daysAhead: Int = 3) -> [PracticeReminderPlan.Reminder] {
        PracticeReminderPlan.reminders(now: now, calendar: calendar, isEnabled: isEnabled, minuteOfDay: minuteOfDay,
                                       goalMinutes: goalMinutes, todaySeconds: todaySeconds, streak: streak, daysAhead: daysAhead)
    }

    @Test func remindsEachDayAtTheChosenTimeWhileTheGoalIsOpen() {
        let reminders = plan(now: date("2026-12-02", 9), minuteOfDay: 18 * 60 + 30, todaySeconds: 20 * 60)
        #expect(reminders.map(\.day.key) == ["2026-12-02", "2026-12-03", "2026-12-04"])
        #expect(reminders.map(\.fireDate) == [date("2026-12-02", 18, 30), date("2026-12-03", 18, 30), date("2026-12-04", 18, 30)])
        #expect(reminders[0].title == "Time to practice")
        #expect(reminders[0].body == "10 minutes keeps today's goal in reach.")
        #expect(reminders[1].body == "30 minutes keeps today's goal in reach.")
    }

    @Test func skipsTodayOnceTheGoalIsMet() {
        let reminders = plan(now: date("2026-12-02", 9), todaySeconds: 30 * 60)
        #expect(reminders.map(\.day.key) == ["2026-12-03", "2026-12-04"])
        #expect(plan(now: date("2026-12-02", 9), todaySeconds: 29 * 60 + 1).first?.body == "1 minute keeps today's goal in reach.")
    }

    @Test func skipsTodayWhenTheTimeHasPassed() {
        #expect(plan(now: date("2026-12-02", 19)).map(\.day.key) == ["2026-12-03", "2026-12-04"])
        #expect(plan(now: date("2026-12-02", 18, 59)).first?.fireDate == date("2026-12-02", 19))
    }

    @Test func streakCopyOnTheFirstDayWithNothingPracticed() {
        let idle = plan(now: date("2026-12-02", 9), streak: 5)
        #expect(idle[0].title == "Keep your 5-day streak")
        #expect(idle[0].body == "A short session today keeps it going.")
        #expect(idle[1].title == "Time to practice")

        let practiced = plan(now: date("2026-12-02", 9), todaySeconds: 5 * 60, streak: 5)
        #expect(practiced.map(\.title) == ["Time to practice", "Keep your 5-day streak", "Time to practice"])
        #expect(plan(now: date("2026-12-02", 9), streak: 1)[0].title == "Time to practice")
    }

    @Test func disabledPlansNothing() {
        #expect(plan(now: date("2026-12-02", 9), isEnabled: false).isEmpty)
        #expect(plan(now: date("2026-12-02", 9), daysAhead: 0).isEmpty)
    }

    @Test func keepsTheWallClockTimeAcrossDaylightSaving() {
        let reminders = plan(now: date("2026-10-31", 9), minuteOfDay: 7 * 60)
        #expect(reminders.map(\.fireDate) == [date("2026-11-01", 7), date("2026-11-02", 7)])
    }

    @Test func prefsDecodeWithAndWithoutReminderFields() throws {
        let old = try JSONDecoder().decode(DevicePrefs.self, from: Data(#"{"dailyGoalMinutes":45}"#.utf8))
        #expect(old.practiceReminderEnabled == false)
        #expect(old.practiceReminderMinute == 19 * 60)
        var prefs = DevicePrefs()
        prefs.practiceReminderEnabled = true
        prefs.practiceReminderMinute = 8 * 60 + 15
        #expect(try JSONDecoder().decode(DevicePrefs.self, from: JSONEncoder().encode(prefs)) == prefs)
    }
}

@MainActor
struct TimerActivityStateTests {
    typealias State = TimerActivityAttributes.ContentState
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func clock(minutes: Int = 15) -> SessionClock {
        let clock = SessionClock(fileURL: nil)
        clock.timerMinutes = minutes
        return clock
    }

    @Test func runningCountdownCarriesItsInterval() throws {
        let clock = clock()
        clock.start(kind: .countdown, songID: "a", songTitle: "Song", now: start)
        let timer = try #require(clock.timer)
        let state = State(timer: timer)
        #expect(state == State(phase: .running, startedAt: start, endsAt: start.addingTimeInterval(900)))
        #expect(state.staleDate == start.addingTimeInterval(900))
        let attributes = TimerActivityAttributes(timer: timer)
        #expect(attributes.timerID == timer.id && attributes.kind == .countdown && attributes.songTitle == "Song")

        // Adding time moves both ends, so the line keeps the same elapsed share.
        clock.adjustCountdown(by: 300, now: start.addingTimeInterval(60))
        let adjusted = State(timer: try #require(clock.timer))
        #expect(adjusted.endsAt == start.addingTimeInterval(1200))
        #expect(adjusted.startedAt == start)
    }

    @Test func pausedCountdownHoldsRemainingAndProgress() throws {
        let clock = clock()
        clock.start(kind: .countdown, songID: "a", songTitle: "Song", now: start)
        clock.pause(now: start.addingTimeInterval(197.4))
        let state = State(timer: try #require(clock.timer))
        #expect(state.phase == .paused)
        #expect(state.startedAt == nil && state.endsAt == nil && state.staleDate == nil)
        #expect(state.seconds == 703)
        #expect(state.clockText == "11:43")
        #expect(abs((state.progress ?? 0) - 197.4 / 900) < 0.0001)

        clock.resume(now: start.addingTimeInterval(500))
        let resumed = State(timer: try #require(clock.timer))
        #expect(resumed.phase == .running)
        #expect(abs(resumed.endsAt!.timeIntervalSince(start) - 1202.6) < 0.001)
        #expect(abs(resumed.endsAt!.timeIntervalSince(resumed.startedAt!) - 900) < 0.001)
    }

    @Test func stopwatchCountsUpFromItsBankedTime() throws {
        let clock = clock()
        clock.start(kind: .stopwatch, songID: "a", songTitle: "Song", now: start)
        var state = State(timer: try #require(clock.timer))
        #expect(state == State(phase: .running, startedAt: start))
        #expect(state.staleDate == nil)
        #expect(TimerActivityAttributes(timer: try #require(clock.timer)).kind == .stopwatch)

        clock.pause(now: start.addingTimeInterval(723.8))
        state = State(timer: try #require(clock.timer))
        #expect(state == State(phase: .paused, seconds: 723))
        #expect(state.clockText == "12:03")

        clock.resume(now: start.addingTimeInterval(1000))
        state = State(timer: try #require(clock.timer))
        #expect(state.phase == .running)
        #expect(abs(state.startedAt!.timeIntervalSince(start) - 276.2) < 0.001)
    }

    @Test func finishedShowsWhatWasLogged() throws {
        let clock = clock()
        clock.start(kind: .countdown, songID: "a", songTitle: "Song", now: start)
        let countdown = try #require(clock.timer)
        clock.finish(now: start.addingTimeInterval(720))
        let logged = try #require(clock.pending.first)
        let state = State.finished(countdown, loggedSeconds: logged.seconds)
        #expect(state == State(phase: .finished, seconds: 720, progress: 0.8))
        #expect(state.loggedText == "Logged 12 min")
        #expect(state.staleDate == nil)

        clock.start(kind: .stopwatch, songID: "a", songTitle: "Song", now: start)
        let stopwatch = try #require(clock.timer)
        #expect(State.finished(stopwatch, loggedSeconds: 3900) == State(phase: .finished, seconds: 3900))
        #expect(State.finished(stopwatch, loggedSeconds: 3900).loggedText == "Logged 1 hr 5 min")
        #expect(State.finished(stopwatch, loggedSeconds: 40).loggedText == "Logged 40 sec")
    }

    @Test func contentStateSurvivesCoding() throws {
        let state = State(phase: .running, startedAt: start, endsAt: start.addingTimeInterval(900))
        #expect(try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state)) == state)
    }
}
