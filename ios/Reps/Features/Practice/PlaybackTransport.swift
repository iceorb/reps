import SwiftUI

/// Section playback under the sheet (web `#reader-transport`): the wave listening to
/// the guitar, then play/stop, loop and speed. Shows the web's reason text when the section
/// cannot be played.
struct PlaybackTransport: View {
    let song: Song
    @Environment(PracticePlayback.self) private var playback

    private typealias M = PracticeMetrics.Transport

    var body: some View {
        Group {
            if let reason = playback.unavailable {
                Text(reason)
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Theme.Spacing.m + 2)
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    PlaybackPattern()
                        .frame(height: M.stripHeight)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
                        .padding(.top, M.stripTop)
                        .padding(.bottom, M.stripBottom)
                    HStack(spacing: Theme.Spacing.m) {
                        PlayButton(song: song)
                        if song.currentSectionIndex + 1 < song.sections.count && !playback.isPlaying {
                            PlayThroughButton(song: song)
                        }
                        Spacer(minLength: 0)
                    }
                    if playback.recordingRun == nil {
                        FlowLayout(spacing: M.optionGap, lineSpacing: 0) { options }
                    }
                    RecordingCueControls(song: song)
                    if let notice = playback.throughNotice {
                        Text(notice).repsText(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Section playback")
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: playback.unavailable)
    }

    @ViewBuilder private var options: some View {
        LoopButton().disabled(playback.playingSection != nil)
        SpeedMenu()
        Menu {
            Picker("Guitar tone", selection: Binding(get: { playback.tone }, set: {
                Haptics.shared.select()
                playback.setTone($0)
            })) {
                ForEach(GuitarTone.allCases, id: \.self) { tone in
                    Text(tone.rawValue).tag(tone)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(playback.tone.rawValue).repsText(.caption).foregroundStyle(Theme.ink)
                RepsIconView(.chevron, size: M.chevron).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: Theme.Size.minTouch)
        }
        .accessibilityLabel("Guitar tone")
        .accessibilityValue(playback.tone.rawValue)
    }
}

/// The wave driven by the sampler's spectrum while a section plays.
struct PlaybackPattern: View {
    @Environment(PracticePlayback.self) private var playback

    var body: some View {
        FlowWave(isActive: playback.patternActive, seconds: { _ in playback.patternElapsed }, bands: { [playback] _ in playback.levels() })
    }
}

/// Play / stop: the light disc from the web with the glyph morphing between states and a ring
/// that breathes out on every downbeat.
struct PlayButton: View {
    let song: Song
    @Environment(LibraryStore.self) private var store
    var showsLabel = true
    var discSize: CGFloat = PracticeMetrics.Transport.disc
    var iconSize: CGFloat = PracticeMetrics.Transport.discIcon
    @Environment(PracticePlayback.self) private var playback

    var body: some View {
        let isPlaying = playback.isPlaying
        Button {
            if playback.isPlaying { playback.stop() }
            else {
                playback.configure(song: song, tempo: store.prefs.tempo(for: song))
                playback.play()
            }
        } label: {
            HStack(spacing: Theme.Spacing.s + 2) {
                PlayDisc(isPlaying: isPlaying, size: discSize, iconSize: iconSize, pulse: playback.downbeats)
                if showsLabel {
                    Text(isPlaying ? "Stop playback" : "Play section")
                        .repsText(.button)
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.18), value: isPlaying)
                }
            }
            .padding(.trailing, showsLabel ? Theme.Spacing.s - 2 : 0)
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .accessibilityLabel(isPlaying ? "Stop playback" : "Play section")
    }
}

struct PlayThroughButton: View {
    let song: Song
    @Environment(LibraryStore.self) private var store
    var compact = false
    @Environment(PracticePlayback.self) private var playback

    var body: some View {
        Button {
            playback.configure(song: song, tempo: store.prefs.tempo(for: song))
            playback.play(through: true)
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "play.rectangle.on.rectangle")
                if !compact { Text("Play through").repsText(.button) }
            }
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
        }
        .buttonStyle(.repsPlain)
        .accessibilityLabel("Play through")
        .accessibilityHint("Play from this section through the following sections.")
    }
}

