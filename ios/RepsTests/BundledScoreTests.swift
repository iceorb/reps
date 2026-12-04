import PDFKit
import Testing
import UIKit
@testable import Reps

@MainActor
struct BundledScoreTests {
    @Test func previousLibraryAddsNewScoresOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = LibraryStore(directory: folder, seeds: StarterCatalog.initialSongs())
        old.updateSong("hey-jude-the-beatles") { $0.notes = "My practice notes" }
        old.updateSong("greensleeves") { $0.lastSection = 1 }
        old.updateSong("ode-to-joy") { $0.notes = "My personal arrangement" }

        let upgraded = LibraryStore(directory: folder)
        #expect(upgraded.song(id: "hey-jude-the-beatles")?.notes == "My practice notes")
        #expect(upgraded.song(id: "greensleeves") == nil)
        #expect(upgraded.song(id: "ode-to-joy")?.notes == "My personal arrangement")
        for (id, pages) in [("seasons-wave-to-earth", 4), ("kilby-girl-the-backseat-lovers", 6), ("about-you-the-1975", 2), (DailyDrill.songID, 8), ("moving-voices", 5),
                            ("about-you-easy", 2), ("about-you-johnmp", 4)] {
            let song = try #require(upgraded.song(id: id))
            let url = try #require(StarterCatalog.referencePDF(for: song))
            #expect(PDFDocument(url: url)?.pageCount == pages)
            #expect(UIImage(named: try #require(song.artwork?.assetName)) != nil)
        }
        upgraded.deleteSong(id: "seasons-wave-to-earth")
        #expect(LibraryStore(directory: folder).song(id: "seasons-wave-to-earth") == nil)
    }

    @Test func fingerstyleExcerptsPlayAtTheWrittenCapo() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "about-you-the-1975" })
        #expect(song.capo == 2 && song.bpm == 96)
        let parts = try song.sections.map {
            try PlaybackScore.read(systems: TabReader.score($0.text).playbackSystems, tuning: song.tuning, capo: song.capo).get()
        }
        #expect(parts.map { $0.bars.count } == [1, 8, 1, 4, 8, 3])
        #expect(parts[0].events.map { $0.notes.first?.pitch } == [62, 64, 66, 62, 64, 66, 64, 66])
        for part in parts.dropFirst() {
            let taps = part.events.filter { $0.notes.contains(.init(string: 5, pitch: nil)) }
            #expect(taps.map(\.at) == part.bars.indices.flatMap { [Double($0) + 0.25, Double($0) + 0.75] })
        }
        #expect(parts[4].events.flatMap(\.notes).compactMap(\.pitch).allSatisfy { $0 <= 69 })
    }

    @Test func mutedHitsKeepTheirStringAndTiming() throws {
        let lines = ["e|12Xx|", "B|--3-|", "G|----|", "D|----|", "A|----|", "E|----|"]
        let staff = TabReader.score(lines.joined(separator: "\n"))
        #expect(staff.systems.first?.strings.first?.notes.map(\.text) == ["12", "X", "x"])
        let score = try PlaybackScore.read(systems: staff.playbackSystems, tuning: nil, capo: 2).get()
        #expect(score.events.map(\.at) == [0, 0.5, 0.75])
        #expect(score.events[1].notes == [.init(string: 0, pitch: nil), .init(string: 1, pitch: 64)])
        #expect(score.events[2].notes == [.init(string: 0, pitch: nil)])
    }

    @Test func previousChartsGainMutedHitsWhileKeepingSavedEdits() throws {
        for (id, file) in [("about-you-the-1975", "about-you-v1"), ("kilby-girl-the-backseat-lovers", "kilby-girl-v1"),
                           ("ive-seen-it-olivia-dean", "ive-seen-it-v4")] {
            let latest = try #require(StarterCatalog.seeds().first { $0.id == id })
            let url = try #require(Bundle.main.url(forResource: file, withExtension: "txt"))
            var old = latest
            old.sections = TabReader.parseSections(try String(contentsOf: url, encoding: .utf8))
            old.arrangementRevision = id == "ive-seen-it-olivia-dean" ? 4 : nil
            old.notes = "My practice notes"
            let upgraded = StarterCatalog.reviseArrangement(old)
            #expect(upgraded.sections == latest.sections && upgraded.notes == old.notes)
            old.sections[0].text += "\nMy fingering"
            #expect(StarterCatalog.reviseArrangement(old).sections == old.sections)
        }
    }

    @Test func seasonsOpensWithTwoSinglePlucksAfterTheRest() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "seasons-wave-to-earth" })
        let intro = try #require(song.sections.first)
        let score = try PlaybackScore.read(systems: TabReader.score(intro.text).playbackSystems,
                                           tuning: song.tuning, capo: song.capo).get()
        let first = Array(score.events.prefix(2))
        #expect(first.map(\.at) == [0.5, 0.75])
        #expect(first.map(\.notes) == [[.init(string: 0, pitch: 69)], [.init(string: 1, pitch: 66)]])
    }
    @Test func easyAboutYouPlaysOneLowFretAtATime() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "about-you-easy" })
        #expect(song.tuning == "Standard" && song.capo == 2 && song.bpm == 60)
        let scores = try song.sections.map {
            try PlaybackScore.read(systems: TabReader.score($0.text).playbackSystems, tuning: song.tuning, capo: song.capo).get()
        }
        #expect(scores.map { $0.bars.count } == [1, 8, 1, 4, 8, 3])
        #expect(scores[0].events.map(\.at) == [0, 0.25, 0.5, 0.75])
        #expect(scores[0].events.map { $0.notes.first?.pitch } == [62, 64, 66, 64])
        let openPitches = [64, 59, 55, 50, 45, 40]
        for score in scores {
            for event in score.events {
                #expect(event.notes.count == 1)
                let note = try #require(event.notes.first)
                let pitch = try #require(note.pitch)
                #expect((0...3).contains(pitch - openPitches[note.string] - song.capo))
            }
        }
    }

    @Test func johnMPPlaysAllSeventyThreeBarsAtTheOriginalPitches() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "about-you-johnmp" })
        let scores = try song.sections.map {
            try PlaybackScore.read(systems: TabReader.score($0.text).playbackSystems, tuning: song.tuning, capo: song.capo).get()
        }
        #expect(scores.map { $0.bars.count } == [8, 16, 8, 16, 16, 9])
        #expect(scores[0].events.first?.notes.compactMap(\.pitch).sorted() == [38, 50, 57, 62])
        let harmonics = try #require(scores[3].events.first { $0.at == 0.25 })
        #expect(harmonics.notes.compactMap(\.pitch).sorted() == [62, 69, 74])
        let slide = scores[4].events.filter { $0.at >= 12.875 && $0.at < 13 }
        #expect(slide.map(\.at) == [12.875, 12.9375, 12.96875])
        #expect(scores[5].events.last?.at == 8.25)
    }

}
