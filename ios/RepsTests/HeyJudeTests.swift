import Foundation
import PDFKit
import Testing
@testable import Reps

struct HeyJudeTests {
    @Test func bundledScoreHasAllTenPages() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "hey-jude-the-beatles" })
        let url = try #require(StarterCatalog.referencePDF(for: song))
        let document = try #require(PDFDocument(url: url))
        #expect(document.pageCount == 10)
        #expect(document.page(at: 0)?.string?.contains("Hey Jude") == true)
        #expect(StarterCatalog.referencePDF(for: StarterCatalog.seeds()[0]) == nil)
    }

    @Test func beginnerSectionsKeepPlayableAccompaniment() throws {
        let song = try #require(StarterCatalog.seeds().first { $0.id == "hey-jude-the-beatles" })
        #expect(song.arrangementRevision == 3 && song.bpm == 74 && song.capo == 0)
        #expect(song.sections.map(\.name) == ["Verse 1", "Verse 2", "Chorus 1", "Verse 3", "Chorus 2", "Verse 4", "Outro"])
        #expect(song.sections.first?.text.hasPrefix("    F                   C\nHey Jude,") == true)
        let parts = try song.sections.map { section in
            try PlaybackScore.read(systems: TabReader.score(section.text).playbackSystems,
                                   tuning: song.tuning, capo: song.capo).get()
        }
        #expect(parts.map { $0.bars.count } == [8, 8, 13, 8, 13, 9, 4])
        #expect(parts.allSatisfy { !$0.events.isEmpty })
    }

    @Test @MainActor func beginnerMelodyInstallsOnceAlongsideSavedArrangement() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let previousSeeds = StarterCatalog.seeds().filter { ($0.catalogVersion ?? 1) < 8 }
        let old = LibraryStore(directory: folder, seeds: previousSeeds)
        old.updateSong("hey-jude-the-beatles") { $0.notes = "My accompaniment notes" }

        let upgraded = LibraryStore(directory: folder)
        let lesson = try #require(upgraded.song(id: "hey-jude-beginner"))
        #expect(lesson.arrangementRating.summary == "Beginner · Single-note melody")
        #expect(lesson.artwork == upgraded.song(id: "hey-jude-the-beatles")?.artwork)
        #expect(StarterCatalog.referencePDF(for: lesson) == nil)
        #expect(StarterCatalog.tutorialURL(for: lesson)?.absoluteString == "https://www.youtube.com/watch?v=V_EdincAbjk")
        #expect(upgraded.song(id: "hey-jude-the-beatles")?.notes == "My accompaniment notes")
        #expect(LibraryStore(directory: folder).songs.filter { $0.id == lesson.id }.count == 1)
        upgraded.deleteSong(id: lesson.id)
        #expect(LibraryStore(directory: folder).song(id: lesson.id) == nil)
    }

    @Test func migrationRetainsUserFields() throws {
        let original = try #require(StarterCatalog.initialSongs().first { $0.id == "hey-jude-the-beatles" })
        let latest = try #require(StarterCatalog.seeds().first { $0.id == original.id })
        #expect(StarterCatalog.reviseArrangement(original) == latest)
        var edited = original
        edited.title = "My Hey Jude"
        edited.bpm = 60
        edited.capo = 2
        edited.notes = "My own notes"
        edited.sections = [TabSection(name: "My arrangement", text: "e|--1--|")]
        edited.pinned = true
        edited.lastSection = 1
        edited.libraryOrder = 123
        var expected = edited
        expected.arrangementRevision = 3
        #expect(StarterCatalog.reviseArrangement(edited) == expected)
    }
}
