import Foundation
import Testing
@testable import Reps

struct StatsTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func date(_ day: String, _ hour: Int = 12) -> Date {
        let day = LocalDay(key: day)!
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour))!
    }

    func session(_ day: String, minutes: Int, song: String = "a") -> PracticeSession {
        let end = date(day)
        return PracticeSession(songId: song, songTitle: song, startedAt: end.addingTimeInterval(-Double(minutes * 60)), endedAt: end, seconds: minutes * 60)
    }

    @Test func streakContinuesThroughYesterday() {
        let sessions = [session("2026-11-28", minutes: 5), session("2026-11-29", minutes: 5), session("2026-11-30", minutes: 5)]
        #expect(PracticeStats.streak(sessions, now: date("2026-12-01", 9), calendar: calendar) == 3)
        #expect(PracticeStats.streak(sessions + [session("2026-12-01", minutes: 1)], now: date("2026-12-01", 13), calendar: calendar) == 4)
        #expect(PracticeStats.streak(sessions, now: date("2026-12-02"), calendar: calendar) == 0)
    }

    @Test func summaryRanges() {
        let sessions = [session("2026-12-01", minutes: 10), session("2026-11-30", minutes: 20), session("2026-11-15", minutes: 30), session("2026-10-01", minutes: 40)]
        let now = date("2026-12-01", 18)
        #expect(PracticeStats.summary(sessions, range: .all, now: now, calendar: calendar) == RangeSummary(seconds: 6000, sessions: 4, daysPracticed: 4))
        // Monday Nov 30 starts the week.
        #expect(PracticeStats.summary(sessions, range: .week, now: now, calendar: calendar).seconds == 1800)
        #expect(PracticeStats.summary(sessions, range: .month, now: now, calendar: calendar).seconds == 600)
    }

    @Test func passportCountsPracticeDaysAndDistinctSongs() {
        let entries = [session("2026-11-29", minutes: 1, song: FreePractice.id),
                       session("2026-11-30", minutes: 5, song: "exercise:chord changes"),
                       session("2026-12-01", minutes: 3, song: "about-you-easy"),
                       session("2026-12-02", minutes: 3, song: "about-you-johnmp"),
                       session("2026-12-02", minutes: 1, song: "first-position"),
                       session("2026-12-02", minutes: 0, song: "unplayed"),
                       session("2026-12-03", minutes: 5, song: "tomorrow")]
        let p = PracticeStats.passport(entries, through: LocalDay(date("2026-12-02"), calendar: calendar), calendar: calendar)
        #expect(p.songCount == 1)
        #expect(p.dayCount == 4)
        #expect(p.firstSong?.songId == "about-you-easy")
    }

    @Test func heatLevelsAndDuration() {
        #expect([0, 1, 299, 300, 599, 600, 1799, 1800].map(PracticeStats.heatLevel) == [0, 1, 1, 2, 2, 3, 3, 4])
        #expect(PracticeStats.formatDuration(3900) == "1 hr 5 min")
        #expect(PracticeStats.formatDuration(723) == "12 min 3 sec")
        #expect(PracticeStats.formatDuration(0) == "0 min")
    }

    @Test func rollingHeatmapHasRequestedWeeks() {
        let weeks = PracticeStats.heatmap([], period: .rollingWeeks(12), now: date("2026-12-01"), calendar: calendar)
        #expect(weeks.count == 12)
        #expect(weeks.last?.days.compactMap { $0 }.last?.isToday == true)
    }
}

