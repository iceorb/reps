#if DEBUG
import SwiftUI

/// Screenshot arguments: `-RepsMusicDemo playing|paused` `-RepsMusicSong <id>` `-RepsMusicAt <s>` `-RepsMusicLoop <start>-[<end>]` `-RepsMusicScrub <s>` `-RepsMusicSheet YES`.
enum MusicDebug {
    private static var defaults: UserDefaults { .standard }
    private static var didRun = false

    static var heldScrub: TimeInterval? {
        defaults.object(forKey: "RepsMusicScrub") == nil ? nil : defaults.double(forKey: "RepsMusicScrub")
    }

    @MainActor
    static func run(store: LibraryStore, router: AppRouter) {
        guard !didRun, let mode = defaults.string(forKey: "RepsMusicDemo")?.lowercased() else { return }
        didRun = true
        let player = MusicPlayer.shared
        let song = store.song(id: defaults.string(forKey: "RepsMusicSong")) ?? store.song(id: router.selectedSongID)
        if mode == "failing" { player.connect() }
        guard ["playing", "paused"].contains(mode), let song else { return }
        Task {
            player.toggle(for: song)
            await player.settle()
            player.seek(to: defaults.object(forKey: "RepsMusicAt") == nil ? 47 : defaults.double(forKey: "RepsMusicAt"))
            if let loop = defaults.string(forKey: "RepsMusicLoop") {
                let ends = loop.split(separator: "-", omittingEmptySubsequences: false).map { Double($0) }
                if let start = ends.first ?? nil { player.setLoopStart(at: start) }
                if ends.count > 1, let end = ends[1] { player.setLoopEnd(at: end) }
            }
            if mode == "paused" { player.pause() }
            if defaults.bool(forKey: "RepsMusicSheet") {
                try? await Task.sleep(for: .seconds(0.8))
                router.isMusicPlayerOpen = true
            }
        }
    }
}
#endif
