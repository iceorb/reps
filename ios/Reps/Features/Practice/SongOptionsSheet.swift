import SwiftUI

/// Song menu (web `showOptions` / `editSong`): rename, tuning, capo 0–18, tempo 30–300,
/// time signature, pin, choose another song and remove. Edits save on their own after a
/// short pause, like the notes card.
struct SongOptionsSheet: View {
    let song: Song
    @Environment(LibraryStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var draft = SongDraft()
    @State private var loaded = false
    @State private var confirmingDelete = false
    @State private var detent = PresentationDetent.large
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case title, artist, tuning
    }

    private var current: Song { store.song(id: song.id) ?? song }

    var body: some View {
        SheetScaffold(title: "Song details") {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                OptionField(label: "Title") {
                    TextField("Song title", text: $draft.title)
                        .focused($focus, equals: .title)
                        .submitLabel(.next)
                        .onSubmit { focus = .artist }
                }
                OptionField(label: "Artist") {
                    TextField("Personal tab", text: $draft.artist)
                        .focused($focus, equals: .artist)
                        .submitLabel(.next)
                        .onSubmit { focus = .tuning }
                }
                OptionField(label: "Tuning", note: GuitarTuning.playable(draft.tuning) != nil ? nil : "Playback and chord diagrams support standard and open C tuning.") {
                    TextField(Song.defaultTuning, text: $draft.tuning)
                        .focused($focus, equals: .tuning)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
                ValueStepper(label: "Capo fret", value: $draft.capo, range: Song.capoRange,
                             caption: draft.capo == 0 ? "No capo" : "Fret \(draft.capo)")
                TempoControl(bpm: $draft.bpm)
                MeterPicker(meter: $draft.meter)
                let catalog = ArrangementRatings.catalog
                ratingPicker("Difficulty", selection: $draft.difficulty, choices: catalog.difficulties,
                             suggested: catalog.songs[song.id]?.difficulty, empty: "Unrated")
                ratingPicker("Playing style", selection: $draft.playingStyle, choices: catalog.playingStyles,
                             suggested: catalog.songs[song.id]?.playingStyle, empty: "Unspecified")
            }
            .onChange(of: draft.title) { _, value in if value.count > SongDraft.maxLength { draft.title = String(value.prefix(SongDraft.maxLength)) } }
            .onChange(of: draft.artist) { _, value in if value.count > SongDraft.maxLength { draft.artist = String(value.prefix(SongDraft.maxLength)) } }
            .onChange(of: draft.tuning) { _, value in if value.count > SongDraft.maxTuningLength { draft.tuning = String(value.prefix(SongDraft.maxTuningLength)) } }

            PracticeRule()

            VStack(spacing: Theme.Spacing.s + 2) {
                OptionRow(title: current.isPinned ? "Unpin song" : "Pin song", icon: .pin, haptic: .toggle,
                          trailing: current.isPinned ? "Pinned" : nil) {
                    store.togglePin(song.id)
                }
                OptionRow(title: "Choose another song", icon: .library) {
                    save()
                    dismiss()
                    router.showShelf(songID: song.id)
                }
                OptionRow(title: "Remove song", icon: .trash, isDestructive: true) {
                    Haptics.shared.warning()
                    confirmingDelete = true
                }
            }

            Text("Changes save automatically.")
                .repsText(.caption)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .onAppear {
            guard !loaded else { return }
            draft = SongDraft(current)
            loaded = true
        }
        .task(id: draft) {
            guard loaded else { return }
            try? await Task.sleep(for: PracticeMetrics.Notes.saveDelay)
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear { save() }
        .confirmationDialog("Remove song?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Remove song", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove \(current.title) and its notes from this device? Your practice log will keep its session history.")
        }
    }

    /// Writes whatever changed and is valid; an empty title or tuning keeps the saved one.
    private func save() {
        guard loaded, let saved = store.song(id: song.id) else { return }
        let edited = draft.applied(to: saved)
        guard edited != saved else { return }
        store.updateSong(song.id) { $0 = edited }
        if edited.bpm != saved.bpm { store.prefs.tempos[song.id] = edited.bpm }
    }

    private func remove() {
        loaded = false
        store.deleteSong(id: song.id)
        if router.selectedSongID == song.id { router.selectedSongID = store.songs.first?.id }
        dismiss()
    }

    private func ratingPicker(_ title: String, selection: Binding<String?>, choices: [String],
                              suggested: String?, empty: String) -> some View {
        let extra = selection.wrappedValue.flatMap { choices.contains($0) ? nil : $0 }
        return OptionField(label: title) {
            Picker(title, selection: selection) {
                Text(suggested.map { "Suggested · " + $0 } ?? empty).tag(String?.none)
                ForEach(choices + [extra].compactMap { $0 }, id: \.self) { choice in
                    Text(choice).tag(Optional(choice))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The editable fields of a song while the sheet is open.
struct SongDraft: Equatable {
    static let maxLength = 180
    static let maxTuningLength = 60

    var title = ""
    var artist = ""
    var tuning = Song.defaultTuning
    var capo = 0
    var bpm = Song.defaultBPM
    var meter = Song.defaultMeter
    var difficulty: String?
    var playingStyle: String?

    init() {}

    init(_ song: Song) {
        title = song.title
        artist = song.artist ?? ""
        tuning = song.tuning
        capo = min(Song.capoRange.upperBound, max(Song.capoRange.lowerBound, song.capo))
        bpm = min(Song.bpmRange.upperBound, max(Song.bpmRange.lowerBound, song.bpm))
        meter = song.meter
        difficulty = song.difficulty
        playingStyle = song.playingStyle
    }

    func applied(to song: Song) -> Song {
        var edited = song
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { edited.title = name }
        let by = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if by != (song.artist ?? "") { edited.artist = by.isEmpty ? nil : by }
        let strings = tuning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !strings.isEmpty { edited.tuning = strings }
        if SongDraft(song).capo != capo { edited.capo = capo }
        if SongDraft(song).bpm != bpm { edited.bpm = bpm }
        edited.meter = meter
        edited.difficulty = difficulty
        edited.playingStyle = playingStyle
        return edited
    }
}

/// Label above a bordered text input (web `.action-dialog label`).
private struct OptionField<Content: View>: View {
    let label: String
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s - 1) {
            Text(label).repsText(.callout).foregroundStyle(Theme.ink)
            content
                .repsText(.body)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Theme.Spacing.m - 2)
                .frame(minHeight: Theme.Size.minTouch)
                .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.control - 1, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control - 1, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
            if let note {
                Text(note)
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: note)
    }
}

/// Minus / rolling value / plus. Buttons act on touch-down and repeat while held.
private struct ValueStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var caption: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(label).repsText(.callout).foregroundStyle(Theme.ink)
                if let caption {
                    Text(caption).repsText(.caption).foregroundStyle(Theme.muted)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: caption)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            HoldStepper(icon: .minus, label: "Decrease \(label.lowercased())", step: { nudge(-1) })
                .disabled(value <= range.lowerBound)
            Text("\(value)")
                .repsText(.numeral)
                .foregroundStyle(Theme.inkBright)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: value)
                .frame(minWidth: Theme.Size.minTouch)
            HoldStepper(icon: .plus, label: "Increase \(label.lowercased())", step: { nudge(1) })
                .disabled(value >= range.upperBound)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(caption ?? "\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(1)
            case .decrement: nudge(-1)
            @unknown default: break
            }
        }
    }

    /// False at a limit, which ends a held run.
    @discardableResult
    private func nudge(_ delta: Int) -> Bool {
        let next = min(range.upperBound, max(range.lowerBound, value + delta))
        guard next != value else { return false }
        value = next
        let atLimit = next == range.lowerBound || next == range.upperBound
        Haptics.shared.stepTick(intensity: atLimit ? 0.9 : 0.45)
        return !atLimit
    }
}

/// Tempo: fine steps on the buttons, broad strokes on the slider, a tick every 5 BPM.
private struct TempoControl: View {
    @Binding var bpm: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ValueStepper(label: "Tempo (BPM)", value: $bpm, range: Song.bpmRange)
            Slider(value: Binding(get: { Double(bpm) }, set: { value in
                let next = Int(value.rounded())
                guard next != bpm else { return }
                if next / 5 != bpm / 5 { Haptics.shared.stepTick(intensity: next % 20 == 0 ? 0.6 : 0.25) }
                bpm = next
            }), in: Double(Song.bpmRange.lowerBound)...Double(Song.bpmRange.upperBound))
                .tint(Theme.inkBright)
                .accessibilityHidden(true)
        }
    }
}

