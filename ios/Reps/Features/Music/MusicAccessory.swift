import SwiftUI

/// The music half of the bottom accessory: small cover and "Title · Artist"; tapping it opens the player sheet.
struct MusicAccessoryLabel: View {
    var showsText = true
    /// Shows the playhead time in place of the title (minimised tab bar).
    var showsTime = false
    var coverSize = MusicMetrics.accessoryCover
    /// Width the text asks for when the accessory works out what fits; it still takes all the room it is given.
    var textIdeal: CGFloat?

    @Environment(AppRouter.self) private var router
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let player = MusicPlayer.shared
        let song = store.song(id: player.songID)
        let title = song?.title ?? player.track?.title ?? ""
        let artist = song?.artistLine ?? player.track?.artist ?? ""
        Button { router.isMusicPlayerOpen = true } label: {
            HStack(spacing: Theme.Spacing.s + 2) {
                CoverArt(song: song, size: coverSize, radius: Theme.Radius.small)
                if showsTime {
                    MusicClock(interval: 0.5) { position in
                        Text(MusicTime.text(position)).repsText(.numeral).foregroundStyle(Theme.inkBright)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    Spacer(minLength: 0)
                } else if showsText {
                    Text("\(Text(title).foregroundStyle(Theme.inkBright))\(Text(artist.isEmpty ? "" : " · " + artist).foregroundStyle(Theme.muted))")
                        .repsText(.label)
                        .lineLimit(1)
                        .frame(idealWidth: textIdeal, alignment: .leading)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, artist].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(player.isPlaying ? "Playing" : "Paused")
        .accessibilityHint("Opens the player")
    }
}

/// Play or pause for the loaded track.
struct MusicToggleButton: View {
    var body: some View {
        let player = MusicPlayer.shared
        Button { player.togglePlayback() } label: {
            MusicPlayGlyph(isPlaying: player.isPlaying, needsConnection: player.connection != .connected).foregroundStyle(Theme.inkBright)
        }
        .buttonStyle(.reps(.icon, haptic: .tap))
        .disabled(player.connection == .connecting)
        .accessibilityLabel(player.connection != .connected ? "Reconnect Spotify" : player.isPlaying ? "Pause music" : "Play music")
    }
}

struct MusicBackButton: View {
    var body: some View {
        Button { MusicPlayer.shared.skip(by: -MusicMetrics.skipSeconds) } label: {
            RepsIconView(.back10, size: 20).foregroundStyle(Theme.ink)
        }
        .buttonStyle(.reps(.icon, haptic: .tap))
        .accessibilityLabel("Back 10 seconds")
    }
}
