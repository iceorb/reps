import Foundation
import Testing
@testable import Reps

@MainActor
struct SongAnnotationTests {
    private func song(_ names: [String]) -> Song {
        Song(id: "study", title: "Practice piece", sections: names.map { TabSection(name: $0, text: "") })
    }

    @Test func sectionAnchorsFollowReorderingAndKeepOrphans() {
        let note = SongAnnotation(sectionName: "Verse", sectionIndex: 2, bar: 3, text: "Use the pinky here")
        #expect(note.resolvedSection(in: song(["Intro", "Break", "Verse"])) == 2)
        #expect(note.resolvedSection(in: song(["Verse", "Break", "Outro", "Verse"])) == 3)
        #expect(note.resolvedSection(in: song(["Intro", "Verse", "Break", "Verse"])) == 1)
        var changed = song(["Intro", "Tag"])
        changed.upsertAnnotation(note)
        #expect(note.resolvedSection(in: changed) == nil)
        #expect(changed.annotations?.first?.location == "Verse · Bar 3")
        let pdf = Song(id: "pdf", title: "Score", kind: .pdf, sections: [])
        let pdfNote = SongAnnotation(sectionName: "PDF", sectionIndex: 0, bar: 18, text: "Change position")
        #expect(pdfNote.resolvedSection(in: pdf) == 0)
    }

    @Test func editsAndDeletionPersistIndependentlyFromSongNotes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(directory: directory, seeds: [])
        var seed = song(["Intro", "Verse"])
        seed.notes = "Keep this general note"
        store.saveSong(seed)
        var first = SongAnnotation(sectionName: "Intro", sectionIndex: 0, text: "Light touch")
        let second = SongAnnotation(sectionName: "Verse", sectionIndex: 1, bar: 2, text: "Mute with the palm")
        store.updateSong(seed.id) { $0.upsertAnnotation(first); $0.upsertAnnotation(second) }
        first.bar = 4
        first.text = "Relax the thumb"
        store.updateSong(seed.id) { $0.upsertAnnotation(first) }
        let reopened = LibraryStore(directory: directory, seeds: [])
        #expect(reopened.song(id: seed.id)?.annotations == [first, second])
        reopened.updateSong(seed.id) { $0.removeAnnotation(id: first.id) }
        let saved = try #require(LibraryStore(directory: directory, seeds: []).song(id: seed.id))
        #expect(saved.annotations == [second])
        #expect(saved.notes == seed.notes)
        let older = SyncRecord<Song>.live(seed)
        #expect(SyncMerge.song(older, .live(saved)) == .live(saved))
    }

    @Test func webShapeAndLegacyRecordsDecode() throws {
        let decoder = RepsJSON.decoder()
        let legacy = #"{"id":"old","title":"Old","type":"text","sections":[]}"#
        #expect(try decoder.decode(Song.self, from: Data(legacy.utf8)).annotations == nil)
        let json = #"{"id":"old","title":"Old","type":"text","sections":[],"annotations":[{},{"id":"b10f9016-5580-4000-8888-f89869396821","sectionName":"Verse","sectionIndex":0,"bar":null,"text":"Ring out"}]}"#
        let restored = try decoder.decode(Song.self, from: Data(json.utf8))
        #expect(restored.annotations?.map(\.text) == ["Ring out"])
        let roundTrip = try decoder.decode(Song.self, from: RepsJSON.encoder().encode(restored))
        #expect(roundTrip.annotations == restored.annotations)
    }
}
