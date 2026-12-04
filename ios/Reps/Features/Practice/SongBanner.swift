import SwiftUI

/// "On the stand" banner: cover, kicker, title and artist, with the song's tuning, capo, tempo
/// and recording in one row of facts underneath; a song that can play in the app gets a transport row instead.
struct SongBanner: View {
    let song: Song
    var onOptions: () -> Void
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.containerWidth) private var containerWidth
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PracticePlayback.self) private var playback: PracticePlayback?

    private typealias M = PracticeMetrics.Banner

    private struct Fact: Identifiable {
        let label: String
        let value: String
        let hint: String
        var action: () -> Void
        var id: String { label }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        let music = MusicPlayer.shared
        let playsHere = music.canPlay(song)
        let isLoaded = playsHere && music.isCurrent(song)
        let musicPlaying = isLoaded && music.isPlaying
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Theme.Spacing.l) {
                cover
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.s + 1) {
                        MiniBars(playback: playback, musicPlaying: musicPlaying)
                        Text(song.id == DailyDrill.songID ? "Guitar course" : "On the stand").repsText(.eyebrow)
                    }
                    .foregroundStyle(Theme.muted)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(playback?.isPlaying == true || musicPlaying ? "On the stand, playing" : (song.id == DailyDrill.songID ? "Guitar course" : "On the stand"))
                    Text(song.title)
                        .repsText(.display)
                        .foregroundStyle(Theme.inkBright)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(song.artistLine)
                        .repsText(.body)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                    ArrangementRatingView(rating: song.arrangementRating)
                    if playsHere, music.failed {
                        Text("Couldn’t reach Spotify. Tap to retry.")
                            .repsText(.caption)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                options
            }
            .padding(M.insets)
            if isLoaded {
                SongTransport()
                    .padding(.horizontal, M.insets.leading)
                    .padding(.top, -M.transportLift)
                    .padding(.bottom, M.transportBottom)
                    .transition(.opacity)
            }
            Theme.border.frame(height: Theme.Stroke.hairline)
            facts(playsHere: playsHere)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: isLoaded)
        .animation(Theme.Motion.fade, value: music.failed)
    }

    @ViewBuilder
    private var cover: some View {
        let art = CoverArt(song: song, size: coverSize)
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

    private func facts(playsHere: Bool) -> some View {
        var items = [
            Fact(label: "Tuning", value: song.tuning.isEmpty ? Song.defaultTuning : song.tuning, hint: "Edits the tuning", action: onOptions),
            Fact(label: "Capo", value: song.capo > 0 ? "Fret \(song.capo)" : "None", hint: "Edits the capo", action: onOptions),
            Fact(label: "Tempo", value: "\(song.bpm) BPM", hint: "Edits the tempo", action: onOptions),
        ]
        if !playsHere, let spotify = song.spotifyURL {
            items.append(Fact(label: "Listen", value: "Spotify",
                              hint: song.artwork == nil ? "Searches Spotify for this song" : "Opens the recording on Spotify") { openURL(spotify) })
        }
        return Group {
            if typeSize.isAccessibilitySize {
                // Four columns cannot hold the values at accessibility sizes, so they pair up.
                let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 { Theme.border.frame(height: Theme.Stroke.hairline) }
                        HStack(spacing: 0) { ForEach(row) { cell($0) } }
                    }
                }
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, fact in
                        if index > 0 {
                            Theme.border.frame(width: Theme.Stroke.hairline).padding(.vertical, Theme.Spacing.m)
                        }
                        cell(fact)
                    }
                }
            }
        }
        .padding(.horizontal, M.insets.leading - M.factPadding)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cell(_ fact: Fact) -> some View {
        Button(action: fact.action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(fact.label).repsText(.caption).foregroundStyle(Theme.muted)
                Text(fact.value)
                    .repsText(.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Spacing.m)
            .padding(.leading, M.factPadding)
            .padding(.trailing, Theme.Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .tap))
        .accessibilityLabel("\(fact.label), \(fact.value)")
        .accessibilityHint(fact.hint)
    }

    private var coverSize: CGFloat {
        guard layoutClass.isCompact else { return Theme.Size.bannerCover }
        return containerWidth < M.narrowWidth ? Theme.Size.coverThumb : M.coverCompact
    }
}

/// The four little level bars beside "On the stand". While a section plays they follow the
/// guitar's spectrum; otherwise they rest at the web's fixed heights.
private struct MiniBars: View {
    let playback: PracticePlayback?
    /// The recording is playing in the app; the bars idle to it when no tab playback drives them.
    var musicPlaying = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = PracticeMetrics.Banner

    var body: some View {
        let isLive = playback?.isPlaying == true && !reduceMotion
        let idles = musicPlaying && !isLive && !reduceMotion
        TimelineView(.animation(minimumInterval: Theme.Motion.patternFrame, paused: !isLive && !idles)) { context in
            let levels = isLive ? playback?.levels() ?? [] : idles ? Self.idleLevels(at: context.date) : []
            HStack(alignment: .center, spacing: M.barGap) {
                ForEach(Array(M.barHeights.enumerated()), id: \.offset) { index, rest in
                    Capsule().frame(width: M.barWidth, height: height(index, rest: rest, levels: levels))
                }
            }
            .animation(.spring(duration: 0.16, bounce: 0.2), value: levels)
        }
        .frame(height: M.barsHeight)
        .animation(Theme.Motion.pressUp, value: isLive || idles)
        .accessibilityHidden(true)
    }

    /// One level per bar, each swaying at its own rate.
    private static func idleLevels(at date: Date) -> [Float] {
        let time = date.timeIntervalSinceReferenceDate
        return M.barHeights.indices.map { index in
            let rate = 2.1 + 0.9 * Double(index), phase = 1.7 * Double(index)
            return Float(0.5 + 0.22 * sin(time * rate + phase) + 0.14 * sin(time * rate * 1.9 + phase))
        }
    }

    private func height(_ index: Int, rest: CGFloat, levels: [Float]) -> CGFloat {
        guard !levels.isEmpty else { return rest }
        let span = levels.count / M.barHeights.count
        let slice = levels[(index * span)..<min(levels.count, (index + 1) * span)]
        let peak = CGFloat(slice.max() ?? 0)
        return 3 + (M.barsHeight - 3) * min(1, peak * peak * 1.4)
    }
}