struct PlayDisc: View {
    let isPlaying: Bool
    var size: CGFloat = PracticeMetrics.Transport.disc
    var iconSize: CGFloat = PracticeMetrics.Transport.discIcon
    var pulse = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPlaying, !reduceMotion {
                Circle()
                    .strokeBorder(Theme.primaryFill, lineWidth: Theme.Stroke.hairline)
                    .keyframeAnimator(initialValue: 0.0, trigger: pulse) { ring, value in
                        ring.scaleEffect(1 + 0.42 * value).opacity(value == 0 ? 0 : 0.7 * (1 - value))
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(0.0, duration: 0.001)
                            CubicKeyframe(1.0, duration: 0.5)
                            CubicKeyframe(0.0, duration: 0.001)
                        }
                    }
            }
            Circle().fill(Theme.primaryFill)
            ZStack {
                if isPlaying {
                    RepsIconView(.stop, size: iconSize).transition(glyphTransition)
                } else {
                    RepsIconView(.play, size: iconSize).transition(glyphTransition)
                }
            }
            .foregroundStyle(Theme.onPrimary)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : Theme.Motion.pressUp, value: isPlaying)
    }

    private var glyphTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
    }
}

/// Loop toggle (web `.fr-audio-loop`); the arrows turn half a revolution each time it flips.
struct LoopButton: View {
    var showsLabel = true
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turns = 0.0

    var body: some View {
        let isLooping = playback.player.isLooping
        Button {
            playback.setLooping(!isLooping)
            turns += 0.5
        } label: {
            HStack(spacing: Theme.Spacing.xs + 2) {
                RepsIconView(.loop)
                    .rotationEffect(.degrees(reduceMotion ? 0 : turns * 360))
                if showsLabel { Text("Loop").repsText(.caption).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(isLooping ? Theme.inkBright : Theme.muted)
            .padding(.horizontal, Theme.Spacing.s)
            .frame(minHeight: 30)
            .background(isLooping ? Theme.track : Theme.track.opacity(0),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                .strokeBorder(isLooping ? Theme.borderStrong : Theme.borderStrong.opacity(0), lineWidth: Theme.Stroke.hairline))
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : Theme.Motion.pressUp, value: isLooping)
            .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: turns)
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .accessibilityLabel("Loop section")
        .accessibilityValue(isLooping ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Playback speed (web `.fr-audio-speed`): a native menu behind the web's quiet label.
struct SpeedMenu: View {
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var editingTempo = false
    @State private var enteredTempo = ""

    private func label(_ speed: Double) -> String {
        "\(Int((Double(playback.baseBPM) * speed).rounded())) BPM · " + speed.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }

    var body: some View {
        let speed = playback.player.speed
        Menu {
            Picker("Playback speed", selection: Binding(get: { speed }, set: { value in
                guard value != speed else { return }
                Haptics.shared.select()
                playback.setSpeed(value)
            })) {
                ForEach(Array(Set(TabPlayer.speeds + [speed])).sorted(), id: \.self) { value in
                    Text(label(value)).tag(value)
                }
            }
            Button("Set BPM…") {
                enteredTempo = String(Int((Double(playback.baseBPM) * speed).rounded()))
                editingTempo = true
            }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(label(speed))
                    .repsText(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: speed))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: speed)
                RepsIconView(.chevron, size: PracticeMetrics.Transport.chevron).foregroundStyle(Theme.muted)
            }
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
        .alert("Section tempo", isPresented: $editingTempo) {
            TextField("BPM", text: $enteredTempo).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Apply") {
                if let bpm = Int(enteredTempo), (20...350).contains(bpm) {
                    playback.setSpeed(Double(bpm) / Double(max(1, playback.baseBPM)))
                }
            }
            .disabled(!(20...350).contains(Int(enteredTempo) ?? 0))
        } message: {
            Text("Enter a tempo from 20 to 350 BPM.")
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(label(speed))
    }
}
