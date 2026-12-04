import Foundation
import Testing
@testable import Reps

@MainActor
private final class FakeMusicBackend: MusicBackend {
    struct Refused: Error {}

    var onEvent: ((MusicBackendEvent) -> Void)?
    var calls: [String] = []
    var refuses = false
    var duration: TimeInterval = 200
    var now: () -> Date = Date.init
    private var state = MusicPlaybackState(track: nil, isPlaying: false, position: 0, timestamp: .distantPast)

    func connect(playing trackURI: String?) async throws {
        calls.append("connect")
        if refuses { throw Refused() }
    }

    func play(trackURI: String) async throws {
        calls.append("play " + trackURI)
        if refuses { throw Refused() }
        let id = String(trackURI.split(separator: ":").last ?? "")
        state.track = MusicTrack(id: id, title: "Recording", artist: "Band", duration: duration)
        push(position: 0, playing: true)
    }

    func playbackState() async throws -> MusicPlaybackState { state }

    func resume() async throws {
        calls.append("resume")
        push(position: position, playing: true)
    }

    func pause() async throws {
        calls.append("pause")
        push(position: position, playing: false)
    }

    func seek(to seconds: TimeInterval) async throws {
        calls.append("seek \(Int(seconds))")
        push(position: seconds, playing: state.isPlaying)
    }

    /// The service starts something the app did not ask for.
    func playElsewhere(id: String) {
        state.track = MusicTrack(id: id, title: "Other", artist: "Someone", duration: 90)
        push(position: 0, playing: true)
    }

    private var position: TimeInterval {
        state.position + (state.isPlaying ? now().timeIntervalSince(state.timestamp) : 0)
    }

    private func push(position: TimeInterval, playing: Bool) {
        state.position = position
        state.isPlaying = playing
        state.timestamp = now()
        onEvent?(.playback(state))
    }
}

