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
                    SectionPlaybackActions(song: song)
                    if playback.recordingRun == nil {
                        FlowLayout(spacing: M.optionGap, lineSpacing: 0) { options }
                    }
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

/// All three playback actions keep their place as the selected section starts or stops.
struct SectionPlaybackActions: View {
    let song: Song
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingTiming = false

    var body: some View {
        let recording = playback.recordingRun != nil
        let through = playback.playingSection != nil
        let section = playback.player.isPlaying && !through
        let music = MusicPlayer.shared
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            layout {
                action("Section", active: section, idle: "Play section", stop: "Stop section") {
                    if section { playback.stop() } else { playback.play() }
                }
                action("Play through", active: through, idle: "Play through", stop: "Stop play through") {
                    if through { playback.stop() } else { playback.play(through: true) }
                }
                .disabled(!through && song.currentSectionIndex + 1 >= song.sections.count)
                if music.canPlay(song) {
                    let needsTiming = playback.recordingCue == nil
                    action("Spotify", active: recording, idle: needsTiming ? "Set Spotify timing" : "Play with Spotify",
                           stop: playback.recordingReady ? "Stop Spotify section" : "Cancel Spotify playback",
                           caption: needsTiming ? "Set timing" : nil) {
                        if recording { playback.stop() }
                        else if needsTiming { editingTiming = true }
                        else { playback.playRecording() }
                    }
                }
            }
            if music.canPlay(song), let score = playback.player.score {
                RecordingCueControls(song: song, editing: $editingTiming)
                    .sheet(isPresented: $editingTiming) {
                        RecordingCueEditor(song: song, bars: score.bars.count, existing: playback.recordingCue)
                    }
            }
        }
    }

    private func action(_ title: String, active: Bool, idle: String, stop: String,
                        caption: String? = nil, perform: @escaping () -> Void) -> some View {
        let disabled = playback.isPlaying && !active
        return Button(action: perform) {
            VStack(spacing: 4) {
                Text(title).repsText(.button)
                Label(active ? (playback.recordingRun != nil && !playback.recordingReady ? "Cancel" : "Stop") : caption ?? "Play",
                      systemImage: active ? "stop.fill" : caption == nil ? "play.fill" : "timer")
                    .repsText(.caption)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.vertical, 2)
            .foregroundStyle(active ? Theme.onPrimary : Theme.ink)
            .background(active ? Theme.primaryFill : Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .accessibilityLabel(active ? stop : idle)
        .disabled(disabled)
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
