import Foundation
import Observation

/// The app's one music player; without a backend it is `.unavailable` and every intent is a no-op.
@MainActor
@Observable
final class MusicPlayer {
    enum Connection: Equatable, Sendable {
        /// No backend in this build.
        case unavailable
        case disconnected
        case connecting
        case connected
    }

    /// Shortest loop a pair of endpoints may make, and how far before the track's end a loop wraps.
    static let minLoopSeconds: TimeInterval = 1
    static let endGuardSeconds: TimeInterval = 0.25

    private(set) var connection: Connection
    private(set) var track: MusicTrack?
    private(set) var isPlaying = false
    /// The last connect or playback command failed; cleared by the next one that works.
    private(set) var failed = false
    private(set) var loopStart: TimeInterval?
    private(set) var loopEnd: TimeInterval?

    private var anchorPosition: TimeInterval = 0
    private var anchorDate = Date.distantPast
    /// The Reps song the app last started, and the track that stands for it.
    private var owner: (songID: String, trackID: String)?

    @ObservationIgnored private let backend: MusicBackend?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var holders = Set<String>()
    @ObservationIgnored private var resumesAfterHold = false
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private var loopTask: Task<Void, Never>?

    init(backend: MusicBackend?, now: @escaping () -> Date = Date.init) {
        self.backend = backend
        self.now = now
        connection = backend == nil ? .unavailable : .disconnected
        backend?.onEvent = { [weak self] event in self?.receive(event) }
    }

    // MARK: Reading

    var isAvailable: Bool { connection != .unavailable }
    var hasTrack: Bool { track != nil }
    var duration: TimeInterval { track?.duration ?? 0 }

    /// The Reps song the current track belongs to; nil when the service plays something else.
    var songID: String? {
        guard let owner, owner.trackID == track?.id else { return nil }
        return owner.songID
    }

    /// The looped stretch: an unset start is the top of the track, an unset end its last second.
    var loop: ClosedRange<TimeInterval>? {
        guard loopStart != nil || loopEnd != nil else { return nil }
        let start = loopStart ?? 0
        return start...max(start, loopEnd ?? duration)
    }

    /// Seconds into the track at `date`, extrapolated from the last known position.
    func position(at date: Date) -> TimeInterval {
        var value = rawPosition(at: date)
        if isPlaying, let wrap = wrapPoint { value = min(value, wrap) }
        return value
    }

    /// 0...1 through the track at `date`.
    func progress(at date: Date) -> Double {
        duration > 0 ? position(at: date) / duration : 0
    }

    /// Whether the song can play here: a backend exists and the song has an exact track link.
    func canPlay(_ song: Song) -> Bool {
        isAvailable && Self.trackID(for: song) != nil
    }

    /// Whether the loaded track is this song's recording.
    func isCurrent(_ song: Song) -> Bool {
        guard let track else { return false }
        return track.id == Self.trackID(for: song)
    }

    // MARK: Intents

    /// Links to the music service; given a song, starts it once linked, so one tap connects and plays.
    func connect(for song: Song? = nil) {
        guard connection == .disconnected else { return }
        connection = .connecting
        failed = false
        let uri = song.flatMap(Self.trackID(for:)).map { "spotify:track:" + $0 }
        send(onFailure: { $0.connection = .disconnected }) { backend in
            try await backend.connect(playing: uri)
        } onSuccess: { player in
            if player.connection == .connecting { player.connection = .connected }
            if let song, !(player.isCurrent(song) && player.isPlaying) { player.toggle(for: song) }
        }
    }

    /// Plays the song, or pauses it if it is the one playing. False when the song cannot play here.
    @discardableResult
    func toggle(for song: Song) -> Bool {
        guard connection == .connected, let id = Self.trackID(for: song) else { return false }
        if track?.id == id {
            owner = (song.id, id)
            if isPlaying { pause() } else { play() }
            return true
        }
        let started = MusicTrack(id: id, title: song.title, artist: song.artistLine, duration: 0)
        owner = (song.id, id)
        loopStart = nil
        loopEnd = nil
        track = started
        isPlaying = true
        setAnchor(0)
        resumesAfterHold = false
        send(onFailure: { if $0.track == started { $0.track = nil } }) { try await $0.play(trackURI: started.uri) }
        return true
    }

