import SwiftUI
import UIKit

/// The practice room's player: owns the `TabPlayer`, loads the section on the stand, and
/// publishes only what views need at a human pace (the chord sounding, the system the cursor
/// is in). Frame-rate positions are read straight from the player inside `TimelineView`s.
@MainActor
@Observable
final class PracticePlayback {
    /// Created on first use so discarded `@State` initial values never build an audio graph.
    @ObservationIgnored private(set) lazy var player: TabPlayer = makePlayer()

    /// The web's reason text when this section cannot be played; nil when it can.
    private(set) var unavailable: String?
    private(set) var tone: GuitarTone = .acoustic
    /// Chord label under the cursor, normalised as `Fingerings` names them.
    private(set) var soundingChord: String?
    /// Index (among systems) of the system the cursor is in.
    private(set) var activeSystem: Int?
    /// Counts bar downbeats while playing, for views that pulse with the music.
    private(set) var downbeats = 0
    private(set) var baseBPM = Song.defaultBPM
    var isFocused = false {
        didSet { updateIdleTimer() }
    }

    private(set) var playingSection: Int?
    private(set) var throughNotice: String?
    @ObservationIgnored private var sourceSong: Song?
    private struct Passage {
        let index: Int
        let firstBar: Int
        let notation: TabScore
        let audio: PlaybackScore
    }
    @ObservationIgnored private var passage: [Passage] = []
    private var loaded: Signature?
    @ObservationIgnored private var parsedSongID: String?
    @ObservationIgnored private var parsedSections: [Int: PreparedSection] = [:]

    struct PreparedSection {
        let text: String
        let tuning: String
        let capo: Int
        let kind: SongKind
        let score: TabScore
        let audio: Result<PlaybackScore, PlaybackScore.Unavailable>
    }
    @ObservationIgnored private var onsets: [[[Double]]] = []
    @ObservationIgnored private var chordMarks: [[(at: Double, name: String)]] = []
    @ObservationIgnored private var meter = (beats: 4, unit: 4)
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var stoppedByUser = false
    @ObservationIgnored private var heldIdleTimer = false
    @ObservationIgnored private var spectrum: (at: TimeInterval, bands: [Float]) = (0, [])

    private struct Signature: Equatable {
        var songID: String
        var section: Int
        var text: String
        var tuning: String
        var capo: Int
        var meter: String
        var kind: SongKind
        var cue: SectionRecordingCue?

        init(song: Song, index: Int) {
            songID = song.id
            section = index
            text = song.sections[safe: index]?.text ?? ""
            tuning = song.tuning
            capo = song.capo
            meter = song.meter
            kind = song.kind
            cue = song.sections[safe: index]?.recordingCue
        }
    }

    private let music: MusicPlayer
    private(set) var recordingCue: SectionRecordingCue?
    private(set) var recordingRun: UUID?
    private(set) var recordingReady = false
    var playsRecordingGuide = true
    var usesSpotify = false
    var playsThrough = false
    private var recordingThrough = false

    /// The reader can move independently of an active section or recording.
    var soundingSection: Int? { isPlaying ? playingSection ?? loaded?.section : nil }

    init(music: MusicPlayer = .shared) { self.music = music }

    var isPlaying: Bool { player.isPlaying || recordingRun != nil }
    var canPlay: Bool { unavailable == nil && player.score != nil }

    // MARK: Loading

    /// The parsed score for the song's current section; parsing is memoised on the section text.
    func tabScore(for song: Song) -> TabScore {
        preparedSection(for: song, index: playingSection ?? song.currentSectionIndex).score
    }