struct TabTests {
    @Test func starterSeedsParseIntoSystems() {
        let seeds = StarterCatalog.seeds()
        #expect(seeds.map(\.id) == ["ive-seen-it-olivia-dean", "hey-jude-the-beatles", "watchtower-jimi-hendrix",
                                    "seasons-wave-to-earth", "kilby-girl-the-backseat-lovers", "about-you-the-1975", "first-position", "moving-voices",
                                    "about-you-easy", "about-you-johnmp", "hey-jude-beginner"])
        for song in seeds {
            for section in song.sections {
                let score = TabReader.score(section.text)
                #expect(!score.systems.isEmpty, "\(song.id) \(section.name)")
                #expect(!score.hasUnalignedTab)
                #expect(score.systems.allSatisfy { $0.strings.count == 6 && $0.playbackLines.count == 6 })
            }
        }
    }

    @Test func savedStartersMoveToTheLatestArrangement() throws {
        let latest = try #require(StarterCatalog.seeds().first { $0.id == "ive-seen-it-olivia-dean" })
        #expect(latest.arrangementRevision == 5 && latest.capo == 0 && latest.bpm == 91)
        let original = try #require(StarterCatalog.initialSongs().first { $0.id == latest.id })
        #expect(StarterCatalog.reviseArrangement(original) == latest)
        var edited = StarterCatalog.reviseArrangement(original)
        edited.arrangementRevision = 2
        edited.bpm = 60
        edited.sections = [TabSection(name: "Mine", text: "e|--0--|")]
        let moved = StarterCatalog.reviseArrangement(edited)
        #expect(moved.arrangementRevision == 5 && moved.bpm == 60 && moved.sections == edited.sections)
        let hand = try #require(StarterCatalog.initialSongs().first { $0.id == "greensleeves" })
        #expect(StarterCatalog.reviseArrangement(hand) == hand)
    }

    @Test func iveSeenItPlaysEveryPrintedBar() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "ive-seen-it-olivia-dean" })
        #expect(song.sections.map(\.name) == ["Intro", "Verse 1", "Verse 2", "Chorus", "Verse 3", "Verse 4"])
        let parts = try song.sections.map { section in
            try PlaybackScore.read(systems: TabReader.score(section.text).playbackSystems,
                                   tuning: song.tuning, capo: song.capo).get()
        }
        #expect(parts.map { $0.bars.count } == [5, 8, 8, 8, 8, 8])
        let opening = try #require(parts.first?.events.first)
        #expect(opening.at == 1 && opening.notes == [.init(string: 4, pitch: 52)])
        let ending = try #require(parts.last?.events.last)
        #expect(ending.at == 7 && ending.notes.map(\.pitch) == [68, 64, 59, 52])
    }

    @Test func systemLayout() {
        let lines = StarterCatalog.initialSongs()[0].sections[0].text.components(separatedBy: "\n")
        #expect(lines[0].trimmingCharacters(in: .whitespaces).hasPrefix("Am"))
        #expect(lines[1] == "e|--------------------|--------------------|")
        #expect(lines[5] == "A|-0------------------|-3------------------|")
    }

    @Test func sectionsSplitOnHeadings() {
        let sections = TabReader.parseSections("[Intro]\ne|--0--|\n\nVerse 2:\nla la\n[Am]\nmore")
        #expect(sections.map(\.name) == ["Intro", "Verse 2"])
        #expect(sections[1].text == "la la\n[Am]\nmore")
    }

    @Test func chordDiagrams() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "watchtower-jimi-hendrix" })
        let score = TabReader.score(song.sections[1].text)
        #expect(Fingerings.diagrams(for: score, tuning: "Standard").map(\.name) == ["Am", "G", "F"])
        #expect(Fingerings.diagram("Eb")?.baseFret == 6)
        #expect(Fingerings.diagrams(for: score, tuning: "Drop D").isEmpty)
    }
}

