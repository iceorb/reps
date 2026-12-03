import SwiftUI

/// The cover badge when the song can play here: connect, play or pause, ringed with progress while loaded.
struct MusicBadge: View {
    let song: Song
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = MusicMetrics

    var body: some View {
        let player = MusicPlayer.shared
        let current = player.isCurrent(song)
        let outer = M.badgeDisc + 2 * (M.badgeGap + M.badgeRing)
        let cutout = current ? outer + 2 * M.badgeGap : PracticeMetrics.Banner.playBadge
        ZStack {
            Circle().fill(Theme.panel).frame(width: cutout, height: cutout)
            if current {
                MusicClock(interval: 0.5) { position in
                    ZStack {
                        Circle().stroke(Theme.borderStrong, lineWidth: M.badgeRing)
                        Circle().trim(from: 0, to: player.duration > 0 ? position / player.duration : 0)
                            .stroke(Theme.inkBright, style: StrokeStyle(lineWidth: M.badgeRing, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: outer - M.badgeRing, height: outer - M.badgeRing)
                .transition(.opacity)
            }
            Circle().fill(Theme.primaryFill).frame(width: M.badgeDisc, height: M.badgeDisc)
            glyph(player, current: current).foregroundStyle(Theme.onPrimary)
        }
        .frame(width: PracticeMetrics.Banner.playBadge, height: PracticeMetrics.Banner.playBadge)
        .animation(Theme.Motion.fade, value: current)
    }

    @ViewBuilder
    private func glyph(_ player: MusicPlayer, current: Bool) -> some View {
        switch player.connection {
        case .connecting:
            ProgressView().controlSize(.mini).tint(Theme.onPrimary).scaleEffect(0.8)
        case .disconnected:
            RepsIconView(.link, size: 11)
        case .connected, .unavailable:
            MusicPlayGlyph(isPlaying: current && player.isPlaying, size: 9)
        }
    }
}

/// The song card's transport row: elapsed time, scrub line, total time, back ten seconds and loop.
struct SongTransport: View {
    @State private var scrub: TimeInterval?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let player = MusicPlayer.shared
        MusicClock { position in
            let shown = scrub ?? position
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 0) {
                        MusicScrubber(position: shown, scrub: $scrub)
                        HStack(spacing: Theme.Spacing.s) {
                            time(shown, label: "Elapsed")
                            Text("/").accessibilityHidden(true)
                            time(player.duration, label: "Length")
                            Spacer(minLength: 0)
                            buttons(player)
                        }
                    }
                } else {
                    HStack(spacing: Theme.Spacing.s + 2) {
                        time(shown, label: "Elapsed")
                        MusicScrubber(position: shown, scrub: $scrub)
                        time(player.duration, label: "Length")
                        buttons(player)
                    }
                }
            }
            .repsText(.label)
            .monospacedDigit()
            .foregroundStyle(Theme.muted)
        }
        #if DEBUG
        .onAppear { scrub = MusicDebug.heldScrub }
        #endif
    }

    private func time(_ seconds: TimeInterval, label: String) -> some View {
        Text(MusicTime.text(seconds))
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(label)
            .accessibilityValue(MusicTime.spoken(seconds))
    }

    private func buttons(_ player: MusicPlayer) -> some View {
        let looping = player.loop != nil
        let closed = looping && player.loopEnd != nil
        return HStack(spacing: 0) {
            Button { player.skip(by: -MusicMetrics.skipSeconds) } label: {
                RepsIconView(.back10, size: 20).foregroundStyle(Theme.ink)
            }
            .buttonStyle(.reps(.icon, haptic: .tap))
            .accessibilityLabel("Back 10 seconds")
            Button { cycleLoop(player) } label: {
                RepsIconView(.loop, size: 17)
                    .foregroundStyle(closed ? Theme.onPrimary : Theme.ink)
                    .padding(Theme.Spacing.s - 2)
                    .background(closed ? Theme.primaryFill : .clear, in: Circle())
                    // Outlined while only the start is set, filled once the loop has both ends.
                    .overlay(Circle().strokeBorder(looping && !closed ? Theme.inkBright : .clear, lineWidth: 1.5))
            }
            .buttonStyle(.reps(.icon, haptic: .toggle))
            .accessibilityLabel("Loop")
            .accessibilityValue(loopValue(player))
            .accessibilityHint(loopHint(player))
        }
        // Tucks the touch targets' slack past the card's inset so the glyphs line up with it.
        .padding(.trailing, -Theme.Spacing.s + 1)
    }

    /// One button, three presses: loop from here, loop until here, loop off.
    private func cycleLoop(_ player: MusicPlayer) {
        if player.loop == nil {
            player.setLoopStart()
        } else if player.loopEnd == nil {
            player.setLoopEnd()
        } else {
            player.clearLoop()
        }
    }

    private func loopValue(_ player: MusicPlayer) -> String {
        guard let loop = player.loop else { return "Off" }
        return "\(MusicTime.spoken(loop.lowerBound)) to \(MusicTime.spoken(loop.upperBound))"
    }

    private func loopHint(_ player: MusicPlayer) -> String {
        if player.loop == nil { return "Starts a loop here" }
        return player.loopEnd == nil ? "Ends the loop here" : "Turns the loop off"
    }
}
