import Foundation

/// A recording as the music service describes it.
struct MusicTrack: Equatable, Sendable {
    /// The service's track id, e.g. the last path component of an open.spotify.com/track link.
    let id: String
    var title: String
    var artist: String
    /// Seconds; zero until the service has reported it.
    var duration: TimeInterval

    var uri: String { "spotify:track:" + id }
}

/// What is playing, as of `timestamp`.
struct MusicPlaybackState: Equatable, Sendable {
    var track: MusicTrack?
    var isPlaying: Bool
    /// Seconds into the track at `timestamp`.
    var position: TimeInterval
    var timestamp: Date
}

enum MusicBackendEvent: Sendable {
    /// The link to the service came up or dropped.
    case connection(Bool)
    case playback(MusicPlaybackState)
}

/// The music service behind `MusicPlayer`: commands may throw, and every change, asked for or not, comes back through `onEvent`.
@MainActor
protocol MusicBackend: AnyObject {
    /// Set once by the player. Call it on the main actor.
    var onEvent: ((MusicBackendEvent) -> Void)? { get set }
    /// Links to the service. A service that must start something as it links starts `trackURI`.
    func connect(playing trackURI: String?) async throws
    /// Starts a track from the beginning, e.g. `spotify:track:<id>`.
    func play(trackURI: String) async throws
    func playbackState() async throws -> MusicPlaybackState
    func resume() async throws
    func pause() async throws
    func seek(to seconds: TimeInterval) async throws
}
