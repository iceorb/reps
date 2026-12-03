import Foundation

extension MusicPlayer {
    /// The app's player. Views read it directly, as they do the metronome.
    static let shared = MusicPlayer(backend: appBackend())

    /// The one place the app chooses its music backend; nil leaves music out of the app.
    private static func appBackend() -> MusicBackend? {
        #if DEBUG
        if let demo = DemoMusicBackend.fromLaunchArguments() { return demo }
        #endif
        return SpotifyMusicBackend.makeIfInstalled()
    }
}
