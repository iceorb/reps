import SwiftUI

/// Per-song practice notes, saved as you type (web `.notes-card`). The disk write waits for a
/// short pause in typing; anything pending is written when the card goes away.
struct NotesCard: View {
    let song: Song
    /// Scrolls this card clear of the keyboard; the screen that owns the scroll view supplies it.
    var reveal: () -> Void = {}
    @Environment(LibraryStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var text = ""
    @State private var status = Status.idle
    @State private var showsAnnotations = false
    @State private var pending: Task<Void, Never>?
    @FocusState private var isEditing: Bool
    @State private var editingSince = Date.distantFuture

    private enum Status: String {
        case idle = ""
        case saving = "Saving…"
        case saved = "Saved"
        case failed = "Save failed"
    }

    var body: some View {
        Card {
            SectionHeader(title: "Practice notes", icon: .note) {
                Text(status.rawValue)
                    .repsText(.caption)
                    .foregroundStyle(status == .failed ? Theme.danger : Theme.muted)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.35), value: status)
                    .accessibilityHidden(status == .idle)
            }
            TextField("What do you want to work on next?", text: $text, axis: .vertical)
                .repsText(.callout)
                .foregroundStyle(Theme.ink)
                .lineLimit(2...12)
                .lineSpacing(Theme.Spacing.xs)
                .focused($isEditing)
                .frame(maxWidth: .infinity, minHeight: PracticeMetrics.Notes.minHeight, alignment: .topLeading)
                .accessibilityLabel("Notes for the current song")
            if let notes = song.annotations, !notes.isEmpty {
                Button {
                    showsAnnotations = true
                } label: {
                    Label("View tab notes (\(notes.count))", systemImage: "text.bubble")
                        .frame(minHeight: Theme.Size.minTouch)
                }
                .buttonStyle(.repsPlain)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { isEditing = true }
        .onAppear {
            text = song.notes ?? ""
            status = text.isEmpty ? .idle : .saved
        }
        .sheet(isPresented: $showsAnnotations) { SongAnnotationsSheet(songID: song.id) }
        .onChange(of: text) { _, value in schedule(value) }
        .onChange(of: song.notes) { _, saved in
            // A restore or another window changed the notes underneath an idle field.
            guard pending == nil, !isEditing, (saved ?? "") != text else { return }
            text = saved ?? ""
            status = text.isEmpty ? .idle : .saved
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { flush() }
        }
        .onDisappear { flush() }
        .onChange(of: isEditing) { _, editing in editingSince = editing ? Date() : .distantFuture }
        // The system reveals the field when it takes focus, but not when the keyboard goes away
        // and comes back mid-edit (a hardware keyboard key, a keyboard switch), which leaves
        // the notes under it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            if isEditing, Date().timeIntervalSince(editingSince) > 1 { reveal() }
        }
    }

    private func schedule(_ value: String) {
        guard value != (store.song(id: song.id)?.notes ?? "") else { return }
        status = .saving
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: PracticeMetrics.Notes.saveDelay)
            guard !Task.isCancelled else { return }
            write(value)
        }
    }

    private func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        write(text)
    }

    private func write(_ value: String) {
        pending = nil
        let saved = store.updateSong(song.id) { $0.notes = value }
        status = saved != nil && store.saveError == nil ? .saved : .failed
    }
}