    func preparedSection(for song: Song, index: Int) -> PreparedSection {
        if parsedSongID != song.id {
            parsedSections.removeAll()
            parsedSongID = song.id
        }
        let text = song.sections[safe: index]?.text ?? ""
        if let parsed = parsedSections[index], parsed.text == text, parsed.tuning == song.tuning,
           parsed.capo == song.capo, parsed.kind == song.kind { return parsed }
        let score = TabReader.score(text)
        let prepared = PreparedSection(text: text, tuning: song.tuning, capo: song.capo, kind: song.kind,
                                       score: score, audio: Self.playable(song: song, score: score, performanceNotes: text))
        parsedSections[index] = prepared
        return prepared
    }

    /// Loads the section on the stand (stopping playback when it changed) and follows the live tempo.
    func configure(song: Song?, tempo: Int) {
        guard let song else {
            unload()
            return
        }
        if !passage.isEmpty && song.sections != sourceSong?.sections { stop() }
        sourceSong = song
        let index = isPlaying && loaded?.songID == song.id ? (loaded?.section ?? song.currentSectionIndex) : song.currentSectionIndex
        let signature = Signature(song: song, index: index)
        if signature != loaded {
            halt()
            throughNotice = nil
            if signature.songID != loaded?.songID {
                if !music.canPlay(song) { usesSpotify = false }
                tone = GuitarTone.preferred(for: signature.songID)
                player.setTone(tone)
            }
            loaded = signature
            endFollowing()
            let section = preparedSection(for: song, index: index)
            meter = song.meterParts
            recordingCue = nil
            switch section.audio {
            case .success(let playable):
                recordingCue = verifiedCue(song: song, index: index, audio: playable)
                unavailable = nil
                mapNotes(section.score, playable)
                player.load(playable, beats: meter.beats, unit: meter.unit)
            case .failure(let reason):
                unavailable = reason.rawValue
                onsets = []
                chordMarks = []
                player.load(nil, beats: meter.beats, unit: meter.unit)
            }
        }
        baseBPM = tempo
        player.tempo = Double(tempo)
    }

    private func verifiedCue(song: Song, index: Int, audio: PlaybackScore) -> SectionRecordingCue? {
        guard let track = MusicPlayer.trackID(for: song), let section = song.sections[safe: index] else { return nil }
        let digest = SectionRecordingCue.digest(section)
        let candidates = [section.recordingCue].compactMap { $0 } + SectionRecordingCue.bundled
        return candidates.first { $0.matches(track: track, section: index, digest: digest, bars: audio.bars.count) }
    }

    private func unload() {
        guard loaded != nil else { return }
        halt()
        recordingCue = nil
        sourceSong = nil
        loaded = nil
        throughNotice = nil
        endFollowing()
        unavailable = PlaybackScore.Unavailable.empty.rawValue
        onsets = []
        chordMarks = []
        player.load(nil, beats: 4, unit: 4)
    }

    /// Mirrors `readScore` in playback.js, checks in the same order.
    private static func playable(song: Song, score: TabScore, performanceNotes: String) -> Result<PlaybackScore, PlaybackScore.Unavailable> {
        guard song.kind == .text else { return .failure(.notText) }
        if case .failure(let reason) = PlaybackScore.read(systems: [], tuning: song.tuning, capo: song.capo),
           reason != .alignment { return .failure(reason) }
        if score.hasUnalignedTab { return .failure(.alignment) }
        return PlaybackScore.read(systems: score.playbackSystems, tuning: song.tuning, capo: song.capo, includeRests: true, performanceNotes: performanceNotes)
    }

    /// Works out when each drawn note sounds (in bars) and where each chord label sits.
    private func mapNotes(_ score: TabScore, _ playable: PlaybackScore) {
        let systems = score.systems
        onsets = systems.enumerated().map { systemIndex, system in
            let bars = playable.bars.enumerated().filter { $0.element.system == systemIndex }
            return system.strings.map { string in
                string.notes.map { note in
                    let x = system.fraction(ofColumn: Double(note.column) + 0.5)
                    guard let bar = bars.last(where: { $0.element.from <= x + 1e-6 }) ?? bars.first,
                          bar.element.length > 0 else { return -1 }
                    return Double(bar.offset) + (x - bar.element.from) / bar.element.length
                }
            }
        }
        chordMarks = systems.map { system in
            system.chords.map { (system.fraction(ofColumn: Double($0.column) + 0.5), Fingerings.normalizedName($0.name)) }
        }
    }

