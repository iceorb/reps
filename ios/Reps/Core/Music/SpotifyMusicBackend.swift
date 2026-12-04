import SpotifyiOS
import UIKit

/// Controls the Spotify app on this device through Spotify's App Remote: Spotify plays the
/// audio in the background, Reps sends commands and hears every change back.
@MainActor
final class SpotifyMusicBackend: NSObject, MusicBackend {
    enum Failure: Error {
        case notConnected
        /// The person did not come back from Spotify, or Spotify refused.
        case notAuthorized
        case timedOut
    }

    /// Reps' app id in Spotify's developer dashboard; it is public, not a secret.
    private static let clientID = "57bf38e9dcf74510ab8e638d32d7ad76"
    private static let redirectURL = URL(string: "reps://spotify-callback")!
    private static let authorizeTimeout: Duration = .seconds(90)
    private static let linkTimeout: Duration = .seconds(8)

    /// The backend in use, for handing it the redirect link.
    private(set) static weak var current: SpotifyMusicBackend?

    var onEvent: ((MusicBackendEvent) -> Void)?

    private let remote: SPTAppRemote
    private var waiter: CheckedContinuation<Void, Error>?
    private var deadline: Task<Void, Never>?
    /// Set once a link has worked, so coming back to the app restores it without asking.
    private var relinks = false
    private var observers: [NSObjectProtocol] = []

    /// Nil when the Spotify app is not installed, which leaves music out of the app.
    static func makeIfInstalled() -> SpotifyMusicBackend? {
        guard let probe = URL(string: "spotify:"), UIApplication.shared.canOpenURL(probe) else { return nil }
        let backend = SpotifyMusicBackend()
        current = backend
        return backend
    }

    /// Takes the link Spotify sends the person back with; false when the link is not Spotify's.
    @discardableResult
    static func handle(_ url: URL) -> Bool {
        guard url.scheme == redirectURL.scheme, url.host == redirectURL.host, let backend = current else { return false }
        backend.receive(url)
        return true
    }

    private override init() {
        remote = SPTAppRemote(configuration: SPTConfiguration(clientID: Self.clientID, redirectURL: Self.redirectURL), logLevel: .none)
        super.init()
        remote.delegate = self
        let center = NotificationCenter.default
        // Spotify asks apps to drop the link in the background; the music itself keeps playing.
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remote.disconnect() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.relinks, self.waiter == nil, !self.remote.isConnected else { return }
                self.remote.connect()
            }
        })
    }

    // MARK: MusicBackend

    func connect(playing trackURI: String?) async throws {
        if remote.isConnected { return }
        if remote.connectionParameters.accessToken != nil {
            // A link made earlier this run: Spotify may still be awake to take it without leaving Reps.
            do {
                try await wait(for: Self.linkTimeout) { self.remote.connect() }
                return
            } catch {}
        }
        try await wait(for: Self.authorizeTimeout) {
            self.remote.authorizeAndPlayURI(trackURI ?? "") { opened in
                guard !opened else { return }
                Task { @MainActor in self.finish(.failure(Failure.notAuthorized)) }
            }
        }
    }

    func play(trackURI: String) async throws {
        try await command { $0.play(trackURI, callback: $1) }
    }

    func playbackState() async throws -> MusicPlaybackState {
        guard let api = remote.playerAPI, remote.isConnected else { throw Failure.notConnected }
        return try await withCheckedThrowingContinuation { continuation in
            api.getPlayerState { result, error in
                if let state = result as? SPTAppRemotePlayerState {
                    continuation.resume(returning: Self.playback(state))
                } else { continuation.resume(throwing: error ?? Failure.notConnected) }
            }
        }
    }

    func resume() async throws {
        try await command { $0.resume($1) }
    }

    func pause() async throws {
        try await command { $0.pause($1) }
    }

    func seek(to seconds: TimeInterval) async throws {
        try await command { $0.seek(toPosition: Int((seconds * 1000).rounded()), callback: $1) }
    }

    // MARK: Linking

    private func receive(_ url: URL) {
        let parameters = remote.authorizationParameters(from: url)
        if let token = parameters?[SPTAppRemoteAccessTokenKey] {
            remote.connectionParameters.accessToken = token
            remote.connect()
        } else {
            finish(.failure(Failure.notAuthorized))
        }
    }

    /// Starts a link attempt and returns when the delegate reports how it went, or the time runs out.
    private func wait(for limit: Duration, start: () -> Void) async throws {
        finish(.failure(Failure.timedOut))
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            waiter = continuation
            deadline = Task { [weak self] in
                try? await Task.sleep(for: limit)
                guard !Task.isCancelled else { return }
                self?.finish(.failure(Failure.timedOut))
            }
            start()
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        deadline?.cancel()
        deadline = nil
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(with: result)
    }

    private func command(_ send: (SPTAppRemotePlayerAPI, @escaping SPTAppRemoteCallback) -> Void) async throws {
        guard remote.isConnected, let player = remote.playerAPI else { throw Failure.notConnected }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            send(player) { _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }

    fileprivate func linked() {
        relinks = true
        remote.playerAPI?.delegate = self
        remote.playerAPI?.subscribe { [weak self] result, _ in
            guard let state = (result as? SPTAppRemotePlayerState).map(Self.playback) else { return }
            Task { @MainActor in self?.onEvent?(.playback(state)) }
        }
        onEvent?(.connection(true))
        finish(.success(()))
    }

    fileprivate func unlinked(failedAttempt: Bool) {
        onEvent?(.connection(false))
        if failedAttempt { finish(.failure(Failure.notConnected)) }
    }

    nonisolated fileprivate static func playback(_ state: SPTAppRemotePlayerState) -> MusicPlaybackState {
        let track = state.track
        let id = track.uri.split(separator: ":").last.map(String.init) ?? track.uri
        return MusicPlaybackState(
            track: MusicTrack(id: id, title: track.name, artist: track.artist.name, duration: Double(track.duration) / 1000),
            isPlaying: !state.isPaused, position: Double(state.playbackPosition) / 1000, timestamp: Date())
    }
}

extension SpotifyMusicBackend: SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    nonisolated func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        Task { @MainActor in self.linked() }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        Task { @MainActor in self.unlinked(failedAttempt: true) }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        Task { @MainActor in self.unlinked(failedAttempt: false) }
    }

    nonisolated func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let state = Self.playback(playerState)
        Task { @MainActor in self.onEvent?(.playback(state)) }
    }
}