/// Time signature from `Song.meters`: equal segments with a highlight that slides between them.
private struct MeterPicker: View {
    @Binding var meter: String
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.s - 1) {
            Text("Time signature").repsText(.callout).foregroundStyle(Theme.ink)
            HStack(spacing: Theme.Spacing.xxs) {
                ForEach(Song.meters, id: \.self) { option in
                    let isSelected = option == meter
                    Button {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : Theme.Motion.reflow) { meter = option }
                    } label: {
                        Text(option)
                            .repsText(.numeral)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(isSelected ? Theme.inkBright : Theme.muted)
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.buttonHeight)
                            .background {
                                if isSelected {
                                    inner.fill(Theme.track)
                                        .overlay(inner.strokeBorder(Theme.borderStrong, lineWidth: Theme.Stroke.hairline))
                                        .matchedGeometryEffect(id: "meter", in: highlight)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.reps(.bare, haptic: .select))
                    .accessibilityLabel(option.replacingOccurrences(of: "/", with: " "))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(Theme.Spacing.xxs + 1)
            .background(Theme.body, in: outer)
            .overlay(outer.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Time signature")
    }
}

/// A full-width action row (web `.dialog-stack > button`).
private struct OptionRow: View {
    let title: String
    let icon: RepsIcon
    var haptic: PressHaptic = .tap
    var trailing: String?
    var isDestructive = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m - 1) {
                RepsIconView(icon).foregroundStyle(isDestructive ? Theme.danger : Theme.inkBright)
                Text(title)
                    .foregroundStyle(isDestructive ? Theme.danger : Theme.ink)
                    .contentTransition(.opacity)
                Spacer()
                if let trailing {
                    HStack(spacing: Theme.Spacing.xs) {
                        RepsIconView(.check, size: Theme.Size.iconSmall)
                        Text(trailing).repsText(.caption)
                    }
                    .foregroundStyle(Theme.muted)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch)
            .animation(Theme.Motion.pressUp, value: trailing)
            .animation(.easeInOut(duration: 0.2), value: title)
        }
        .buttonStyle(.reps(.plain, haptic: haptic))
    }
}
