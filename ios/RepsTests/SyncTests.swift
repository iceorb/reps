import Foundation
import Testing
import SwiftUI
import UIKit
@testable import Reps

// MARK: - Helpers

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

private func song(_ id: String, _ notes: String? = nil, at stamp: Date? = nil, kind: SongKind = .text) -> Song {
    Song(id: id, title: id.capitalized, kind: kind, sections: [TabSection(name: "Intro", text: "e|--0--|")],
         notes: notes, libraryOrder: 1, updatedAt: stamp)
}

private func session(_ id: String, minutes: Int = 10, ended: Date = t0, at stamp: Date? = nil) -> PracticeSession {
    PracticeSession(id: id, songId: "a", songTitle: "A", startedAt: ended.addingTimeInterval(-Double(minutes * 60)),
                    endedAt: ended, seconds: minutes * 60, updatedAt: stamp)
}

private func tempDirectory(_ name: String = "reps-sync") -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private let pdfBytes = Data("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n".utf8)

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private final class FakeConflicts: SyncConflictSource, @unchecked Sendable {
    var pending: [String: [Data]] = [:]
    var resolved: [String] = []
    func versions(of url: URL) -> [Data]? { pending[url.lastPathComponent] ?? [] }
    func resolve(_ url: URL) {
        resolved.append(url.lastPathComponent)
        pending[url.lastPathComponent] = nil
    }
}

/// One device: its own library directory, syncing with a shared folder.
@MainActor
private final class Device {
    let directory = tempDirectory("reps-device")
    let store: LibraryStore
    let sync: LibrarySync

    init(_ folder: URL, seeds: [Song] = [], conflicts: SyncConflictSource = FileVersionConflicts()) {
        store = LibraryStore(directory: directory, seeds: seeds)
        sync = LibrarySync(store: store, folder: SyncFolder(root: folder, conflicts: conflicts))
    }

    @discardableResult func pass() async throws -> SyncReport { try await sync.pass() }

    var library: SyncLibrary { SyncCodec.canonical(store.syncLibrary()) }

    func pdf(_ id: String) -> Data? {
        store.song(id: id).flatMap { store.pdfURL(for: $0) }.flatMap { try? Data(contentsOf: $0) }
    }
}

@MainActor
private func expectConverged(_ a: Device, _ b: Device, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    #expect(a.library == b.library, sourceLocation: sourceLocation)
    #expect(a.store.songs.map(\.id) == b.store.songs.map(\.id), sourceLocation: sourceLocation)
    #expect(a.store.sessions.map(\.id) == b.store.sessions.map(\.id), sourceLocation: sourceLocation)
    for song in a.store.songs where song.kind == .pdf {
        #expect(a.pdf(song.id) != nil && a.pdf(song.id) == b.pdf(song.id), "PDF for \(song.id)", sourceLocation: sourceLocation)
    }
    // Settled: another round reads everything and changes nothing.
    #expect(try await a.pass().changedNothing, sourceLocation: sourceLocation)
    #expect(try await b.pass().changedNothing, sourceLocation: sourceLocation)
}

private func files(in folder: URL, _ directory: String) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(directory).path)) ?? []).sorted()
}

// MARK: - Merge rules

struct SyncMergeTests {
    @Test func editVersusEditKeepsTheNewer() {
        let older = SyncRecord.live(song("a", "old", at: at(1))), newer = SyncRecord.live(song("a", "new", at: at(2)))
        #expect(SyncMerge.song(older, newer) == newer)
        #expect(SyncMerge.song(newer, older) == newer)
        #expect(SyncMerge.song(newer, newer) == newer)
    }

    @Test func editVersusDelete() {
        let edit = SyncRecord.live(song("a", "x", at: at(5)))
        // A delete after the edit wins, in either order.
        #expect(SyncMerge.song(edit, .deleted(at(6))) == .deleted(at(6)))
        #expect(SyncMerge.song(.deleted(at(6)), edit) == .deleted(at(6)))
        // An edit after the delete brings the song back.
        #expect(SyncMerge.song(edit, .deleted(at(4))) == edit)
        #expect(SyncMerge.song(.deleted(at(4)), edit) == edit)
        // A tie goes to the delete, and a never-edited song cannot outlive one.
        #expect(SyncMerge.song(edit, .deleted(at(5))) == .deleted(at(5)))
        #expect(SyncMerge.song(.live(song("a")), .deleted(at(-999))) == .deleted(at(-999)))
        #expect(SyncMerge.song(.deleted(at(1)), .deleted(at(3))) == .deleted(at(3)))
    }

    @Test func sameTimestampPicksTheSameCopyOnEveryDevice() {
        let x = SyncRecord.live(song("a", "x", at: at(1))), y = SyncRecord.live(song("a", "y", at: at(1)))
        #expect(SyncMerge.song(x, y) == SyncMerge.song(y, x))
        let p = SyncRecord.live(session("s", minutes: 5, at: at(1))), q = SyncRecord.live(session("s", minutes: 9, at: at(1)))
        #expect(SyncMerge.session(p, q) == SyncMerge.session(q, p))
    }

    @Test func untouchedStarterGivesWayToAnEdit() {
        let starter = SyncRecord.live(song("a")), edited = SyncRecord.live(song("a", "mine", at: at(-5000)))
        #expect(SyncMerge.song(starter, edited) == edited)
        #expect(SyncMerge.song(edited, starter) == edited)
        // Two unedited copies from different app versions: the revised arrangement wins both ways.
        var revised = song("a", "revised")
        revised.arrangementRevision = 2
        #expect(SyncMerge.song(starter, .live(revised)) == .live(revised))
        #expect(SyncMerge.song(.live(revised), starter) == .live(revised))
    }