    // MARK: Transport

    func toggle() {
        isPlaying ? stop() : play()
    }

    func play(through: Bool = false) {
        guard canPlay, !isPlaying, let song = sourceSong else { return }
        restoreSection()
        throughNotice = nil
        if through {
            var events: [PlaybackScore.Event] = [], bars: [PlaybackScore.Bar] = []
            for index in song.currentSectionIndex..<song.sections.count {
                let section = preparedSection(for: song, index: index)
                guard case .success(let audio) = section.audio else {
                    throughNotice = "Playback ends before “" + song.sections[index].name + "”. Its tab has no supported timing."
                    break
                }
                let offset = bars.count
                passage.append(Passage(index: index, firstBar: offset, notation: section.score, audio: audio))
                events += audio.events.map { .init(at: $0.at + Double(offset), notes: $0.notes) }
                bars += audio.bars
            }
            guard let first = passage.first else { return }
            playingSection = first.index
            player.load(PlaybackScore(events: events, bars: bars), beats: meter.beats, unit: meter.unit)
        }
        stoppedByUser = false
        downbeats = 0
        player.play(repeatRange: through ? false : nil)
        guard player.isPlaying else { restoreSection(); return }
        updateIdleTimer()
        follow()
    }

    func playRecording(through: Bool = false) {
        guard !isPlaying, let song = sourceSong, let cue = recordingCue,
              let start = cue.marks.first, let end = cue.marks.last else { return }
        recordingThrough = through
        let run = UUID()
        throughNotice = nil
        player.prepareGuide(cue, capoOffset: (cue.capo ?? song.capo) - song.capo)
        if playsRecordingGuide {
            do { try player.primeGuide() }
            catch {
                playsRecordingGuide = false
                throughNotice = "The guitar guide couldn’t start. You can still follow the recording."
            }
        }
        recordingRun = run
        // Give the remote time to report the seek before the section's first attack.
        music.startPlayAlong(run, song: song, at: max(0, start.seconds - 0.25), until: end.seconds) { [weak self] success in
            guard let self, recordingRun == run else { return }
            guard success else {
                stop()
                throughNotice = "Spotify couldn’t start at the section cue. Open Spotify and try again."
                return
            }
            recordingReady = true
            updateIdleTimer()
            follow()
        }
    }

    func stop() {
        halt()
        if let song = sourceSong { configure(song: song, tempo: baseBPM) }
    }

    private func halt() {
        recordingThrough = false
        if let run = recordingRun, let cue = recordingCue {
            music.endPlayAlong(run, trackID: cue.trackID)
        }
        player.silenceGuide()
        recordingRun = nil
        recordingReady = false
        stoppedByUser = true
        player.stop()
        restoreSection()
        endFollowing()
    }

    private func restoreSection() {
        guard let first = passage.first else { return }
        passage.removeAll()
        playingSection = nil
        mapNotes(first.notation, first.audio)
        player.load(first.audio, beats: meter.beats, unit: meter.unit)
    }

    func setLooping(_ value: Bool) { player.setLooping(value) }
    var tabBPM: Int { Int((Double(baseBPM) * player.speed).rounded()) }

    func setTabBPM(_ bpm: Int) {
        setSpeed(Double(min(350, max(20, bpm))) / Double(max(1, baseBPM)))
    }

    func setSpeed(_ value: Double) { player.setSpeed(value) }

    func setTone(_ value: GuitarTone) {
        guard let songID = loaded?.songID else { return }
        tone = value
        player.setTone(value)
        value.save(for: songID)
    }

