#if DEBUG
import Foundation

/// A pretend music service on a clock: `-RepsMusicDemo YES` starts connected, `disconnected` waits for a connect, `failing` refuses one.
@MainActor
final class DemoMusicBackend: MusicBackend {
    enum Mode: String {
        case connected, disconnected, failing
    }

    struct Refused: Error {}

    /// Track id → (title, artist, seconds) for the starter songs' recordings.
    static let tracks: [String: (title: String, artist: String, duration: TimeInterval)] = [
        "6tHVEMyRfxGgQuXRzl2yOF": ("I’ve Seen It", "Olivia Dean", 172),
        "0aVd7QiY8BstysHb62c5Fi": ("seasons", "wave to earth", 256),
        "1fDFHXcykq4iw8Gg7s5hG9": ("About You", "The 1975", 326),
        "1170VohRSx6GwE6QDCHPPH": ("Kilby Girl", "The Backseat Lovers", 282),
        "0aym2LBJBk9DAYuHHutrIl": ("Hey Jude", "The Beatles", 425),
        "2aoo2jlRnM3A0NyLQqMN2f": ("All Along the Watchtower", "The Jimi Hendrix Experience", 241),
        "7IQGIwHP35AZUfqP8zZf0N": ("Ode to Joy", "Igor Levit", 204),
        "2cbuL8X3QSPUvyG8zaSgRm": ("Greensleeves", "Julian Bream", 158),
    ]
    static let unknownDuration: TimeInterval = 180
    static let connectDelay: Duration = .milliseconds(900)

    var onEvent: ((MusicBackendEvent) -> Void)? {
        didSet { if mode == .connected { onEvent?(.connection(true)) } }
    }

    private let mode: Mode
    private var state = MusicPlaybackState(track: nil, isPlaying: false, position: 0, timestamp: .distantPast)
    private var endTask: Task<Void, Never>?

    init(mode: Mode) {
        self.mode = mode
    }

    /// The backend the launch arguments ask for, if any.
    static func fromLaunchArguments() -> DemoMusicBackend? {
        guard let value = UserDefaults.standard.string(forKey: "RepsMusicDemo")?.lowercased(),
              !["no", "0", "false", "off"].contains(value) else { return nil }
        return DemoMusicBackend(mode: Mode(rawValue: value) ?? .connected)
    }

    func connect(playing trackURI: String?) async throws {
        try? await Task.sleep(for: Self.connectDelay)
        if mode == .failing { throw Refused() }
        onEvent?(.connection(true))
    }

    func play(trackURI: String) async throws {
        let id = String(trackURI.split(separator: ":").last ?? "")
        let known = Self.tracks[id]
        state.track = MusicTrack(id: id, title: known?.title ?? "Unknown track", artist: known?.artist ?? "",
                                 duration: known?.duration ?? Self.unknownDuration)
        move(to: 0, playing: true)
    }

    func playbackState() async throws -> MusicPlaybackState { state }

    func resume() async throws {
        guard state.track != nil else { return }
        move(to: position, playing: true)
    }

    func pause() async throws {
        move(to: position, playing: false)
    }

    func seek(to seconds: TimeInterval) async throws {
        move(to: min(max(0, seconds), state.track?.duration ?? 0), playing: state.isPlaying)
    }

    private var position: TimeInterval {
        state.position + (state.isPlaying ? Date().timeIntervalSince(state.timestamp) : 0)
    }

    private func move(to position: TimeInterval, playing: Bool) {
        state.position = position
        state.isPlaying = playing
        state.timestamp = Date()
        onEvent?(.playback(state))
        endTask?.cancel()
        guard playing, let duration = state.track?.duration else { return }
        endTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, duration - position)))
            guard !Task.isCancelled else { return }
            self?.move(to: 0, playing: false)
        }
    }
}
#endif