    @Test func sessionsUnionByIDAndNewerWins() {
        var a = SyncLibrary(), b = SyncLibrary()
        a.sessions = ["s1": .live(session("s1", minutes: 10, at: at(1))), "s2": .live(session("s2")), "s4": .deleted(at(9))]
        b.sessions = ["s1": .live(session("s1", minutes: 25, at: at(2))), "s3": .live(session("s3")), "s4": .live(session("s4", at: at(3)))]
        let merged = SyncMerge.library(a, b)
        #expect(merged.sessions.keys.sorted() == ["s1", "s2", "s3", "s4"])
        #expect(merged.sessions["s1"]?.value?.seconds == 25 * 60)
        #expect(merged.sessions["s4"] == .deleted(at(9)))
        #expect(merged == SyncMerge.library(b, a))
    }

    @Test func settingsMergePerKey() {
        var a = SyncedSettings(), b = SyncedSettings()
        a.dailyGoalMinutes = Stamped(value: 45, updatedAt: at(2))
        a.tempos = ["x": Stamped(value: 100, updatedAt: at(1)), "y": Stamped(value: 80, updatedAt: at(5))]
        b.dailyGoalMinutes = Stamped(value: 20, updatedAt: at(1))
        b.tempos = ["x": Stamped(value: 120, updatedAt: at(3)), "z": Stamped(value: 60, updatedAt: at(0))]
        let merged = SyncMerge.settings(a, b)
        #expect(merged.dailyGoalMinutes?.value == 45)
        #expect(merged.tempos.mapValues(\.value) == ["x": 120, "y": 80, "z": 60])
        #expect(merged == SyncMerge.settings(b, a))
    }

    /// Random libraries merged in every order and grouping give one answer.
    @Test func mergeIsOrderFreeAndIdempotent() {
        var generator = SeededGenerator(state: 42)
        func library() -> SyncLibrary {
            var library = SyncLibrary()
            for id in ["a", "b", "c", "d", "e", "f"] where Int.random(in: 0..<4, using: &generator) > 0 {
                let stamp: Date? = Bool.random(using: &generator) || Bool.random(using: &generator) ? at(Double(Int.random(in: 0..<4, using: &generator))) : nil
                let deleted = Int.random(in: 0..<4, using: &generator) == 0
                library.songs[id] = deleted ? .deleted(stamp ?? at(1)) : .live(song(id, "n\(Int.random(in: 0..<3, using: &generator))", at: stamp))
                library.sessions[id] = deleted ? .live(session(id, minutes: Int.random(in: 1..<4, using: &generator), at: stamp)) : .deleted(stamp ?? at(2))
            }
            if Bool.random(using: &generator) {
                library.settings.dailyGoalMinutes = Stamped(value: Int.random(in: 10..<13, using: &generator), updatedAt: at(Double(Int.random(in: 0..<3, using: &generator))))
            }
            library.settings.tempos["a"] = Stamped(value: Int.random(in: 60..<63, using: &generator), updatedAt: at(Double(Int.random(in: 0..<3, using: &generator))))
            return library
        }
        for _ in 0..<200 {
            let (x, y, z) = (library(), library(), library())
            let expected = SyncMerge.library(SyncMerge.library(x, y), z)
            #expect(SyncMerge.library(x, SyncMerge.library(y, z)) == expected)
            #expect(SyncMerge.library(SyncMerge.library(z, x), y) == expected)
            #expect(SyncMerge.library(SyncMerge.library(y, z), x) == expected)
            #expect(SyncMerge.library(expected, x) == expected)
            #expect(SyncMerge.library(expected, expected) == expected)
            #expect(SyncMerge.changes(from: expected, to: SyncMerge.library(expected, y)).isEmpty)
        }
    }

    @Test func changesHoldOnlyWhatTheBaseLacks() {
        var base = SyncLibrary(), other = SyncLibrary()
        base.songs = ["a": .live(song("a", "mine", at: at(5))), "b": .live(song("b", at: at(1)))]
        other.songs = ["a": .live(song("a", "theirs", at: at(2))), "b": .deleted(at(3)), "c": .live(song("c", at: at(1)))]
        let changes = SyncMerge.changes(from: base, to: SyncMerge.library(base, other))
        #expect(changes.songs.keys.sorted() == ["b", "c"])
        #expect(changes.songs["b"] == .deleted(at(3)))
    }
}

// MARK: - Layout

struct SyncLayoutTests {
    @Test func storedDatesRoundTripExactly() {
        var generator = SeededGenerator(state: 7)
        for _ in 0..<2000 {
            let date = Date(timeIntervalSince1970: Double.random(in: 1_500_000_000..<2_000_000_000, using: &generator))
            let once = SyncCodec.canonical([date])
            #expect(SyncCodec.canonical(once) == once)
            #expect(SyncCodec.bytes(once) == SyncCodec.bytes([date]))
            #expect(SyncCodec.canonical([RepsJSON.nextStamp(after: date)])[0] > once[0])
        }
    }

