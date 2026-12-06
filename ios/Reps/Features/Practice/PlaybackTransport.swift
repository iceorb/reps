import SwiftUI

/// The same transport stays in reach while reading the page or the expanded score.
struct SectionPlaybackActions: View {
    let song: Song
    @Environment(PracticePlayback.self) private var playback
    @State private var editingTiming = false
    @State private var showingTempo = false
    private var music: MusicPlayer { .shared }
    private var spotify: Bool { playback.usesSpotify && music.canPlay(song) }

    var body: some View {
        @Bindable var controls = playback
        VStack(spacing: 2) {
            if let notice = playback.throughNotice ?? playback.unavailable {
                Text(notice).repsText(.caption).foregroundStyle(Theme.inkBright)
                    .padding(.horizontal, Theme.Spacing.s)
                    .background(Theme.stage.opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
            }
            HStack(spacing: 2) {
                Button(action: primaryAction) {
                    Image(systemName: primaryIcon)
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 34, height: 34)
                        .foregroundStyle(Theme.stage)
                        .background(Theme.inkBright, in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(primaryLabel)
                .accessibilityValue(song.sections[safe: playback.soundingSection ?? song.currentSectionIndex]?.name ?? "")
                .disabled(!playback.isPlaying && !playback.canPlay)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    scopeButton(through: false, icon: "1.square")
                    scopeButton(through: true, icon: "text.line.first.and.arrowtriangle.forward")
                }
                .disabled(playback.isPlaying)
                Spacer(minLength: 0)
                if music.canPlay(song) {
                    Menu {
                        Picker("Playback source", selection: $controls.usesSpotify) {
                            Text("Tab audio").tag(false)
                            Text("Spotify").tag(true)
                        }
                    } label: {
                        Image(systemName: spotify ? "music.note" : "guitars")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Playback source")
                    .accessibilityValue(spotify ? "Spotify" : "Tab audio")
                    .disabled(playback.isPlaying)
                }
                if !spotify {
                    Button { showingTempo = true } label: {
                        VStack(spacing: 0) {
                            Text("\(playback.tabBPM)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                                .lineLimit(1)
                            Text("BPM").font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.muted)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Tab tempo")
                    .accessibilityValue("\(playback.tabBPM) beats per minute")
                    .accessibilityAdjustableAction { direction in
                        if direction == .increment { playback.setTabBPM(playback.tabBPM + 1) }
                        if direction == .decrement { playback.setTabBPM(playback.tabBPM - 1) }
                    }
                    .popover(isPresented: $showingTempo) {
                        TabTempoControls(songBPM: song.bpm, playback: playback)
                            .presentationCompactAdaptation(.popover)
                    }
                }
                Menu { options } label: {
                    Image(systemName: "ellipsis")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Playback options")
            }
            .buttonStyle(.plain)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.inkBright)
            .padding(.horizontal, Theme.Spacing.xs)
            .frame(maxWidth: 338)
            .glassEffect(.regular, in: Capsule())
        }
        .sheet(isPresented: $editingTiming) {
            if let score = playback.player.score {
                RecordingCueEditor(song: song, bars: score.bars.count, existing: playback.recordingCue)
            }
        }
    }

    private func scopeButton(through: Bool, icon: String) -> some View {
        let selected = playback.playsThrough == through
        let title = through ? "Play through sections" : "Play this phrase"
        return Button { playback.playsThrough = through } label: {
            Image(systemName: icon)
                .frame(width: 36, height: 30)
                .background(selected ? Theme.borderStrong : .clear, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(selected ? Theme.inkBright : Theme.muted)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .help(title)
    }

    private var primaryLabel: String {
        if playback.recordingRun != nil {
            if !playback.recordingReady { return "Cancel Spotify playback" }
            if music.connection == .disconnected { return "Reconnect Spotify" }
            return music.isPlaying ? "Pause Spotify" : "Resume Spotify"
        }
        if playback.isPlaying { return playback.playsThrough ? "Stop play through" : "Stop section" }
        if spotify { return playback.recordingCue == nil ? "Set Spotify timing" : "Play with Spotify" }
        return playback.playsThrough ? "Play through" : "Play section"
    }

    private var primaryIcon: String {
        if playback.recordingReady { return music.isPlaying ? "pause.fill" : "play.fill" }
        return playback.isPlaying ? "stop.fill" : "play.fill"
    }

    private func primaryAction() {
        if playback.recordingReady {
            if music.connection == .disconnected { music.connect() } else { music.togglePlayback() }
        } else if playback.isPlaying {
            playback.stop()
        } else if spotify {
            if playback.recordingCue != nil { playback.playRecording(through: playback.playsThrough) }
            else { editingTiming = true }
        } else { playback.play(through: playback.playsThrough) }
    }

    @ViewBuilder private var options: some View {
        @Bindable var controls = playback
        if playback.recordingRun != nil {
            Button("Stop Spotify section", systemImage: "stop.fill") { playback.stop() }
        }
        if music.canPlay(song) {
            Toggle("Hear tab guitar with Spotify", isOn: $controls.playsRecordingGuide)
            Button(playback.recordingCue == nil ? "Set Spotify timing" : "Edit Spotify timing", systemImage: "slider.horizontal.3") {
                editingTiming = true
            }
            .disabled(playback.isPlaying || !playback.canPlay)
        }
        if !spotify {
            Toggle("Loop section", isOn: Binding(get: { playback.player.isLooping }, set: { playback.setLooping($0) }))
                .disabled(playback.playsThrough)
        }
        Picker("Guitar tone", selection: Binding(get: { playback.tone }, set: { playback.setTone($0) })) {
            ForEach(GuitarTone.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu)
    }
}

private struct TabTempoControls: View {
    let songBPM: Int
    let playback: PracticePlayback
    @State private var exact = false
    @State private var entered = ""
    @FocusState private var keyboard: Bool

    var body: some View {
        VStack(spacing: 10) {
            Text("Tab tempo").font(.headline)
            if exact {
                HStack {
                    TextField("\(playback.tabBPM)", text: $entered)
                        .accessibilityLabel("Exact tab tempo in BPM")
                        .keyboardType(UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad)
                        .focused($keyboard)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(apply)
                    Button(action: apply) {
                        Text("Apply").frame(minWidth: 48, minHeight: 44)
                    }
                    .disabled(value == nil)
                }
                .frame(minHeight: 44)
                .onAppear { keyboard = true }
                Button("Cancel") { endEntry() }
            } else {
                HStack {
                    key(-1)
                    Button {
                        entered = ""
                        exact = true
                    } label: {
                        Text("\(playback.tabBPM) BPM")
                            .font(.title3.weight(.semibold)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityLabel("Enter exact tempo")
                    .accessibilityValue("\(playback.tabBPM) beats per minute")
                    key(1)
                }
            }
            HStack {
                ForEach([0.5, 0.75], id: \.self) { rate in
                    Button("\(Int(rate * 100))%") { playback.setSpeed(rate); endEntry() }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                Button("100%") { playback.setSpeed(1); endEntry() }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            Divider()
            Button("Reset to song · \(songBPM) BPM") { playback.setTabBPM(songBPM); endEntry() }
        }
        .buttonStyle(.plain)
        .padding()
        .frame(idealWidth: 238)
    }

    private var value: Int? {
        guard let bpm = Int(entered), (20...350).contains(bpm) else { return nil }
        return bpm
    }

    private func endEntry() {
        keyboard = false
        exact = false
    }

    private func apply() {
        guard let value else { return }
        playback.setTabBPM(value)
        endEntry()
    }

    private func key(_ delta: Int) -> some View {
        HoldStepper(icon: delta < 0 ? .minus : .plus,
                    label: delta < 0 ? "Slower" : "Faster") {
            let next = playback.tabBPM + delta
            guard (20...350).contains(next) else { return false }
            playback.setTabBPM(next)
            return true
        }
    }
}