@MainActor
struct StoreTests {
    /// Text read from a scan is saved with the song, and songs saved before the field existed still decode.
    @Test func recognizedTextRoundTrip() throws {
        let scan = Song(id: "scan", title: "Scan", kind: .text, sections: [TabSection(name: "Tab", text: "e|--0--|")],
                        recognizedText: "Opening cycle\u{0C}Turnaround")
        let copy = try RepsJSON.decoder().decode(Song.self, from: RepsJSON.encoder().encode(scan))
        #expect(copy.recognizedText == "Opening cycle\u{0C}Turnaround")

        let old = Data(#"{"id":"old","title":"Old","type":"text","sections":[]}"#.utf8)
        #expect(try RepsJSON.decoder().decode(Song.self, from: old).recognizedText == nil)
    }
}

@MainActor
struct MetronomeTempoTests {
    @Test func resetStartsANewTapSequence() {
        let engine = MetronomeEngine()
        engine.tap(at: 1)
        engine.tap(at: 1.5)
        #expect(engine.bpm == 120)

        engine.resetTempo(to: 74)
        #expect(engine.bpm == 74)
        engine.tap(at: 2)
        #expect(engine.bpm == 74)
        engine.tap(at: 3)
        #expect(engine.bpm == 60)
    }
}

struct GuitarToneTests {
    @Test func preferencesFollowTheSong() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let title = "about-you-the-1975"
        for id in [title, "about-you-easy", "about-you-johnmp", "first-position", "ive-seen-it-olivia-dean"] {
            #expect(GuitarTone.preferred(for: id, defaults: defaults) == .fingerstyle)
        }
        #expect(GuitarTone.preferred(for: "other", defaults: defaults) == .acoustic)
        #expect(GuitarTone.preferred(for: "kilby-girl-the-backseat-lovers", defaults: defaults) == .electricLead)
        #expect(GuitarTone.preferred(for: "hey-jude-the-beatles", defaults: defaults) == .acoustic)
        GuitarTone.electricLead.save(for: title, defaults: defaults)
        #expect(GuitarTone.preferred(for: title, defaults: defaults) == .electricLead)
        #expect(GuitarTone.preferred(for: "other", defaults: defaults) == .acoustic)
        defaults.set("obsolete", forKey: "practice.guitarTone." + title)
        #expect(GuitarTone.preferred(for: title, defaults: defaults) == .fingerstyle)
    }

    @Test func classicTonesKeepTheReleasedFiltersAndFingerpickedChordsKeepTheirPinch() {
        var acoustic = GuitarToneFilter(tone: .acoustic)
        var lead = GuitarToneFilter(tone: .electricLead)
        #expect(acoustic.process(-0.8) == -0.8)
        let driven = (0..<480).map { _ in lead.process(1) }
        #expect(driven.last! > 0.25 && driven.last! <= 0.33)
        let pinch = FingerstyleStroke(bar: 0.125, beats: 4)
        #expect(pinch.strength < FingerstyleStroke(bar: 0, beats: 4).strength)
        #expect(GuitarTone.fingerstyle.stringSpacing < GuitarTone.acoustic.stringSpacing)
        #expect(pinch.velocity(string: 0, melody: 0, count: 2) > pinch.velocity(string: 5, melody: 0, count: 2))
    }
}

@MainActor
struct ShelfSelectionTests {
    @Test func draggingSelectsTheCenteredCaseWithoutOpeningIt() {
        let shelf = ShelfStageModel()
        let items = ["One", "Two", "Three"].map { ShelfStageModel.Item(id: $0, title: $0) }
        shelf.setSize(CGSize(width: 390, height: 320), topInset: 0)
        shelf.sync(items: items, selectedID: "One", animated: false)
        var changes: [String] = []
        var opened: [String] = []
        shelf.onSelect = { id in
            changes.append(id)
            shelf.sync(items: items, selectedID: id, animated: true)
        }
        shelf.onOpen = { opened.append($0) }
        shelf.panBegan()
        let step = shelf.layout.stepPoints
        shelf.panChanged(translation: -1.2 * step)
        #expect(shelf.focusIndex == 1)
        #expect(shelf.selectedID == "Two")
        shelf.panChanged(translation: -5 * step)
        shelf.panChanged(translation: -4 * step)
        shelf.panChanged(translation: -0.2 * step)
        #expect(changes == ["Two", "Three", "One"])
        #expect(opened.isEmpty)
    }
}