    @Test func libraryRoundTripsThroughItsFiles() throws {
        var library = SyncLibrary()
        library.songs = ["a b/c": .live(song("a b/c", "n", at: at(1))), "gone": .deleted(at(2))]
        let november = Date(timeIntervalSince1970: 1_795_000_000), december = Date(timeIntervalSince1970: 1_797_000_000)
        library.sessions = ["s1": .live(session("s1", ended: november, at: at(1))), "s2": .live(session("s2", ended: december)),
                            "s3": .deleted(december)]
        library.settings.dailyGoalMinutes = Stamped(value: 40, updatedAt: at(3))
        library.settings.tempos = ["a b/c": Stamped(value: 96, updatedAt: at(4))]

        let files = SyncLayout.files(for: library)
        #expect(files.keys.sorted() == ["Sessions/2026-11.json", "Sessions/2026-12.json", "Settings/settings.json",
                                        "Songs/a%20b%2Fc.json", "Songs/gone.json"])
        var read = SyncLibrary()
        for (path, file) in files {
            let again = SyncLayout.read(try file.encoded(), at: path, into: &read)
            #expect(again == file)
            #expect(again?.canonicalPath == path)
        }
        #expect(read == library)
        // Nothing device-local is in a synced file.
        let text = try files.values.map { String(decoding: try $0.encoded(), as: UTF8.self) }.joined()
        #expect(!text.contains("haptics") && !text.contains("selectedSongID"))
    }

    @Test func damagedFilesAreNotRecords() {
        var library = SyncLibrary()
        #expect(SyncLayout.read(Data("{\"id\":\"a\",\"song\":{\"title\":".utf8), at: "Songs/a.json", into: &library) == nil)
        #expect(SyncLayout.read(Data(), at: "Sessions/2026-12.json", into: &library) == nil)
        #expect(SyncLayout.read(Data("[1]".utf8), at: "Settings/settings.json", into: &library) == nil)
        #expect(library.isEmpty)
    }

    @Test func names() {
        var tab = song("3f2a9c1d-0000-4000-8000-000000000000", kind: .pdf)
        tab.title = "Black/bird: live?"
        let name = SyncLayout.pdfName(for: tab)
        let tag = SyncLayout.pdfTag(songID: tab.id)
        #expect(name == "Black bird live (\(tag)).pdf")
        #expect(SyncLayout.pdfTag(inFileName: name) == tag)
        #expect(SyncLayout.pdfTag(inFileName: "Renamed by hand (\(tag)).PDF") == tag)
        #expect(SyncLayout.pdfTag(inFileName: "Blackbird.pdf") == nil)
        #expect(SyncLayout.pdfTag(inFileName: "\(name.dropLast(4)) 2.pdf") == nil)
        tab.fileName = "..My Scan_01.pdf"
        #expect(SyncLayout.pdfName(for: tab) == "My Scan_01 (\(tag)).pdf")

        #expect(SyncLayout.isDuplicate("Songs/abc 2.json", of: "Songs/abc.json"))
        #expect(SyncLayout.isDuplicate("Songs 12", of: "Songs") && !SyncLayout.isDuplicate("Songs old", of: "Songs"))
        #expect(!SyncLayout.isDuplicate("Songs/abc.json", of: "Songs/abc.json"))
        #expect(!SyncLayout.isDuplicate("Songs/abc copy.json", of: "Songs/abc.json"))
        #expect(SyncLayout.listedName(".abc.json.icloud")?.name == "abc.json")
        #expect(SyncLayout.listedName(".DS_Store") == nil)
        #expect(SyncLayout.inboxSongID(path: "Tabs/Beatles/Blackbird.TXT") == SyncLayout.inboxSongID(path: "Tabs/beatles/blackbird.txt"))
        #expect(SyncLayout.inboxSongID(path: "Tabs/a.txt") != SyncLayout.inboxSongID(path: "Tabs/b.txt"))
        #expect(SyncLayout.month(of: Date(timeIntervalSince1970: 1_798_761_599)) == "2026-12")
        #expect(SyncLayout.month(of: Date(timeIntervalSince1970: 1_798_761_600)) == "2027-01")
    }

    @Test func pickedFolderRoot() {
        let drive = URL(fileURLWithPath: "/drive/Music", isDirectory: true)
        #expect(BookmarkedFolder.libraryRoot(in: drive, containing: ["Other"]).lastPathComponent == "Reps")
        #expect(BookmarkedFolder.libraryRoot(in: drive, containing: [".reps-library.json.icloud"]) == drive)
        let named = URL(fileURLWithPath: "/drive/reps", isDirectory: true)
        #expect(BookmarkedFolder.libraryRoot(in: named, containing: []) == named)
    }

    /// The simulator has no iCloud account, so the container must report why, not hand back a folder.
    @Test func containerSaysWhyItIsUnavailable() {
        #expect(throws: SyncError.unavailable(.notSignedIn)) { _ = try ICloudContainer().open() }
    }

    @Test func bookmarkedFolderOpens() throws {
        let picked = tempDirectory("Guitar")
        let mount = try BookmarkedFolder(bookmark: try BookmarkedFolder.bookmark(for: picked)).open()
        #expect(mount.root.resolvingSymlinksInPath().path == picked.appendingPathComponent("Reps").resolvingSymlinksInPath().path)
        #expect(!mount.isContainer)
        mount.close()
        #expect(throws: SyncError.unavailable(.folderMissing)) { _ = try BookmarkedFolder(bookmark: Data([1, 2, 3])).open() }
    }
}

// MARK: - Two devices, one folder

