import SwiftUI

struct RecordingCueEditor: View {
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
        let endBar = existing?.marks.last?.bar ?? Double(bars)
        let midpoint = Double(bars) / 2
        var marks = (existing?.marks ?? []).filter { $0.bar > 0 && $0.bar < endBar && $0.bar != midpoint }
        marks.insert(.init(bar: 0, seconds: first), at: 0)
        if !middle.isEmpty {
            guard midpoint < endBar, let time = Double(middle) else { return nil }
            marks.append(.init(bar: midpoint, seconds: time))
            marks.sort { $0.bar < $1.bar }
        }
        marks.append(.init(bar: endBar, seconds: last))
        let digest = SectionRecordingCue.digest(section)
        let result = SectionRecordingCue(trackID: track, sectionIndex: song.currentSectionIndex, sectionDigest: digest, marks: marks, capo: existing?.capo ?? song.capo, chartBars: existing?.chartBars)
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
                    marker(existing?.chartBars == nil ? "End of bar \(bars)" : "End of recorded passage", value: $end)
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