    // MARK: Frame-rate reads

    struct Cursor {
        /// Position in bars from the start of the section.
        var progress: Double
        var system: Int
        /// Horizontal position within that system's tab body, 0...1.
        var x: Double
        /// Seconds since playback started.
        var elapsed: Double
        var barSeconds: Double
        var barCount: Int

        /// Seconds since a note at `onset` bars last sounded, wrapping around a loop; nil if it has not yet.
        func age(ofOnset onset: Double) -> Double? {
            guard onset >= 0 else { return nil }
            let total = Double(barCount)
            let bars = (progress - onset).truncatingRemainder(dividingBy: total)
            let age = (bars < 0 ? bars + total : bars) * barSeconds
            return age <= elapsed + 0.06 ? age : nil
        }
    }

    /// Where the playhead is right now, nil when stopped.
    func cursor() -> Cursor? {
        guard let bars = player.score?.bars, !bars.isEmpty else { return nil }
        if recordingRun != nil {
            guard recordingReady, music.connection == .connected, music.hasPlaybackSnapshot,
                  let cue = recordingCue, music.track?.id == cue.trackID,
                  let point = cue.position(at: music.currentPosition), Int(point.bar) < bars.count else { return nil }
            let bar = bars[Int(point.bar)]
            return Cursor(progress: point.bar, system: bar.system,
                          x: min(1, bar.from + point.bar.truncatingRemainder(dividingBy: 1) * bar.length),
                          elapsed: music.currentPosition - (cue.marks.first?.seconds ?? 0),
                          barSeconds: point.barSeconds, barCount: bars.count)
        }
        guard let progress = player.position else { return nil }
        let bar = bars[min(bars.count - 1, Int(progress))]
        let within = progress - progress.rounded(.down)
        let part = passage.last { Double($0.firstBar) <= progress }
        let local = progress - Double(part?.firstBar ?? 0)
        return Cursor(progress: local, system: bar.system, x: min(1, bar.from + within * bar.length),
                      elapsed: part == nil ? player.elapsed : local * barSeconds, barSeconds: barSeconds, barCount: part?.audio.bars.count ?? bars.count)
    }

    var patternActive: Bool { player.isPlaying || (recordingReady && music.isPlaying && playsRecordingGuide) }
    var patternElapsed: Double { recordingReady ? music.currentPosition : player.elapsed }

    /// The sampler's 24 spectrum bands, read at most once per pattern frame so several views
    /// can listen without speeding up the analyser's smoothing.
    func levels() -> [Float] {
        guard patternActive else { return [] }
        let now = ProcessInfo.processInfo.systemUptime
        if now - spectrum.at >= Theme.Motion.patternFrame * 0.9 || spectrum.bands.isEmpty {
            spectrum = (now, player.levels())
        }
        return spectrum.bands
    }

    /// When each note of a system sounds, per string, in bars from the section start.
    func onsets(inSystem index: Int) -> [[Double]] {
        onsets[safe: index] ?? []
    }

    private var barSeconds: Double {
        let compound = meter.unit == 8 && meter.beats >= 6 && meter.beats % 3 == 0
        return 60 / min(350, max(20, player.tempo)) * Double(meter.beats) / (compound ? 3 : 1) / player.speed
    }

    // MARK: Following

    private func makePlayer() -> TabPlayer {
        let player = TabPlayer()
        player.onStrum = { [weak self] _, downbeat in
            MainActor.assumeIsolated { self?.strummed(downbeat: downbeat) }
        }
        player.onFailure = {
            MainActor.assumeIsolated { Haptics.shared.error() }
        }
        return player
    }

    private func strummed(downbeat: Bool) {
        guard downbeat else { return }
        downbeats += 1
        let firstBar = player.position.map { Int($0 + 0.25) % max(1, player.score?.bars.count ?? 1) == 0 } ?? false
        Haptics.shared.stepTick(intensity: firstBar ? 0.62 : 0.18)
    }