@MainActor
struct SyncFolderTests {
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6])
    func twoDevicesConvergeInAnyOrder(seed: UInt64) async throws {
        let folder = tempDirectory()
        let a = Device(folder, seeds: StarterCatalog.seeds()), b = Device(folder, seeds: StarterCatalog.seeds())
        var generator = SeededGenerator(state: seed)
        /// A random order of passes in which each device syncs at least once.
        func passes(_ count: Int) async throws {
            var order = (0..<count).map { _ in Bool.random(using: &generator) }
            if Set(order).count == 1 { order[count - 1].toggle() }
            for first in order { try await (first ? a : b).pass() }
        }

        // Both devices already have data before either syncs.
        a.store.updateSong("seasons-wave-to-earth") { $0.notes = "slow down bar 9" }
        let riff = a.store.importText(title: "Riff", artist: nil, text: "e|--0-3-5--|")
        let scan = try #require(a.store.importPDF(title: "Etude", artist: "Sor", data: pdfBytes, fileName: "Etude No 1.pdf"))
        a.store.recordSession(session("a1", ended: Date().addingTimeInterval(-86_400)))
        b.store.updateSong("kilby-girl-the-backseat-lovers") { $0.bpm = 72 }
        b.store.deleteSong(id: "hey-jude-the-beatles")
        let chart = try #require(b.store.importPDF(title: "Chart", artist: nil, data: pdfBytes + Data("b".utf8), fileName: nil))
        b.store.recordSession(session("b1", minutes: 20))
        b.store.prefs.dailyGoalMinutes = 45
        try await passes(4)

        // Then they keep editing between passes: the same song, deletes, tempos, sessions.
        a.store.updateSong("kilby-girl-the-backseat-lovers") { $0.notes = "from A" }
        a.store.deleteSong(id: "watchtower-jimi-hendrix")
        a.store.prefs.tempos["seasons-wave-to-earth"] = 66
        a.store.deleteSession(id: "a1")
        try await passes(3)
        b.store.updateSong("kilby-girl-the-backseat-lovers") { $0.notes = "from B, later" }
        b.store.updateSong(riff.id) { $0.title = "Riff in E" }
        b.store.deleteSong(id: chart.id)
        b.store.recordSession(session("b2", minutes: 5, at: Date()))
        b.store.prefs.tempos["seasons-wave-to-earth"] = 70
        try await passes(5)
        try await a.pass()
        try await b.pass()
        try await a.pass()

        try await expectConverged(a, b)
        for store in [a.store, b.store] {
            #expect(store.song(id: "seasons-wave-to-earth")?.notes == "slow down bar 9")
            #expect(store.song(id: "kilby-girl-the-backseat-lovers")?.notes == "from B, later")
            #expect(store.song(id: "hey-jude-the-beatles") == nil && store.song(id: "watchtower-jimi-hendrix") == nil)
            #expect(store.song(id: chart.id) == nil)
            #expect(store.song(id: riff.id)?.title == "Riff in E")
            #expect(store.sessions.map(\.id).sorted() == ["b1", "b2"])
            #expect(store.prefs.dailyGoalMinutes == 45)
            #expect(store.prefs.tempos["seasons-wave-to-earth"] == 70)
        }
        #expect(b.pdf(scan.id) == pdfBytes)
        // The folder holds a readable copy of the kept PDF and nothing for the deleted one.
        #expect(files(in: folder, "PDFs") == ["Etude No 1 (\(SyncLayout.pdfTag(songID: scan.id))).pdf"])
        #expect(files(in: folder, "Songs").count == a.library.songs.count)
    }

    @Test func firstSyncMergesBothSidesAndDeletesStayDeleted() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        a.store.saveSong(song("only-a"))
        a.store.saveSong(song("shared", "A's"), now: at(1))
        b.store.saveSong(song("only-b"))
        b.store.saveSong(song("shared", "B's"), now: at(2))
        try await a.pass()
        #expect(try await b.pass().applied == 1)
        try await a.pass()
        #expect(a.store.songs.map(\.id).sorted() == ["only-a", "only-b", "shared"])
        #expect(a.store.song(id: "shared")?.notes == "B's")

        // A deletes; B, which still has the song, must not bring it back.
        a.store.deleteSong(id: "only-b")
        try await b.pass()
        try await a.pass()
        try await b.pass()
        #expect(b.store.song(id: "only-b") == nil)
        let tombstone = try Data(contentsOf: folder.appendingPathComponent(SyncLayout.songPath(id: "only-b")))
        #expect(try SyncCodec.decode(SongFile.self, from: tombstone).deletedAt != nil)
        try await expectConverged(a, b)
    }

    @Test func offlineDeviceComesBack() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        let now = Date()
        let earlier = now.addingTimeInterval(-3600)
        for id in ["kept", "edited-late", "edited-early", "deleted-there"] { a.store.saveSong(song(id), now: earlier) }
        a.store.recordSession(session("s1", at: earlier))
        try await a.pass()
        try await b.pass()

        // B goes offline and keeps working; A carries on and syncs.
        b.store.saveSong(song("edited-early", "B, before A deleted it"), now: now.addingTimeInterval(-600))
        b.store.deleteSong(id: "deleted-there")
        b.store.recordSession(session("offline", minutes: 30))
        a.store.deleteSong(id: "edited-early")
        a.store.deleteSong(id: "edited-late")
        a.store.saveSong(song("deleted-there", "A, before B deleted it"), now: now.addingTimeInterval(-300))
        a.store.saveSong(song("kept", "A"), now: now.addingTimeInterval(-60))
        try await a.pass()
        try await a.pass()
        // An edit made after A's delete brings that song back.
        b.store.saveSong(song("edited-late", "B, after A deleted it"), now: now.addingTimeInterval(600))
        b.store.saveSong(song("kept", "B"), now: now.addingTimeInterval(-300))

        try await b.pass()
        try await a.pass()
        try await b.pass()
        try await expectConverged(a, b)
        #expect(a.store.song(id: "edited-early") == nil)
        #expect(a.store.song(id: "deleted-there") == nil)
        #expect(a.store.song(id: "edited-late")?.notes == "B, after A deleted it")
        #expect(a.store.song(id: "kept")?.notes == "A")
        #expect(a.store.sessions.map(\.id).sorted() == ["offline", "s1"])
    }

    @Test func slowClockStillWinsAfterSyncing() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        // A's clock runs an hour ahead of B's.
        a.store.saveSong(song("x", "A"), now: at(3600))
        a.store.recordSession(session("s", minutes: 10, at: at(3600)))
        try await a.pass()
        try await b.pass()
        // B has seen A's edit, so B's next edit and delete sort after it whatever B's clock says.
        b.store.saveSong(song("x", "B"), now: at(10))
        b.store.recordSession(session("s", minutes: 15, at: at(10)), now: at(10))
        try await b.pass()
        try await a.pass()
        #expect(a.store.song(id: "x")?.notes == "B")
        #expect(a.store.sessions.first?.seconds == 15 * 60)
        try await expectConverged(a, b)
    }

    @Test func duplicateFilesMergeAndAreTidied() async throws {
        let folder = tempDirectory()
        let a = Device(folder)
        a.store.saveSong(song("x", "current"), now: at(5))
        a.store.recordSession(session("s1", at: at(1)))
        try await a.pass()
        // iCloud's "name 2" copies: an older song, a newer one, and a month file with one more session.
        let songs = folder.appendingPathComponent("Songs")
        try SyncCodec.encode(SongFile(id: "x", record: .live(song("x", "older", at: at(1))))).write(to: songs.appendingPathComponent("x 2.json"))
        try SyncCodec.encode(SongFile(id: "x", record: .live(song("x", "newest", at: at(9))))).write(to: songs.appendingPathComponent("x 3.json"))
        var month = SessionMonthFile()
        month.month = SyncLayout.month(of: t0)
        month.sessions = [session("s1", minutes: 99, at: at(0)), session("s2", at: at(1)), session("s2", minutes: 44, at: at(2))]
        try SyncCodec.encode(month).write(to: folder.appendingPathComponent("Sessions/\(month.month) 2.json"))
        // And a whole duplicated folder, from two devices creating `Songs` at the same moment.
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Songs 2"), withIntermediateDirectories: true)
        try SyncCodec.encode(SongFile(id: "z", record: .live(song("z", "only in the duplicate folder", at: at(1)))))
            .write(to: folder.appendingPathComponent("Songs 2/z.json"))

        let report = try await a.pass()
        #expect(report.applied == 3)
        #expect(a.store.song(id: "x")?.notes == "newest")
        #expect(a.store.song(id: "z")?.notes == "only in the duplicate folder")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Songs 2").path))
        #expect(a.store.sessions.map(\.id).sorted() == ["s1", "s2"])
        #expect(a.store.sessions.first { $0.id == "s1" }?.seconds == 600)
        #expect(a.store.sessions.first { $0.id == "s2" }?.seconds == 44 * 60)
        #expect(files(in: folder, "Songs") == ["x.json", "z.json"])
        #expect(files(in: folder, "Sessions") == ["\(month.month).json"])
        #expect(try await a.pass().changedNothing)
    }

    @Test func damagedFileIsReportedAndLeftAlone() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        a.store.saveSong(song("good"))
        a.store.saveSong(song("bad", "local copy"))
        try await a.pass()
        let bad = folder.appendingPathComponent(SyncLayout.songPath(id: "bad"))
        let garbage = Data("{\"id\":\"bad\",\"song\":{\"title\":\"half a fi".utf8)
        try garbage.write(to: bad)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("Sessions/2020-01.json"))

        a.store.updateSong("bad") { $0.notes = "edited after the damage" }
        a.store.updateSong("good") { $0.notes = "still syncs" }
        let report = try await a.pass()
        #expect(report.issues.count == 2)
        #expect(report.failures.isEmpty)
        #expect(try Data(contentsOf: bad) == garbage)
        #expect(a.store.song(id: "bad")?.notes == "edited after the damage")
        let other = try await b.pass()
        #expect(other.issues.count == 2)
        #expect(b.store.song(id: "good")?.notes == "still syncs")
        #expect(b.store.song(id: "bad") == nil)
    }

    @Test func newerSchemaIsNeverWritten() async throws {
        let folder = tempDirectory()
        var manifest = SyncManifest()
        manifest.schema = SyncLayout.schema + 1
        try SyncCodec.encode(manifest).write(to: folder.appendingPathComponent(SyncLayout.manifest))
        let a = Device(folder)
        a.store.saveSong(song("x"))
        await #expect(throws: SyncError.newerSchema(SyncLayout.schema + 1)) { _ = try await a.pass() }
        #expect(files(in: folder, "") == [SyncLayout.manifest])
        #expect(a.store.songs.count == 1)

        try Data("{}".utf8).write(to: folder.appendingPathComponent(SyncLayout.manifest))
        await #expect(throws: SyncError.unreadableManifest) { _ = try await a.pass() }
    }

    @Test func conflictVersionsAreMergedThenResolved() async throws {
        let folder = tempDirectory()
        let conflicts = FakeConflicts()
        let a = Device(folder, conflicts: conflicts), b = Device(folder)
        a.store.saveSong(song("x", "A"), now: at(1))
        a.store.saveSong(song("y", "A"), now: at(5))
        a.store.recordSession(session("s1", at: at(1)))
        try await a.pass()
        // iCloud kept another device's save of each file as a conflict version.
        var month = SessionMonthFile()
        month.month = SyncLayout.month(of: t0)
        month.sessions = [session("s2", at: at(1))]
        month.deleted = [.init(id: "s1", deletedAt: at(4))]
        conflicts.pending = [
            "x.json": [try SyncCodec.encode(SongFile(id: "x", record: .live(song("x", "the other device, later", at: at(2)))))],
            "y.json": [try SyncCodec.encode(SongFile(id: "y", record: .live(song("y", "the other device, earlier", at: at(3)))))],
            "\(month.month).json": [try SyncCodec.encode(month)],
        ]
        try await a.pass()
        #expect(conflicts.resolved.sorted() == ["\(month.month).json", "x.json", "y.json"])
        #expect(a.store.song(id: "x")?.notes == "the other device, later")
        #expect(a.store.song(id: "y")?.notes == "A")
        #expect(a.store.sessions.map(\.id) == ["s2"])
        try await b.pass()
        try await expectConverged(a, b)

        // A version that cannot be read is kept for later, not discarded.
        conflicts.resolved = []
        conflicts.pending = ["x.json": [Data("garbage".utf8)]]
        #expect(try await a.pass().issues.count == 1)
        #expect(conflicts.resolved.isEmpty)
    }

    @Test func fileChangedMidPassIsNotOverwritten() async throws {
        let root = tempDirectory()
        let folder = SyncFolder(root: root)
        var library = SyncLibrary()
        library.songs["x"] = .live(song("x", "first", at: at(1)))
        #expect(folder.write(library, over: try folder.scan()).written == 2)

        let scan = try folder.scan()
        let path = root.appendingPathComponent(SyncLayout.songPath(id: "x"))
        let theirs = try SyncCodec.encode(SongFile(id: "x", record: .live(song("x", "another device wrote this meanwhile", at: at(2)))))
        try theirs.write(to: path)
        library.songs["x"] = .live(song("x", "mine", at: at(3)))
        let outcome = folder.write(library, over: scan)
        #expect(outcome.stale && outcome.written == 0)
        #expect(try Data(contentsOf: path) == theirs)
        // The next pass sees their write and merges.
        #expect(folder.write(library, over: try folder.scan()).written == 1)
    }

    @Test func inboxTabsAreImportedOnceOnEveryDevice() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        try await a.pass()
        let inbox = folder.appendingPathComponent(SyncLayout.inbox)
        try FileManager.default.createDirectory(at: inbox.appendingPathComponent("Beatles"), withIntermediateDirectories: true)
        try Data("[Intro]\ne|--0--3--|\n".utf8).write(to: inbox.appendingPathComponent("Beatles/black_bird.txt"))
        try Data("e|--5--7--|".utf8).write(to: inbox.appendingPathComponent("Etude.tab"))
        try pdfBytes.write(to: inbox.appendingPathComponent("Lesson 4.pdf"))
        try Data("not a pdf".utf8).write(to: inbox.appendingPathComponent("broken.pdf"))
        try Data([0, 1, 2]).write(to: inbox.appendingPathComponent("notes.docx"))

        // A imports them; B gets the songs as records and does not import the files again.
        #expect(try await a.pass().imported == 3)
        #expect(try await b.pass().imported == 0)
        #expect(try await a.pass().imported == 0)
        try await b.pass()
        #expect(a.store.songs.map(\.title).sorted() == ["Etude", "Lesson 4", "black bird"])
        #expect(a.store.songs.first { $0.title == "black bird" }?.sections.map(\.name) == ["Intro"])
        let lesson = try #require(a.store.songs.first { $0.kind == .pdf })
        #expect(b.pdf(lesson.id) == pdfBytes)
        // The inbox file is the folder's copy of that PDF; it is not uploaded a second time.
        #expect(files(in: folder, "PDFs").isEmpty)
        #expect(files(in: folder, "Tabs").count == 5)
        try await expectConverged(a, b)

        // A fresh device that sees the file first gives it the same id.
        let c = Device(tempDirectory())
        try FileManager.default.createDirectory(at: c.sync.folder.root.appendingPathComponent("Tabs"), withIntermediateDirectories: true)
        try pdfBytes.write(to: c.sync.folder.root.appendingPathComponent("Tabs/Lesson 4.pdf"))
        try await c.pass()
        #expect(c.store.songs.map(\.id) == [lesson.id])

        // Deleting the song does not bring it back from the inbox, here or there.
        b.store.deleteSong(id: lesson.id)
        try await b.pass()
        #expect(try await a.pass().imported == 0)
        #expect(try await b.pass().imported == 0)
        #expect(a.store.song(id: lesson.id) == nil)
        #expect(FileManager.default.fileExists(atPath: inbox.appendingPathComponent("Lesson 4.pdf").path))
    }

    @Test func pdfCopiesFollowTheSong() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        let tab = try #require(a.store.importPDF(title: "Lágrima", artist: "Tárrega", data: pdfBytes, fileName: "lagrima.pdf"))
        try await a.pass()
        let name = "lagrima (\(SyncLayout.pdfTag(songID: tab.id))).pdf"
        #expect(files(in: folder, "PDFs") == [name])
        let before = b.store.pdfRevision
        #expect(try await b.pass().pdfsArrived == 1)
        #expect(b.pdf(tab.id) == pdfBytes)
        #expect(b.store.pdfRevision > before)

        // Deleted on B: the folder's copy goes, and A's local copy with it.
        b.store.deleteSong(id: tab.id)
        try await b.pass()
        #expect(files(in: folder, "PDFs").isEmpty)
        try await a.pass()
        #expect(a.store.song(id: tab.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: LibraryStore.pdfFile(forSongID: tab.id, in: a.store.pdfDirectory!).path))
        try await expectConverged(a, b)
    }

    @Test func localPrefsStayLocal() async throws {
        let folder = tempDirectory()
        let a = Device(folder), b = Device(folder)
        a.store.saveSong(song("x"))
        a.store.prefs.selectedSongID = "x"
        a.store.prefs.dailyGoalMinutes = 60
        a.store.prefs.tempos["x"] = 132
        try await a.pass()
        try await b.pass()
        #expect(b.store.prefs.selectedSongID == nil)
        #expect(b.store.prefs.dailyGoalMinutes == 60)
        #expect(b.store.prefs.tempos == ["x": 132])
        // A later change on B wins; reloading B from disk keeps it.
        b.store.prefs.dailyGoalMinutes = 25
        try await b.pass()
        try await a.pass()
        #expect(a.store.prefs.dailyGoalMinutes == 25)
        #expect(LibraryStore(directory: b.directory, seeds: []).prefs.dailyGoalMinutes == 25)
    }
}

