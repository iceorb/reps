import SwiftUI

/// The full player: cover, title, a wide scrub line, transport, the loop and a way out to Spotify.
struct MusicPlayerSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scrub: TimeInterval?

    private typealias M = MusicMetrics

    var body: some View {
        let player = MusicPlayer.shared
        let song = store.song(id: player.songID)
        SheetScaffold(title: "Now playing", detents: [.large]) {
            if let track = player.track {
                PlayerLayout(sideBySide: verticalSize == .compact && !typeSize.isAccessibilitySize) { width in
                    CoverArt(song: song, size: width, radius: Theme.Radius.card)
                } heading: {
                    heading(title: song?.title ?? track.title, artist: song?.artistLine ?? track.artist)
                } controls: {
                    position(player)
                    transport(player)
                } extras: {
                    loop(player)
                    Button { openURL(song?.spotifyURL ?? URL(string: "https://open.spotify.com/track/" + track.id)!) } label: {
                        Text("Open in Spotify").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.repsPlain)
                    .accessibilityHint("Opens the recording on Spotify")
                }
            } else {
                Text("Nothing is playing.")
                    .repsText(.body)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.xxxl)
            }
        }
    }

    private func heading(title: String, artist: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .repsText(.pageTitle)
                .foregroundStyle(Theme.inkBright)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if !artist.isEmpty {
                Text(artist).repsText(.body).foregroundStyle(Theme.muted).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func position(_ player: MusicPlayer) -> some View {
        MusicClock { position in
            let shown = scrub ?? position
            VStack(spacing: 0) {
                MusicScrubber(position: shown, scrub: $scrub, isWide: true)
                HStack {
                    Text(MusicTime.text(shown))
                        .accessibilityLabel("Elapsed")
                        .accessibilityValue(MusicTime.spoken(shown))
                    Spacer(minLength: Theme.Spacing.s)
                    Text(MusicTime.text(player.duration - shown, remaining: true))
                        .accessibilityLabel("Remaining")
                        .accessibilityValue(MusicTime.spoken(player.duration - shown))
                }
                .repsText(.label)
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
            }
        }
    }

    private func transport(_ player: MusicPlayer) -> some View {
        HStack(spacing: Theme.Spacing.xxl) {
            skip(.back10, by: -M.skipSeconds, label: "Back 10 seconds")
            Button { player.togglePlayback() } label: {
                MusicPlayGlyph(isPlaying: player.isPlaying, needsConnection: player.connection != .connected, size: 26)
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: M.sheetPlay, height: M.sheetPlay)
                    .background(Theme.primaryFill, in: Circle())
            }
            .buttonStyle(.reps(.bare, haptic: .toggle))
            .disabled(player.connection == .connecting)
            .accessibilityLabel(player.connection != .connected ? "Reconnect Spotify" : player.isPlaying ? "Pause" : "Play")
            skip(.forward10, by: M.skipSeconds, label: "Forward 10 seconds")
        }
        .frame(maxWidth: .infinity)
    }

    private func skip(_ icon: RepsIcon, by seconds: TimeInterval, label: String) -> some View {
        Button { MusicPlayer.shared.skip(by: seconds) } label: {
            RepsIconView(icon, size: M.sheetSkipIcon)
                .foregroundStyle(Theme.ink)
                .frame(width: Theme.Size.minTouch + Theme.Spacing.s, height: Theme.Size.minTouch + Theme.Spacing.s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .tap))
        .accessibilityLabel(label)
    }

    private func loop(_ player: MusicPlayer) -> some View {
        Card {
            SectionHeader(title: "Loop", icon: .loop) {
                Text(player.loop.map { "\(MusicTime.text($0.lowerBound)) – \(MusicTime.text($0.upperBound))" } ?? "Off")
                    .repsText(.label)
                    .monospacedDigit()
                    .foregroundStyle(player.loop == nil ? Theme.muted : Theme.inkBright)
                    .contentTransition(.numericText())
                    .accessibilityLabel(player.loop.map { "\(MusicTime.spoken($0.lowerBound)) to \(MusicTime.spoken($0.upperBound))" } ?? "Off")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) { loopButtons(player) }
                VStack(spacing: Theme.Spacing.s) { loopButtons(player) }
            }
        }
        .animation(Theme.Motion.fade, value: player.loop)
    }

    @ViewBuilder
    private func loopButtons(_ player: MusicPlayer) -> some View {
        Group {
            Button { player.setLoopStart() } label: { Text("Set start").frame(maxWidth: .infinity) }
                .accessibilityHint("Starts the loop at the current position")
            Button { player.setLoopEnd() } label: { Text("Set end").frame(maxWidth: .infinity) }
                .accessibilityHint("Ends the loop at the current position")
            Button { player.clearLoop() } label: { Text("Clear").frame(maxWidth: .infinity) }
                .disabled(player.loop == nil)
        }
        .buttonStyle(TransportButtonStyle(kind: .secondary))
        .lineLimit(1)
    }
}

/// Stacks the player on a tall sheet; on a short one the cover sits beside the heading and transport.
private struct PlayerLayout<Cover: View, Heading: View, Controls: View, Extras: View>: View {
    let sideBySide: Bool
    @ViewBuilder var cover: (CGFloat) -> Cover
    @ViewBuilder var heading: Heading
    @ViewBuilder var controls: Controls
    @ViewBuilder var extras: Extras
    @Environment(\.containerWidth) private var containerWidth

    private typealias M = MusicMetrics

    var body: some View {
        Group {
            if sideBySide {
                VStack(spacing: Theme.Spacing.l) {
                    HStack(alignment: .center, spacing: Theme.Spacing.xl) {
                        cover(M.sheetCoverCompact)
                        VStack(spacing: Theme.Spacing.s) {
                            heading
                            controls
                        }
                    }
                    extras
                }
            } else {
                VStack(spacing: Theme.Spacing.l) {
                    cover(min(M.sheetCoverMax, (min(containerWidth, M.sheetContentMax) - Theme.Spacing.xl * 2) * M.sheetCoverShare))
                        .padding(.vertical, Theme.Spacing.s)
                    heading
                    controls
                    extras
                }
                .frame(maxWidth: M.sheetContentMax)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
