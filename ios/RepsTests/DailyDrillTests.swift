import Foundation
import Testing
@testable import Reps

@MainActor
struct DailyDrillTests {
    @Test func courseChaptersMatchThePlayableScoreAndKeepTheirOwnProgress() throws {
        let levels = DailyDrill.levels
        let song = try #require(StarterCatalog.seeds().first { $0.id == DailyDrill.songID })
        #expect(levels.count == 12 && song.sections.map(\.name) == levels.map(\.title))
        for section in song.sections {
            let score = try PlaybackScore.read(systems: TabReader.score(section.text).playbackSystems, tuning: song.tuning, capo: 0).get()
            #expect(score.bars.count == (section.name == levels.last?.title ? 4 : 2))
            #expect(score.events.first?.at == 0 && !score.events.isEmpty)
        }
        #expect([0, 59, 60, 179, 180, 239, 240, 360].map(DailyDrill.phase(at:)) == [0, 0, 1, 1, 2, 2, 3, 3])
        func attempt(_ id: String, songID: String, level: Int, seconds: Int, steady: Bool?) -> PracticeSession {
            PracticeSession(id: id, songId: songID, songTitle: "Practice", startedAt: .distantPast,
                            endedAt: .distantPast, seconds: seconds, drill: DrillAttempt(level: level, steady: steady))
        }
        let sessions = [attempt("1", songID: song.id, level: 0, seconds: 360, steady: true),
                        attempt("2", songID: song.id, level: 0, seconds: 360, steady: false),
                        attempt("3", songID: "old-song", level: 1, seconds: 360, steady: true),
                        attempt("4", songID: song.id, level: 1, seconds: 45, steady: true)]
        #expect(DailyDrill.Progress(sessions: sessions, level: 0).passed == [0])
        #expect(DailyDrill.Progress(sessions: sessions, level: 0).latest?.id == "2")
        #expect(DailyDrill.Progress(sessions: sessions, level: 1).latest == nil)
    }

    @Test func secondBookHasItsOwnProgressAndPlayableEighthNotes() throws {
        let id = "moving-voices"
        let song = try #require(StarterCatalog.seeds().first { $0.id == id })
        let lessons = try #require(DailyDrill.books[id])
        #expect(lessons.count == 8 && lessons.map(\.title) == song.sections.map(\.name))
        for (i, section) in song.sections.enumerated() {
            let score = try PlaybackScore.read(systems: TabReader.score(section.text).playbackSystems, tuning: song.tuning, capo: 0).get()
            #expect(score.bars.count == (i == 7 ? 8 : 4))
            #expect(score.events.contains { $0.at.truncatingRemainder(dividingBy: 0.25) == 0.125 })
        }
        let session = PracticeSession(songId: id, songTitle: song.title, startedAt: .distantPast,
                                      endedAt: .now, seconds: 360, drill: DrillAttempt(level: 0, steady: true))
        #expect(DailyDrill.Progress(sessions: [session], level: 0, courseID: id).passed == [0])
        #expect(DailyDrill.Progress(sessions: [session], level: 0).passed.isEmpty)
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
        #expect(clock.timer?.duration == 360 && clock.timerMinutes == 15)
        #expect(!clock.adjustCountdown(by: 60))
        clock.pause(now: start.addingTimeInterval(30))
        let reopened = SessionClock(fileURL: file)
        #expect(reopened.timer?.drill == drill && reopened.remaining() == 330)
        reopened.resume(now: start.addingTimeInterval(100))
        reopened.finish(completed: true)
        #expect(reopened.pending.count == 1 && reopened.pending.first?.seconds == 360)
        #expect(reopened.pending.first?.drill == drill)
    }
}