// MARK: - Store bookkeeping and the engine

@MainActor
struct SyncStoreTests {
    @Test func undoneDeletesOutliveTheirTombstones() {
        let store = LibraryStore(directory: nil, seeds: [])
        let entry = session("s", at: at(0))
        store.recordSession(entry)
        store.saveSong(song("x", "keep"), now: at(0))

        store.deleteSession(id: "s")
        store.deleteSong(id: "x")
        guard case .deleted(let sessionGone) = store.syncLibrary().sessions["s"], case .deleted(let songGone) = store.syncLibrary().songs["x"] else {
            Issue.record("deletes leave tombstones")
            return
        }
        // Undo re-records the same session and re-saves the same song. Both must now be newer than the delete.
        store.recordSession(entry)
        store.saveSong(song("x", "keep"), now: at(0))
        #expect(store.syncLibrary().sessions["s"]?.value?.updatedAt ?? .distantPast > sessionGone)
        #expect(store.syncLibrary().songs["x"]?.value?.updatedAt ?? .distantPast > songGone)
        #expect(SyncMerge.song(store.syncLibrary().songs["x"]!, .deleted(songGone)).value?.notes == "keep")
    }

    @Test func syncStateSurvivesRelaunch() {
        let directory = tempDirectory("reps-device")
        let store = LibraryStore(directory: directory, seeds: [])
        store.saveSong(song("x"))
        store.deleteSong(id: "x")
        store.prefs.dailyGoalMinutes = 50
        var changes = 0
        store.onSyncableChange = { changes += 1 }
        store.prefs.selectedSongID = "y"
        #expect(changes == 0)
        store.prefs.tempos["y"] = 90
        #expect(changes == 1)
        let again = LibraryStore(directory: directory, seeds: []).syncLibrary()
        #expect(again.songs["x"] == SyncCodec.canonical(store.syncLibrary()).songs["x"])
        #expect(again.settings == SyncCodec.canonical(store.syncLibrary().settings))
    }

