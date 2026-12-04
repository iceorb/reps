import SwiftUI

/// The song on the stand, with its playing setup and the recording on the cover.
struct SongBanner: View {
    let song: Song
    var onOptions: () -> Void
    @Environment(\.openURL) private var openURL
    private typealias M = PracticeMetrics.Banner

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            cover
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).repsText(.title).foregroundStyle(Theme.inkBright)
                    .accessibilityAddTraits(.isHeader)
                Text(song.artistLine).repsText(.callout).foregroundStyle(Theme.muted)
                Text(details)
                    .repsText(.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            options
        }
        .padding(.vertical, Theme.Spacing.s)
        .overlay(alignment: .bottom) { PracticeRule() }
    }

    private var details: String {
        var facts = [song.tuning]
        if song.capo > 0 { facts.append("Capo \(song.capo)") }
        facts += [song.arrangementRating.difficulty, song.arrangementRating.playingStyle].compactMap { $0 }
        return facts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder
    private var cover: some View {
        let art = CoverArt(song: song, size: 56)
        let music = MusicPlayer.shared
        if music.canPlay(song) {
            let playing = music.isCurrent(song) && music.isPlaying
            Button {
                switch music.connection {
                case .disconnected: music.connect(for: song)
                case .connected: music.toggle(for: song)
                case .connecting, .unavailable: break
                }
            } label: {
                art.overlay(alignment: .bottomTrailing) {
                    MusicBadge(song: song).offset(x: M.playBadge * 0.3, y: M.playBadge * 0.3)
                }
            }
            .buttonStyle(.reps(.bare, haptic: .tap))
            .accessibilityLabel(music.connection == .connected ? (playing ? "Pause" : "Play \(song.title)")
                                : music.connection == .connecting ? "Connecting to Spotify" : "Connect Spotify")
            .accessibilityHint(music.connection == .connected ? "" : "Plays the recording here once connected")
        } else if let spotify = song.spotifyURL {
            Button { openURL(spotify) } label: {
                art.overlay(alignment: .bottomTrailing) {
                    RepsIconView(.play, size: 9)
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: M.playBadge, height: M.playBadge)
                        .background(Theme.primaryFill, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.panel, lineWidth: 2))
                        .offset(x: M.playBadge * 0.3, y: M.playBadge * 0.3)
                }
            }
            .buttonStyle(.reps(.bare, haptic: .tap))
            .accessibilityLabel("Listen on Spotify")
            .accessibilityHint(song.artwork == nil ? "Searches Spotify for this song" : "Opens the recording on Spotify")
        } else {
            art
        }
    }

    private var options: some View {
        Button(action: onOptions) {
            RepsIconView(.more, size: 17)
                .foregroundStyle(Theme.inkBright)
                .frame(width: M.menuWidth, height: M.menuWidth - Theme.Spacing.xs)
                .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.control - 1, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control - 1, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
                .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
        // Tucks the touch target's slack into the card's corner so the glyph lines up with the inset.
        .padding(.top, -(Theme.Size.minTouch - M.menuWidth) / 2 - Theme.Spacing.xs)
        .padding(.trailing, -(Theme.Size.minTouch - M.menuWidth) / 2 - Theme.Spacing.s)
        .accessibilityLabel("Song options")
    }

}