    private func follow() {
        follower?.cancel()
        follower = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.track() else { return }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Publishes the active system and chord when they change; false once playback has ended.
    private func track() -> Bool {
        if recordingRun != nil, music.connection != .connected || !music.hasPlaybackSnapshot {
            player.silenceGuide()
            activeSystem = nil
            soundingChord = nil
            return true
        }
        if let cue = recordingCue, recordingRun != nil {
            if music.track?.id != cue.trackID {
                stop()
                return false
            }
            if music.currentPosition >= (cue.marks.last?.seconds ?? 0) {
                return finishRecordingSection()
            }
        }
        if recordingRun != nil {
            followRecordingAudio()
        }
        if recordingRun != nil, cursor() == nil {
            activeSystem = nil
            soundingChord = nil
            return true
        }
        guard isPlaying, let cursor = cursor() else {
            let finished = !stoppedByUser
            restoreSection()
            endFollowing()
            if let song = sourceSong { configure(song: song, tempo: baseBPM) }
            if finished { Haptics.shared.stepTick(intensity: 0.3) }
            return false
        }
        if let position = player.position, let part = passage.last(where: { Double($0.firstBar) <= position }), part.index != playingSection {
            mapNotes(part.notation, part.audio)
            playingSection = part.index
            soundingChord = nil
        }
        if activeSystem != cursor.system { activeSystem = cursor.system }
        if let mark = chordMarks[safe: cursor.system]?.last(where: { $0.at <= cursor.x + 0.001 }), mark.name != soundingChord {
            soundingChord = mark.name
        }
        return true
    }

    private func followRecordingAudio() {
        if music.isPlaying && playsRecordingGuide {
            do { try player.soundGuide(at: music.currentPosition) }
            catch {
                playsRecordingGuide = false
                throughNotice = "The guitar guide couldn’t start. The tab is following Spotify."
            }
        } else { player.silenceGuide() }
    }

    /// Each excerpt can have its own verified cue, even when the chart skips bars of the recording.
    private func finishRecordingSection() -> Bool {
        guard recordingThrough, let song = sourceSong, let index = loaded?.section,
              song.sections.indices.contains(index + 1) else { stop(); return false }
        let nextIndex = index + 1
        let next = preparedSection(for: song, index: nextIndex)
        guard case .success(let audio) = next.audio, let cue = verifiedCue(song: song, index: nextIndex, audio: audio),
              let start = cue.marks.first?.seconds, let end = recordingCue?.marks.last?.seconds else {
            stop()
            throughNotice = "Spotify timing is unavailable for “" + song.sections[nextIndex].name + "”."
            return false
        }
        // Adjacent measures can share the running recording. Excerpts with a gap or a repeat
        // go through the normal confirmed-seek path so their first note stays aligned.
        let continuous = abs(start - end) < 0.1
        if !continuous { halt() }
        loaded = Signature(song: song, index: nextIndex)
        recordingCue = cue
        activeSystem = nil
        soundingChord = nil
        mapNotes(next.score, audio)
        player.load(audio, beats: meter.beats, unit: meter.unit)
        if continuous {
            player.prepareGuide(cue, capoOffset: (cue.capo ?? song.capo) - song.capo)
            followRecordingAudio()
            return true
        }
        playRecording(through: true)
        return false
    }

    private func endFollowing() {
        follower?.cancel()
        follower = nil
        if soundingChord != nil { soundingChord = nil }
        if activeSystem != nil { activeSystem = nil }
        updateIdleTimer()
    }

    /// Keeps the screen awake while playing or reading in focus mode.
    private func updateIdleTimer() {
        let wanted = isFocused || (loaded != nil && isPlaying)
        guard wanted != heldIdleTimer else { return }
        heldIdleTimer = wanted
        KeepAwake.set(wanted, for: ObjectIdentifier(self))
    }
}
