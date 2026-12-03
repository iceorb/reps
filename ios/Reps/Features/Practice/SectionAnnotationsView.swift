import SwiftUI

/// The section list stays useful in chord-sheet mode, where there may be no staff to tap.
struct SectionAnnotationsView: View {
    let song: Song
    let sectionIndex: Int
    var inlineBarCount = 0
    @State private var draft: SongAnnotation?

    var body: some View {
        if let name = song.annotationSections[safe: sectionIndex] {
            let notes = (song.annotations ?? []).filter { note in
                note.resolvedSection(in: song) == sectionIndex && !(note.bar.map { $0 > 0 && $0 <= inlineBarCount } ?? false)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                ForEach(notes) { note in
                    AnnotationRow(note: note, includesSection: false) { draft = note }
                }
                Button {
                    draft = SongAnnotation(sectionName: name, sectionIndex: sectionIndex, text: "")
                } label: {
                    Label("Add a note", systemImage: "square.and.pencil")
                        .repsText(.caption)
                        .frame(minHeight: Theme.Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.repsBare)
                .foregroundStyle(Theme.muted)
                .accessibilityLabel("Add a note to " + name)
            }
            .sheet(item: $draft) { AnnotationEditor(song: song, note: $0) }
        }
    }
}

struct AnnotationRow: View {
    let note: SongAnnotation
    let includesSection: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                Image(systemName: "text.bubble").font(.caption).foregroundStyle(Theme.muted)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(includesSection ? note.location : note.bar.map { "Bar \($0)" } ?? "Section note")
                        .repsText(.caption).foregroundStyle(Theme.muted)
                    Text(note.text).repsText(.callout).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Spacing.xs)
                Image(systemName: "pencil").font(.caption).foregroundStyle(Theme.muted)
            }
            .padding(Theme.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
            .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
        .accessibilityLabel(note.location + ". " + note.text)
        .accessibilityHint("Edit this note.")
    }
}

struct SongAnnotationsSheet: View {
    let songID: String
    @Environment(LibraryStore.self) private var store
    @State private var draft: SongAnnotation?

    var body: some View {
        SheetScaffold(title: "Tab notes") {
            if let song = store.song(id: songID) {
                let notes = (song.annotations ?? []).sorted {
                    ($0.resolvedSection(in: song) ?? Int.max, $0.bar ?? 0) <
                        ($1.resolvedSection(in: song) ?? Int.max, $1.bar ?? 0)
                }
                if notes.isEmpty {
                    Text("Add a note beneath a section in the song sheet.")
                        .repsText(.callout).foregroundStyle(Theme.muted)
                }
                ForEach(notes) { note in
                    AnnotationRow(note: note, includesSection: true) { draft = note }
                }
            }
        }
        .sheet(item: $draft) { note in
            if let song = store.song(id: songID) { AnnotationEditor(song: song, note: note) }
        }
    }
}

struct AnnotationEditor: View {
    let songID: String
    let original: SongAnnotation
    let isNew: Bool
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var sectionIndex: Int
    @State private var usesBar: Bool
    @State private var barText: String
    @State private var text: String
    @State private var confirmingDelete = false
    @State private var saveError: String?
    @State private var knownBarCount: Int?

    init(song: Song, note: SongAnnotation) {
        songID = song.id
        original = note
        isNew = song.annotations?.contains(where: { $0.id == note.id }) != true
        _sectionIndex = State(initialValue: note.resolvedSection(in: song) ?? -1)
        _usesBar = State(initialValue: note.bar != nil)
        _barText = State(initialValue: note.bar.map(String.init) ?? "1")
        _text = State(initialValue: note.text)
    }

    private var cleanText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var bar: Int? { usesBar ? Int(barText.trimmingCharacters(in: .whitespaces)) : nil }
    private var song: Song? { store.song(id: songID) }

    private func validBar(count: Int?) -> Bool {
        guard usesBar else { return true }
        guard let bar, bar > 0 else { return false }
        if original.bar == bar, let song, original.resolvedSection(in: song) == sectionIndex { return true }
        return count.map { bar <= $0 } ?? true
    }

    var body: some View {
        let count = knownBarCount
        SheetScaffold(title: isNew ? "Add tab note" : "Edit tab note", detents: [.large]) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Section").repsText(.caption).foregroundStyle(Theme.muted)
                Picker("Section", selection: $sectionIndex) {
                    if sectionIndex == -1 { Text(original.sectionName + " (removed)").tag(-1) }
                    ForEach(Array((song?.annotationSections ?? []).enumerated()), id: \.offset) { index, name in
                        Text(name).tag(index)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.ink)
                Picker("Note location", selection: $usesBar) {
                    Text("Whole section").tag(false)
                    Text("Specific bar").tag(true)
                }
                .pickerStyle(.segmented)
                if usesBar {
                    HStack {
                        Text(count.map { "Bar (1–\($0))" } ?? "Bar number").repsText(.callout)
                        Spacer()
                        TextField("Bar", text: $barText)
                            .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 90)
                            .accessibilityLabel("Bar within section")
                    }
                    if !validBar(count: count) {
                        Text(count.map { "Enter a bar from 1 to \($0)." } ?? "Enter a positive bar number.")
                            .repsText(.caption).foregroundStyle(Theme.danger)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Practice note").repsText(.caption).foregroundStyle(Theme.muted)
                TextField("What do you want to remember here?", text: $text, axis: .vertical)
                    .lineLimit(3...10).repsText(.body)
                    .accessibilityLabel("Practice note")
                    .padding(Theme.Spacing.m)
                    .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            }
            if !isNew {
                Button("Delete note", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(Theme.danger)
                    .frame(minHeight: Theme.Size.minTouch)
            }
            if let saveError { Text(saveError).repsText(.caption).foregroundStyle(Theme.danger) }
        } footer: {
            Button("Save note", action: save)
                .buttonStyle(.repsPrimary)
                .disabled(cleanText.isEmpty || song == nil || !validBar(count: count))
        }
        .onChange(of: song?.sections[safe: sectionIndex]?.text, initial: true) { _, source in
            let bars = source.map { TabReader.score($0).systems.reduce(0) { $0 + $1.barColumns.count + 1 } } ?? 0
            knownBarCount = bars == 0 ? nil : bars
        }
        .confirmationDialog("Delete this tab note?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete note", role: .destructive) {
                finish(store.updateSong(songID) { $0.removeAnnotation(id: original.id) })
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func save() {
        guard let song, !cleanText.isEmpty, validBar(count: knownBarCount) else { return }
        var note = original
        if let name = song.annotationSections[safe: sectionIndex] {
            note.sectionIndex = sectionIndex
            note.sectionName = name
        }
        note.bar = bar
        note.text = cleanText
        finish(store.updateSong(songID) { $0.upsertAnnotation(note) })
    }

    private func finish(_ updated: Song?) {
        if updated != nil && store.saveError == nil { dismiss() }
        else { saveError = store.saveError ?? "This song is no longer in the library." }
    }
}