    /// Resumes the loaded track.
    func play() {
        guard connection == .connected, track != nil, !isPlaying else { return }
        setAnchor(position(at: now()))
        isPlaying = true
        scheduleLoop()
        send { try await $0.resume() }
    }

    func pause() {
        resumesAfterHold = false
        halt()
    }

    func togglePlayback() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to seconds: TimeInterval) {
        guard track != nil else { return }
        let target = clamped(seconds)
        setAnchor(target)
        scheduleLoop()
        send { try await $0.seek(to: target) }
    }

    func skip(by seconds: TimeInterval) {
        seek(to: position(at: now()) + seconds)
    }

    /// Starts the loop at `seconds` (default: here). A start at or past the end drops the end.
    func setLoopStart(at seconds: TimeInterval? = nil) {
        guard track != nil else { return }
        let start = clamped(seconds ?? position(at: now()))
        if let end = loopEnd, start > end - Self.minLoopSeconds { loopEnd = nil }
        loopStart = start
        scheduleLoop()
    }

    /// Ends the loop at `seconds` (default: here). An end at or before the start drops the start.
    func setLoopEnd(at seconds: TimeInterval? = nil) {
        guard track != nil else { return }
        let end = max(Self.minLoopSeconds, clamped(seconds ?? position(at: now())))
        if let start = loopStart, end < start + Self.minLoopSeconds { loopStart = nil }
        loopEnd = end
        scheduleLoop()
    }

    func clearLoop() {
        loopStart = nil
        loopEnd = nil
        scheduleLoop()
    }

    /// Pauses music while `holder` needs quiet (the tuner's microphone).
    func suspend(for holder: String) {
        let first = holders.isEmpty
        holders.insert(holder)
        guard first, isPlaying else { return }
        halt()
        resumesAfterHold = true
    }

    /// Releases `holder`; music resumes once nobody holds, if a hold was what paused it.
    func resume(for holder: String) {
        guard holders.remove(holder) != nil, holders.isEmpty, resumesAfterHold else { return }
        resumesAfterHold = false
        play()
    }

    /// Sends the position back to the loop's start once it has passed the end.
    func tick() {
        guard isPlaying, let loop, let wrap = wrapPoint, rawPosition(at: now()) >= wrap else { return }
        seek(to: loop.lowerBound)
    }

    /// Waits for every backend command sent so far.
    func settle() async {
        await inFlight?.value
    }

    /// Seek only after the exact recording is loaded. The cursor starts from a fresh service reading.
    private var playAlongID: UUID?
    private enum CueError: Error { case playbackNotConfirmed }

    func startPlayAlong(_ id: UUID, song: Song, at seconds: Double, until end: Double,
                        completion: @escaping (Bool) -> Void) {
        guard let trackID = Self.trackID(for: song), isAvailable, connection != .connecting else {
            completion(false)
            return
        }
        playAlongID = id
        clearLoop()
        let needsLink = connection == .disconnected
        if needsLink { connection = .connecting }
        let uri = "spotify:track:" + trackID
        send(onFailure: { player in
            if player.connection == .connecting { player.connection = .disconnected }
            if player.playAlongID == id { completion(false) }
        }) { [self] backend in
            if needsLink {
                try await backend.connect(playing: uri)
                connection = .connected
            }
            guard playAlongID == id else { return }
            let loaded = try await backend.playbackState()
            guard playAlongID == id else { return }
            if loaded.track?.id != trackID { try await backend.play(trackURI: uri) }
            // App Remote may acknowledge play before the new track is current.
            var seekDate = now()
            for attempt in 0..<12 {
                guard playAlongID == id else { return }
                let state = try await backend.playbackState()
                if state.track?.id == trackID, let track = state.track, track.duration >= end {
                    guard playAlongID == id else { return }
                    seekDate = now()
                    try await backend.seek(to: seconds)
                    guard playAlongID == id else { return }
                    if !state.isPlaying { try await backend.resume() }
                    break
                }
                if attempt == 11 { throw CueError.playbackNotConfirmed }
                try await Task.sleep(for: .milliseconds(100))
            }
            for _ in 0..<12 {
                guard playAlongID == id else { return }
                let state = try await backend.playbackState()
                guard playAlongID == id else { return }
                let expected = seconds + now().timeIntervalSince(seekDate)
                if state.track?.id == trackID, state.isPlaying, state.position >= seconds - 0.035,
                   state.position <= expected + 0.15 {
                    owner = (song.id, trackID)
                    receive(.playback(state))
                    return
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw CueError.playbackNotConfirmed
        } onSuccess: { player in
            if player.playAlongID == id { completion(true) }
        }
    }

    func endPlayAlong(_ id: UUID, trackID: String) {
        guard playAlongID == id else { return }
        playAlongID = nil
        send { backend in
            let state = try await backend.playbackState()
            if state.track?.id == trackID, state.isPlaying { try await backend.pause() }
        }
    }

    var currentPosition: TimeInterval { position(at: now()) }

    // MARK: Track ids

    /// The track id in an exact `open.spotify.com/track/<id>` link or a `spotify:track:<id>` URI.
    nonisolated static func trackID(from url: URL?) -> String? {
        guard let url else { return nil }
        let id: Substring?
        if url.scheme == "spotify" {
            let parts = url.absoluteString.split(separator: ":")
            id = parts.count == 3 && parts[1] == "track" ? parts[2] : nil
        } else if url.host() == "open.spotify.com" {
            let parts = url.path().split(separator: "/")
            id = parts.count >= 2 && parts[parts.count - 2] == "track" ? parts.last : nil
        } else {
            id = nil
        }
        guard let id, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return String(id)
    }

    /// Songs with only a search link have no track and stay open-in-Spotify.
    nonisolated static func trackID(for song: Song) -> String? {
        trackID(from: song.spotifyURL)
    }

    // MARK: Internals

    private func rawPosition(at date: Date) -> TimeInterval {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(anchorDate)) : 0
        return clamped(anchorPosition + elapsed)
    }

    /// Where a loop turns back: its end, kept clear of the track's own end. Nil for a stretch too short to loop.
    private var wrapPoint: TimeInterval? {
        guard let loop else { return nil }
        let wrap = duration > 0 ? min(loop.upperBound, duration - Self.endGuardSeconds) : loop.upperBound
        return wrap > loop.lowerBound + Self.endGuardSeconds ? wrap : nil
    }

    private func clamped(_ seconds: TimeInterval) -> TimeInterval {
        let floor = max(0, seconds)
        return duration > 0 ? min(duration, floor) : floor
    }

    private func setAnchor(_ position: TimeInterval) {
        anchorPosition = position
        anchorDate = now()
    }

    private func halt() {
        guard isPlaying else { return }
        setAnchor(position(at: now()))
        isPlaying = false
        scheduleLoop()
        send { try await $0.pause() }
    }

    private func receive(_ event: MusicBackendEvent) {
        switch event {
        case .connection(let up):
            connection = up ? .connected : .disconnected
            if up {
                failed = false
            } else {
                isPlaying = false
                scheduleLoop()
            }
        case .playback(let state):
            if state.track?.id != track?.id {
                loopStart = nil
                loopEnd = nil
            }
            track = state.track
            isPlaying = state.isPlaying
            anchorPosition = state.position
            anchorDate = state.timestamp
            scheduleLoop()
            // Playback that starts during a hold waits for the release.
            if isPlaying, !holders.isEmpty {
                halt()
                resumesAfterHold = true
            }
        }
    }

    /// Queues a backend command behind the ones already sent, so they arrive in order.
    private func send(onFailure: @escaping (MusicPlayer) -> Void = { _ in },
                      _ command: @escaping (MusicBackend) async throws -> Void,
                      onSuccess: @escaping (MusicPlayer) -> Void = { _ in }) {
        guard let backend else { return }
        let previous = inFlight
        inFlight = Task { [weak self] in
            await previous?.value
            do {
                try await command(backend)
                guard let self else { return }
                self.failed = false
                onSuccess(self)
            } catch {
                guard let self else { return }
                self.failed = true
                if self.isPlaying {
                    self.setAnchor(self.position(at: self.now()))
                    self.isPlaying = false
                    self.scheduleLoop()
                }
                onFailure(self)
            }
        }
    }

    private func scheduleLoop() {
        loopTask?.cancel()
        loopTask = nil
        guard isPlaying, let wrap = wrapPoint else { return }
        let wait = wrap - rawPosition(at: now())
        loopTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }
}