    @Test func applyKeepsAnEditMadeDuringThePass() {
        let store = LibraryStore(directory: nil, seeds: [])
        store.saveSong(song("x", "edited while the pass ran"), now: at(10))
        var changes = SyncLibrary()
        changes.songs["x"] = .live(song("x", "older remote copy", at: at(5)))
        changes.songs["y"] = .live(song("y", at: at(1)))
        #expect(store.applySync(changes) == 1)
        #expect(store.song(id: "x")?.notes == "edited while the pass ran")
        #expect(store.song(id: "y") != nil)
    }

    private func settled(_ engine: SyncEngine, _ done: () -> Bool) async throws {
        for _ in 0..<600 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(done(), "status \(engine.status)")
    }

    @Test func defaultSyncMergesExistingSessionsAndRespectsOptOut() async throws {
        let folder = tempDirectory()
        let device = Device(tempDirectory("unused")), other = Device(folder)
        let defaults = try #require(UserDefaults(suiteName: "reps.sync.tests.\(UUID().uuidString)"))
        device.store.saveSong(song("x", "before sync"))
        other.store.saveSong(song("from-other"))
        device.store.recordSession(session("iphone", minutes: 3))
        other.store.recordSession(session("ipad", minutes: 7))
        try await other.pass()

        let engine = SyncEngine(store: device.store, defaults: defaults, location: FixedFolder(url: folder))
        engine.start()
        #expect(engine.isEnabled)
        try await settled(engine) { engine.status == .upToDate }
        #expect(engine.lastSynced != nil)
        try await other.pass()
        #expect(device.store.sessions.map(\.id).sorted() == ["ipad", "iphone"])
        #expect(other.store.sessions == device.store.sessions)
        #expect(other.store.sessions.reduce(0) { $0 + $1.seconds } == 600)
        #expect(device.store.songs.map(\.id).sorted() == ["from-other", "x"])
        #expect(files(in: folder, "Songs") == ["from-other.json", "x.json"])

        // A local edit goes out on its own after the debounce.
        device.store.updateSong("x") { $0.notes = "pushed by the engine" }
        let file = folder.appendingPathComponent(SyncLayout.songPath(id: "x"))
        try await settled(engine) { (try? String(contentsOf: file, encoding: .utf8))?.contains("pushed by the engine") == true }

        // A change another device writes is picked up while the app is open.
        other.store.saveSong(song("arrived-later"))
        try await other.pass()
        try await settled(engine) { device.store.song(id: "arrived-later") != nil }

        try await settled(engine) { engine.status == .upToDate }
        engine.setEnabled(false)
        #expect(engine.status == .off)
        let snapshot = try Data(contentsOf: file)
        device.store.updateSong("x") { $0.notes = "local only now" }
        device.store.deleteSong(id: "from-other")
        try await Task.sleep(for: .seconds(3))
        #expect(try Data(contentsOf: file) == snapshot)
        #expect(files(in: folder, "Songs").count == 3)
        #expect(device.store.song(id: "x")?.notes == "local only now")
        #expect(SyncEngine(store: device.store, defaults: defaults, location: FixedFolder(url: folder)).isEnabled == false)
    }

