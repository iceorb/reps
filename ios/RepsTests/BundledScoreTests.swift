import PDFKit
import Testing
import UIKit
@testable import Reps

@MainActor
struct BundledScoreTests {
    @Test func previousLibraryAddsNewScoresOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let seeds = StarterCatalog.seeds()
        let old = LibraryStore(directory: folder, seeds: seeds.filter { ($0.catalogVersion ?? 1) < 3 })
        old.updateSong("hey-jude-the-beatles") { $0.notes = "My practice notes" }
        old.deleteSong(id: "greensleeves")

        let upgraded = LibraryStore(directory: folder)
        #expect(upgraded.song(id: "hey-jude-the-beatles")?.notes == "My practice notes")
        #expect(upgraded.song(id: "greensleeves") == nil)
        for (id, pages) in [("seasons-wave-to-earth", 4), ("kilby-girl-the-backseat-lovers", 6), ("about-you-the-1975", 2)] {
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
        #expect(parts[4].events.flatMap(\.notes).allSatisfy { $0.pitch <= 69 })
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
}
