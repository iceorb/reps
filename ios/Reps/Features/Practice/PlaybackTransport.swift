import SwiftUI

/// The same transport stays in reach while reading the page or the expanded score.
struct SectionPlaybackActions: View {
    let song: Song
    var showsTimerStatus = false
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingTiming = false
    @State private var editingBPM = false
    @State private var enteredBPM = ""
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
                    HStack(spacing: 5) {
                        Image(systemName: primaryIcon)
                        if !typeSize.isAccessibilitySize {
                            Text(primaryTitle).lineLimit(1).truncationMode(.tail)
                        }
                    }
                    .frame(minWidth: 40, maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(primaryLabel)
                .disabled(!playback.isPlaying && !playback.canPlay)
                Menu {
                    Picker("Playback range", selection: $controls.playsThrough) {
                        Text("This section").tag(false)
                        Text("Play through").tag(true)
                    }
                } label: {
                    dockLabel(playback.playsThrough ? "Through" : "Section", symbol: "text.line.first.and.arrowtriangle.forward")
                }
                .accessibilityLabel("Playback range")
                .accessibilityValue(playback.playsThrough ? "Play through" : "This section")
                .disabled(playback.isPlaying)
                if music.canPlay(song) {
                    Menu {
                        Picker("Playback source", selection: $controls.usesSpotify) {
                            Text("Tab audio").tag(false)
                            Text("Spotify").tag(true)
                        }
                    } label: { dockLabel(spotify ? "Spotify" : "Tab audio", symbol: "speaker.wave.2") }
                    .accessibilityLabel("Playback source")
                    .accessibilityValue(spotify ? "Spotify" : "Tab audio")
                    .disabled(playback.isPlaying)
                }
                Menu { options } label: {
                    VStack(spacing: 1) {
                        Image(systemName: "ellipsis")
                        if showsTimerStatus && SmartPracticeTimer.shared.enabled {
                            Text(SmartPracticeTimer.shared.counted ? "Counting" : "Timer on")
                                .font(.caption2).foregroundStyle(.mint).lineLimit(1)
                        }
                    }
                    .frame(minWidth: 35, minHeight: Theme.Size.minTouch)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Playback options")
                .accessibilityValue(showsTimerStatus && SmartPracticeTimer.shared.enabled ? "Smart timer on. " + SmartPracticeTimer.shared.status : "")
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.inkBright)
            .padding(.horizontal, Theme.Spacing.m)
            .glassEffect(.regular, in: Capsule())
        }
        .sheet(isPresented: $editingTiming) {
            if let score = playback.player.score {
                RecordingCueEditor(song: song, bars: score.bars.count, existing: playback.recordingCue)
            }
        }
        .alert("Section tempo", isPresented: $editingBPM) {
            TextField("BPM", text: $enteredBPM).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Apply") {
                if let bpm = Int(enteredBPM), (20...350).contains(bpm) {
                    playback.setSpeed(Double(bpm) / Double(max(1, playback.baseBPM)))
                }
            }
        }
    }

    private func dockLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 3) {
            if typeSize.isAccessibilitySize { Image(systemName: symbol) }
            else { Text(title).lineLimit(1).fixedSize() }
            Image(systemName: "chevron.down").font(.caption2)
        }
        .padding(.horizontal, 4)
        .frame(minHeight: Theme.Size.minTouch)
        .contentShape(Rectangle())
    }

    private var primaryTitle: String {
        if playback.recordingRun != nil {
            if !playback.recordingReady { return "Starting…" }
            if music.connection == .disconnected { return "Reconnect" }
            return music.isPlaying ? "Pause" : "Resume"
        }
        let name = song.sections[safe: playback.soundingSection ?? song.currentSectionIndex]?.name ?? "section"
        return (playback.isPlaying ? "Stop " : "Play ") + name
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
        if showsTimerStatus && SmartPracticeTimer.shared.enabled {
            Text("Smart timer on · " + SmartPracticeTimer.shared.status)
        }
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
            Menu("Tab tempo · \(Int((Double(playback.baseBPM) * playback.player.speed).rounded())) BPM") {
                Picker("Playback speed", selection: Binding(get: { playback.player.speed }, set: { playback.setSpeed($0) })) {
                    ForEach(Array(Set(TabPlayer.speeds + [playback.player.speed])).sorted(), id: \.self) { speed in
                        Text("\(Int((Double(playback.baseBPM) * speed).rounded())) BPM · \(speed.formatted())×").tag(speed)
                    }
                }
                Button("Set BPM…") {
                    enteredBPM = String(Int((Double(playback.baseBPM) * playback.player.speed).rounded()))
                    editingBPM = true
                }
            }
        }
        Picker("Guitar tone", selection: Binding(get: { playback.tone }, set: { playback.setTone($0) })) {
            ForEach(GuitarTone.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu)
    }
}