@MainActor
struct MusicPlayerTests {
    private final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        func advance(_ seconds: TimeInterval) { now += seconds }
    }

    private let clock = Clock()
    private let backend = FakeMusicBackend()
    private let song = Song(id: "hey-jude-the-beatles", title: "Hey Jude", artist: "The Beatles", sections: [])
    private let imported = Song(id: "my-tab", title: "Porch tune", artist: "Me", sections: [])
    private let trackID = "0aym2LBJBk9DAYuHHutrIl"

    private func connectedPlayer() async -> MusicPlayer {
        let clock = clock
        backend.now = { clock.now }
        let player = MusicPlayer(backend: backend, now: { clock.now })
        player.connect()
        await player.settle()
        return player
    }

    private func playingPlayer() async -> MusicPlayer {
        let player = await connectedPlayer()
        player.toggle(for: song)
        await player.settle()
        return player
    }

    @Test func recordingDrivesCursorDuringPauseSeekAndSectionEnd() async throws {
        let music = await connectedPlayer()
        var song = try #require(StarterCatalog.seeds().first { $0.id == "kilby-girl-the-backseat-lovers" })
        song.lastSection = 0
        let playback = PracticePlayback(music: music)
        playback.configure(song: song, tempo: 82)
        let cue = try #require(playback.recordingCue)
        #expect(cue.marks.last?.bar == 8)
        // Independent attacks measured on the album recording, outside the fitted endpoints.
        for (beat, observed) in [(1.0, 0.4876), (15.0, 5.6063), (23.0, 8.5333), (31.0, 11.4620)] {
            let predicted = try #require(cue.seconds(atBar: beat / 4))
            #expect(abs(predicted - observed) < 0.005)
        }
        #expect(abs((cue.seconds(atBar: 4) ?? 0) - 5.9725) < 0.0001)
        playback.playRecording()
        await music.settle()
        #expect(playback.recordingReady)
        #expect(!playback.player.isPlaying)
        clock.advance(5.9725)
        #expect(abs((playback.cursor()?.progress ?? -1) - 4) < 0.001)
        music.pause()
        await music.settle()
        clock.advance(12)
        #expect(abs((playback.cursor()?.progress ?? -1) - 4) < 0.001)
        music.seek(to: 0.12)
        await music.settle()
        #expect(playback.cursor()?.progress == 0)
        music.play()
        await music.settle()
        clock.advance(13)
        try await Task.sleep(for: .milliseconds(120))
        await music.settle()
        #expect(!music.isPlaying && playback.recordingRun == nil)
    }

    @Test func linkedStarterSectionsLoadTheirBundledRecordingTiming() throws {
        let playback = PracticePlayback()
        var used = Set<SectionRecordingCue>()
        for var song in StarterCatalog.seeds() where MusicPlayer.trackID(for: song) != nil {
            for index in song.sections.indices {
                song.lastSection = index
                playback.configure(song: song, tempo: song.bpm)
                let cue = try #require(playback.recordingCue, "Missing timing for \(song.title), section \(index)")
                #expect(used.insert(cue).inserted)
                if cue.chartBars != nil {
                    #expect(song.id == "kilby-girl-the-backseat-lovers" && index == 9)
                    #expect(cue.chartBars == 21 && cue.marks.last?.bar == 16.625)
                }
            }
        }
        #expect(used.count == 40)
        #expect(used.count == SectionRecordingCue.bundled.count)
    }

    @Test func presetsFollowAttacksBetweenTimingMarks() throws {
        // Recording seconds measured from transients between the stored anchors.
        let checks: [(String, Int, Double, Double)] = [
            ("ive-seen-it-olivia-dean", 0, 2.25, 8.088),
            ("hey-jude-the-beatles", 3, 4.25, 106.425),
            ("watchtower-jimi-hendrix", 1, 0.25, 1.524),
            ("seasons-wave-to-earth", 3, 4.25, 98.789),
            ("kilby-girl-the-backseat-lovers", 8, 18.25, 214.379),
            ("about-you-the-1975", 4, 7.75, 159.577)
        ]
        let songs = StarterCatalog.seeds()
        let playback = PracticePlayback()
        for (id, section, bar, observed) in checks {
            var song = try #require(songs.first { $0.id == id })
            song.lastSection = section
            playback.configure(song: song, tempo: song.bpm)
            let predicted = try #require(playback.recordingCue?.seconds(atBar: bar))
            #expect(abs(predicted - observed) < 0.040)
        }
    }

    @Test func changedChartAndWrongRecordingCannotUseAnImportedCue() throws {
        var song = try #require(StarterCatalog.seeds().first { $0.id == "kilby-girl-the-backseat-lovers" })
        let playback = PracticePlayback()
        playback.configure(song: song, tempo: song.bpm)
        let original = try #require(playback.recordingCue)
        #expect(!original.matches(track: "other", section: 0, digest: original.sectionDigest, bars: 8))
        #expect(!original.matches(track: original.trackID, section: 1, digest: original.sectionDigest, bars: 8))
        song.sections[0].text += "\nDifferent arrangement"
        playback.configure(song: song, tempo: song.bpm)
        #expect(playback.recordingCue == nil)
    }

    @Test func positionFollowsTheClockWhilePlaying() async {
        let player = await playingPlayer()
        #expect(player.isPlaying && player.songID == song.id && player.duration == 200)
        #expect(player.position(at: clock.now) == 0)
        clock.advance(12.5)
        #expect(player.position(at: clock.now) == 12.5)
        #expect(player.progress(at: clock.now) == 12.5 / 200)
        #expect(player.position(at: clock.now.addingTimeInterval(-60)) == 0)
        clock.advance(500)
        #expect(player.position(at: clock.now) == 200)
    }

    @Test func pauseHoldsThePositionAndResumeCarriesOn() async {
        let player = await playingPlayer()
        clock.advance(10)
        player.toggle(for: song)
        #expect(!player.isPlaying)
        await player.settle()
        clock.advance(30)
        #expect(player.position(at: clock.now) == 10)
        player.toggle(for: song)
        #expect(player.isPlaying)
        await player.settle()
        clock.advance(5)
        #expect(player.position(at: clock.now) == 15)
        #expect(backend.calls == ["connect", "play spotify:track:" + trackID, "pause", "resume"])
        #expect(player.position(at: clock.now) == 15)
    }

    @Test func seekAndSkipStayInsideTheTrack() async {
        let player = await playingPlayer()
        player.seek(to: -5)
        #expect(player.position(at: clock.now) == 0)
        player.seek(to: 999)
        #expect(player.position(at: clock.now) == 200)
        player.seek(to: 4)
        player.skip(by: -10)
        #expect(player.position(at: clock.now) == 0)
        player.skip(by: 10)
        clock.advance(2)
        #expect(player.position(at: clock.now) == 12)
        await player.settle()
        #expect(backend.calls.suffix(5) == ["seek 0", "seek 200", "seek 4", "seek 0", "seek 10"])
    }

    @Test func loopSendsThePositionBackToItsStart() async {
        let player = await playingPlayer()
        player.seek(to: 30)
        player.setLoopStart(at: 20)
        player.setLoopEnd(at: 40)
        #expect(player.loop == 20...40)
        clock.advance(6)
        player.tick()
        #expect(player.position(at: clock.now) == 36)
        clock.advance(5)
        #expect(player.position(at: clock.now) == 40)
        player.tick()
        #expect(player.position(at: clock.now) == 20)
        await player.settle()
        #expect(backend.calls.last == "seek 20")
        clock.advance(3)
        #expect(player.position(at: clock.now) == 23)
        player.clearLoop()
        clock.advance(60)
        player.tick()
        #expect(player.position(at: clock.now) == 83)
    }

    @Test func loopEndpointsDefaultAndGiveWay() async {
        let player = await playingPlayer()
        player.setLoopStart(at: 150)
        #expect(player.loop == 150...200)
        clock.advance(199.9)
        player.tick()
        #expect(player.position(at: clock.now) == 150)
        player.setLoopEnd(at: 170)
        #expect(player.loop == 150...170)
        player.setLoopStart(at: 180)
        #expect(player.loop == 180...200 && player.loopEnd == nil)
        player.setLoopEnd(at: 60)
        #expect(player.loop == 0...60 && player.loopStart == nil)
        player.pause()
        player.seek(to: 100)
        player.tick()
        #expect(player.position(at: clock.now) == 100)
    }

    @Test func holdersPauseMusicAndOnlyTheLastReleaseResumesIt() async {
        let player = await playingPlayer()
        clock.advance(8)
        player.suspend(for: "tuner")
        player.suspend(for: "other")
        #expect(!player.isPlaying)
        player.resume(for: "tuner")
        #expect(!player.isPlaying)
        clock.advance(20)
        player.resume(for: "other")
        #expect(player.isPlaying && player.position(at: clock.now) == 8)

        player.pause()
        player.suspend(for: "tuner")
        player.resume(for: "tuner")
        #expect(!player.isPlaying)

        player.play()
        player.suspend(for: "tuner")
        player.pause()
        player.resume(for: "tuner")
        #expect(!player.isPlaying)
        player.resume(for: "never held")
        #expect(!player.isPlaying)
    }

    @Test func playbackThatStartsDuringAHoldWaitsForTheRelease() async {
        let player = await connectedPlayer()
        player.suspend(for: "tuner")
        player.toggle(for: song)
        await player.settle()
        #expect(!player.isPlaying && player.hasTrack)
        await player.settle()
        #expect(backend.calls.last == "pause")
        player.resume(for: "tuner")
        #expect(player.isPlaying)
        await player.settle()
        #expect(backend.calls.last == "resume" && player.isPlaying)
    }

    @Test func readsTrackIDsFromExactLinksOnly() {
        func id(_ text: String) -> String? { MusicPlayer.trackID(from: URL(string: text)) }
        #expect(id("https://open.spotify.com/track/6tHVEMyRfxGgQuXRzl2yOF") == "6tHVEMyRfxGgQuXRzl2yOF")
        #expect(id("https://open.spotify.com/track/6tHVEMyRfxGgQuXRzl2yOF?si=abc123") == "6tHVEMyRfxGgQuXRzl2yOF")
        #expect(id("https://open.spotify.com/intl-de/track/6tHVEMyRfxGgQuXRzl2yOF/") == "6tHVEMyRfxGgQuXRzl2yOF")
        #expect(id("spotify:track:6tHVEMyRfxGgQuXRzl2yOF") == "6tHVEMyRfxGgQuXRzl2yOF")
        #expect(id("https://open.spotify.com/search/Porch%20tune%20Me") == nil)
        #expect(id("https://open.spotify.com/album/6tHVEMyRfxGgQuXRzl2yOF") == nil)
        #expect(id("https://open.spotify.com/track/") == nil)
        #expect(id("https://example.com/track/6tHVEMyRfxGgQuXRzl2yOF") == nil)
        #expect(id("spotify:album:6tHVEMyRfxGgQuXRzl2yOF") == nil)
        #expect(MusicPlayer.trackID(from: nil) == nil)
        #expect(MusicPlayer.trackID(for: song) == trackID)
        #expect(MusicPlayer.trackID(for: imported) == nil)
    }

    @Test func withoutABackendNothingChanges() async {
        let player = MusicPlayer(backend: nil)
        #expect(player.connection == .unavailable && !player.isAvailable)
        #expect(!player.canPlay(song) && !player.canPlay(imported))
        player.connect()
        #expect(!player.toggle(for: song))
        player.play()
        player.seek(to: 30)
        player.setLoopStart(at: 10)
        player.suspend(for: "tuner")
        player.resume(for: "tuner")
        await player.settle()
        #expect(player.connection == .unavailable)
        #expect(!player.hasTrack && !player.isPlaying && player.songID == nil && player.loop == nil && !player.failed)
        #expect(player.position(at: Date()) == 0)
    }

    @Test func songsWithOnlyASearchLinkStayOutOfThePlayer() async {
        let player = await connectedPlayer()
        #expect(player.canPlay(song) && !player.canPlay(imported))
        #expect(!player.toggle(for: imported))
        await player.settle()
        #expect(!player.hasTrack && backend.calls == ["connect"])
    }

    @Test func connectingReportsFailureQuietlyAndRecovers() async {
        backend.refuses = true
        let player = MusicPlayer(backend: backend)
        #expect(player.connection == .disconnected)
        #expect(!player.toggle(for: song))
        player.connect()
        #expect(player.connection == .connecting)
        await player.settle()
        #expect(player.connection == .disconnected && player.failed)
        backend.refuses = false
        player.connect()
        await player.settle()
        #expect(player.connection == .connected && !player.failed)

        backend.refuses = true
        #expect(player.toggle(for: song))
        #expect(player.isPlaying)
        await player.settle()
        #expect(!player.isPlaying && !player.hasTrack && player.failed)
    }

    @Test func anotherTrackIsNotTheSongOnTheStand() async {
        let player = await playingPlayer()
        player.setLoopStart(at: 10)
        backend.playElsewhere(id: "somethingElse")
        #expect(player.hasTrack && player.isPlaying)
        #expect(player.songID == nil && !player.isCurrent(song) && player.loop == nil)
        player.toggle(for: song)
        await player.settle()
        #expect(player.songID == song.id && player.isCurrent(song))
        #expect(player.position(at: clock.now) == 0)
    }
}