    @Test func repeatedChangesPublishPracticeWhileEditsContinue() async throws {
        let folder = tempDirectory()
        let device = Device(folder)
        let defaults = try #require(UserDefaults(suiteName: "reps.sync.tests.\(UUID().uuidString)"))
        let engine = SyncEngine(store: device.store, defaults: defaults, location: FixedFolder(url: folder))
        engine.start()
        defer { engine.setEnabled(false) }
        try await settled(engine) { engine.status == .upToDate }

        let month = folder.appendingPathComponent(SyncLayout.monthPath(SyncLayout.month(of: t0)))
        for checkpoint in 1...20 where !FileManager.default.fileExists(atPath: month.path) {
            var row = session("counting", at: at(Double(checkpoint)))
            row.seconds = checkpoint
            row.source = .smart
            device.store.recordSession(row)
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(FileManager.default.fileExists(atPath: month.path))
        let other = Device(folder)
        try await other.pass()
        #expect(other.store.sessions.map(\.id) == ["counting"])
    }

    @Test func unreadableSessionMonthIsVisibleFromProfile() async throws {
        let folder = tempDirectory()
        let peer = Device(folder)
        peer.store.recordSession(session("handwriting-practice"))
        try await peer.pass()
        let file = folder.appendingPathComponent(SyncLayout.monthPath(SyncLayout.month(of: t0)))
        let intact = try Data(contentsOf: file)
        try Data("Unreadable session history".utf8).write(to: file, options: .atomic)
        let defaults = try #require(UserDefaults(suiteName: "reps.sync.tests.\(UUID().uuidString)"))
        let engine = SyncEngine(store: Device(folder).store, defaults: defaults, location: FixedFolder(url: folder))
        engine.start()
        defer { engine.setEnabled(false) }
        try await settled(engine) { !engine.issues.isEmpty }
        #expect(engine.historyStatusText == "Some files need attention")
        try intact.write(to: file, options: .atomic)
        engine.syncNow()
        try await settled(engine) { engine.issues.isEmpty && engine.status == .upToDate }
        #expect(engine.historyStatusText.hasPrefix("Synced"))
    }

    @Test func engineReportsWhyItCannotSync() async throws {
        struct Nowhere: SyncLocation {
            func open() throws -> SyncMount { throw SyncError.unavailable(.notSignedIn) }
        }
        let defaults = try #require(UserDefaults(suiteName: "reps.sync.tests.\(UUID().uuidString)"))
        let store = LibraryStore(directory: nil, seeds: [])
        let engine = SyncEngine(store: store, defaults: defaults, location: Nowhere())
        engine.start()
        engine.setEnabled(true)
        try await settled(engine) { engine.status == .unavailable(.notSignedIn) }
        store.saveSong(song("x"))
        #expect(store.songs.count == 1)
    }

    /// Writes the settings card as PNGs when `REPS_SNAPSHOT_DIR` is set (`TEST_RUNNER_REPS_SNAPSHOT_DIR=…`).
    @Test func settingsSectionRenders() async throws {
        let folder = tempDirectory()
        let defaults = try #require(UserDefaults(suiteName: "reps.sync.tests.\(UUID().uuidString)"))
        let store = LibraryStore(directory: tempDirectory("reps-device"), seeds: StarterCatalog.seeds())
        let engine = SyncEngine(store: store, defaults: defaults, location: FixedFolder(url: folder))
        engine.start()
        func snapshot(_ name: String) throws {
            let host = UIHostingController(rootView: SyncSettingsSection().environment(engine).padding(16).background(Theme.stage))
            host.overrideUserInterfaceStyle = .dark
            let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 560)
            window.rootViewController = host
            window.isHidden = false
            host.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            #expect(image.size.width == 390)
            if let directory = ProcessInfo.processInfo.environment["REPS_SNAPSHOT_DIR"] {
                try image.pngData()?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("sync-\(name).png"))
            }
            window.isHidden = true
        }
        engine.setEnabled(false)
        try snapshot("off")
        engine.setEnabled(true)
        try await settled(engine) { engine.status == .upToDate }
        try snapshot("on")
        engine.setEnabled(false)
    }
}
