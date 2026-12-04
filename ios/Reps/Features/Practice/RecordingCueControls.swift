import SwiftUI

struct RecordingCueControls: View {
    let song: Song
    @Environment(PracticePlayback.self) private var playback
    @State private var editing = false

    var body: some View {
        if MusicPlayer.shared.canPlay(song), let score = playback.player.score {
            @Bindable var controls = playback
            VStack(alignment: .leading) {
                HStack {
                    if playback.recordingRun != nil {
                        Text(playback.recordingReady ? "Following Spotify" : "Starting Spotify…")
                            .repsText(.caption).foregroundStyle(Theme.muted)
                    } else if playback.recordingCue != nil {
                        Button("Play with Spotify", systemImage: "play.circle") { playback.playRecording() }
                            .disabled(playback.isPlaying)
                        Spacer()
                        Button("Edit timing", systemImage: "slider.horizontal.3") { editing = true }
                            .labelStyle(.iconOnly)
                            .disabled(playback.isPlaying)
                    } else {
                        Button("Set Spotify timing", systemImage: "timer") { editing = true }
                            .disabled(playback.isPlaying)
                    }
                }
                .buttonStyle(.repsPlain)
                if playback.recordingRun != nil {
                    Toggle("Hear tab guitar", isOn: $controls.playsRecordingGuide)
                        .repsText(.caption)
                }
                if let capo = playback.recordingCue?.capo, capo != song.capo {
                    Text("Capo \(capo) for this recording").repsText(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(isPresented: $editing) {
                RecordingCueEditor(song: song, bars: score.bars.count, existing: playback.recordingCue)
            }
        }
    }
}

private struct RecordingCueEditor: View {
    let song: Song
    let bars: Int
    let existing: SectionRecordingCue?
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var start = ""
    @State private var middle = ""
    @State private var end = ""

    private var section: TabSection? { song.sections[safe: song.currentSectionIndex] }

    private var cue: SectionRecordingCue? {
        guard let track = MusicPlayer.trackID(for: song), let section,
              let first = Double(start), let last = Double(end) else { return nil }
        var marks = [SectionRecordingCue.Mark(bar: 0, seconds: first)]
        if !middle.isEmpty {
            guard let time = Double(middle) else { return nil }
            marks.append(.init(bar: Double(bars) / 2, seconds: time))
        }
        marks.append(.init(bar: Double(bars), seconds: last))
        let digest = SectionRecordingCue.digest(section)
        let result = SectionRecordingCue(trackID: track, sectionIndex: song.currentSectionIndex, sectionDigest: digest, marks: marks, capo: existing?.capo ?? song.capo)
        let music = MusicPlayer.shared
        guard result.matches(track: track, section: song.currentSectionIndex, digest: digest, bars: bars),
              !music.isCurrent(song) || music.duration == 0 || last <= music.duration else { return nil }
        return result
    }

    var body: some View {
        let music = MusicPlayer.shared
        NavigationStack {
            Form {
                Section(section?.name ?? song.title) {
                    Text("Enter recording times in seconds, or listen and tap Mark at each point.")
                    Button(music.isCurrent(song) && music.isPlaying ? "Pause recording" : "Listen on Spotify") {
                        if music.connection == .disconnected { music.connect(for: song) }
                        else { music.toggle(for: song) }
                    }
                    .disabled(music.connection == .connecting)
                    if music.connection == .connected && music.isCurrent(song) { SongTransport() }
                    if music.failed { Text("Spotify couldn’t play this recording. Open Spotify and try again.") }
                }
                Section("Section timing") {
                    marker("Start of bar 1", value: $start)
                    let halfway = bars / 2 + 1
                    marker(bars.isMultiple(of: 2) ? "Start of bar \(halfway) (optional)" : "Halfway through bar \(halfway) (optional)", value: $middle)
                    marker("End of bar \(bars)", value: $end)
                }
            }
            .navigationTitle("Spotify timing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let cue else { return }
                        store.updateSong(song.id) { stored in
                            guard stored.sections.indices.contains(song.currentSectionIndex),
                                  stored.sections[song.currentSectionIndex].text == section?.text else { return }
                            stored.sections[song.currentSectionIndex].recordingCue = cue
                        }
                        dismiss()
                    }.disabled(cue == nil)
                }
            }
            .onAppear {
                if let marks = existing?.marks, let first = marks.first, let last = marks.last {
                    start = String(first.seconds)
                    end = String(last.seconds)
                    if let mid = marks.first(where: { $0.bar == Double(bars) / 2 }) { middle = String(mid.seconds) }
                }
            }
        }
    }

    private func marker(_ label: String, value: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("Seconds", text: value)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label)
            Button("Mark") {
                value.wrappedValue = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), MusicPlayer.shared.currentPosition)
            }
            .accessibilityLabel("Mark " + label)
            .buttonStyle(.borderless)
            .disabled(!MusicPlayer.shared.isCurrent(song) || MusicPlayer.shared.connection != .connected)
        }
    }
}
