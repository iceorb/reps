import SwiftUI

/// What the log sheet did, so the journal can confirm it or offer an undo.
enum LogPracticeOutcome {
    case saved(PracticeSession)
    case deleted(PracticeSession)
}

/// Log a past session, or edit / delete an existing one (web `sessionForm`).
struct LogPracticeSheet: View {
    var day: LocalDay?
    var existing: PracticeSession?
    var onFinish: ((LogPracticeOutcome) -> Void)?

    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var date: Date
    @State private var minutes: Int
    /// Exact length of the session being edited, kept until the duration is changed.
    @State private var seconds: Int
    @State private var choice: SessionChoice
    @State private var exercise = ""
    @State private var error: String?
    @FocusState private var exerciseFocused: Bool

    static let minutesRange = 1...1440
    static let quickMinutes = [15, 30, 45, 60]
    static let exerciseLimit = 160

    init(day: LocalDay? = nil, existing: PracticeSession? = nil, onFinish: ((LogPracticeOutcome) -> Void)? = nil) {
        self.day = day
        self.existing = existing
        self.onFinish = onFinish
        let today = LocalDay(Date())
        let start = day ?? existing.map { LocalDay($0.endedAt) } ?? today
        _date = State(initialValue: min(start, today).date())
        let length = existing?.seconds ?? 30 * 60
        _seconds = State(initialValue: length)
        _minutes = State(initialValue: min(Self.minutesRange.upperBound, max(Self.minutesRange.lowerBound, Int((Double(length) / 60).rounded()))))
        if let existing, existing.songId.hasPrefix(FreePractice.customExercisePrefix) {
            _choice = State(initialValue: .custom)
            _exercise = State(initialValue: existing.songTitle)
        } else {
            _choice = State(initialValue: existing.map { .id($0.songId) } ?? .id(FreePractice.id))
        }
    }

    var body: some View {
        SheetScaffold(title: existing == nil ? "Log practice" : "Edit session", detents: [.large]) {
            dateField
            durationField
            songField
        } footer: {
            footer
        }
        .onChange(of: minutes) { _, value in
            seconds = value * 60
            clearError()
        }
        .onChange(of: choice) { clearError() }
        #if DEBUG
        .task {
            guard DebugLaunch.flag("RepsLogAutoSave") else { return }
            try? await Task.sleep(for: .seconds(1))
            minutes = 45
            try? await Task.sleep(for: .seconds(1))
            save()
        }
        #endif
    }

    // MARK: Fields

    private var dateField: some View {
        Card {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            layout {
                Label { Text("Practice date").repsText(.title) } icon: { RepsIconView(.sessions) }
                    .foregroundStyle(Theme.inkBright)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Spacing.s) }
                DatePicker("Practice date", selection: $date, in: ...Date(), displayedComponents: .date)
                    .labelsHidden()
                    .tint(Theme.muted)
                    .onChange(of: date) {
                        Haptics.shared.select()
                        clearError()
                    }
            }
            .frame(minHeight: Theme.Size.minTouch)
        }
    }

    private var durationField: some View {
        Card {
            SectionHeader(title: "Duration", icon: .clock)
            VStack(spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text("\(seconds / 60)")
                        .repsText(.numeralHero)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(seconds / 60)))
                    Text("min").repsText(.label).foregroundStyle(Theme.muted)
                    if seconds % 60 != 0 {
                        Text("\(seconds % 60) sec").repsText(.label).foregroundStyle(Theme.muted).transition(.opacity)
                    }
                }
                .animation(Theme.Motion.reduced(.snappy(duration: 0.22), reduce: reduceMotion), value: seconds)
                .accessibilityHidden(true)
                Text(seconds >= 3600 ? PracticeStats.formatDuration(seconds) : " ")
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
                MinuteDial(value: $minutes, range: Self.minutesRange, labelEvery: 10, accessibilityTitle: "Duration")
                    .padding(.horizontal, -Theme.Spacing.cardPadding.leading)
            }
            .frame(maxWidth: .infinity)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) { quickChips(suffix: " min") }
                HStack(spacing: Theme.Spacing.s) { quickChips(suffix: "") }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                    quickChips(suffix: "")
                }
            }
        }
    }

    private func quickChips(suffix: String) -> some View {
        ForEach(Self.quickMinutes, id: \.self) { value in
            Chip(title: "\(value)\(suffix)", isSelected: seconds == value * 60) {
                minutes = value
                seconds = value * 60
            }
            .fixedSize()
            .frame(maxWidth: .infinity)
            .accessibilityLabel("\(value) minutes")
        }
    }

    private var songField: some View {
        Card {
            SectionHeader(title: "Song or exercise", icon: .music)
            SessionChoiceStrip(choices: choices, selection: $choice)
                .padding(.horizontal, -Theme.Spacing.cardPadding.leading)
            if choice == .custom {
                TextField("e.g. Barre chord changes", text: $exercise)
                    .focused($exerciseFocused)
                    .submitLabel(.done)
                    .fieldChrome(focused: exerciseFocused)
                    .accessibilityLabel("Exercise name")
                    .onChange(of: exercise) { _, value in
                        if value.count > Self.exerciseLimit { exercise = String(value.prefix(Self.exerciseLimit)) }
                        clearError()
                    }
                    .transition(.opacity.combined(with: .offset(y: -Theme.Spacing.s)))
            }
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: choice == .custom)
        .onChange(of: choice) { _, value in exerciseFocused = value == .custom }
    }

    private var footer: some View {
        VStack(spacing: Theme.Spacing.s) {
            FormError(message: error)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            layout {
                if existing != nil {
                    Button("Delete session") { delete() }
                        .buttonStyle(.repsBare)
                        .repsText(.button)
                        .foregroundStyle(Theme.danger)
                        .frame(minHeight: Theme.Size.minTouch)
                        .contentShape(Rectangle())
                }
                Button { save() } label: {
                    Text("Save session").frame(maxWidth: .infinity)
                }
                .buttonStyle(.reps(.primary, haptic: .none))
            }
        }
        .animation(Theme.Motion.fade, value: error)
    }

    // MARK: Choices

    /// Free practice, the library, the session's own entry if it is no longer either, then a custom exercise.
    private var choices: [SessionChoiceItem] {
        var items = [SessionChoiceItem(choice: .id(FreePractice.id), title: FreePractice.title, subtitle: "No song", song: nil)]
        items += store.songs.map { SessionChoiceItem(choice: .id($0.id), title: $0.title, subtitle: $0.artistLine, song: $0) }
        if let existing, !existing.songId.hasPrefix(FreePractice.customExercisePrefix), !items.contains(where: { $0.choice == .id(existing.songId) }) {
            items.insert(SessionChoiceItem(choice: .id(existing.songId), title: existing.songTitle, subtitle: "From this session", song: nil), at: 1)
        }
        items.append(SessionChoiceItem(choice: .custom, title: "Other exercise…", subtitle: "Name your own", song: nil))
        return items
    }

    // MARK: Actions

    private func clearError() {
        if error != nil { error = nil }
    }

    private func fail(_ message: String) {
        error = message
        Haptics.shared.error()
    }

    /// The web's save rules: 1 second to 24 hours, not in the future, a named exercise.
    private func save() {
        let now = Date()
        let today = LocalDay(now)
        let picked = LocalDay(date)
        guard seconds >= 1, seconds <= 86_400 else { return fail("Enter a duration between 1 minute and 24 hours.") }
        guard picked <= today else { return fail("Choose today or an earlier date.") }
        let title: String
        let songID: String
        switch choice {
        case .custom:
            title = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                exerciseFocused = true
                return fail("Enter a name for this exercise.")
            }
            songID = FreePractice.customExercisePrefix + title.lowercased()
        case .id(let id):
            guard let item = choices.first(where: { $0.choice == choice }) else { return fail("Could not save this session. Try again.") }
            title = item.title
            songID = id
        }
        let dateChanged = existing.map { LocalDay($0.endedAt) != picked } ?? true
        let end = dateChanged ? (picked == today ? now : picked.date()) : (existing?.endedAt ?? now)
        let keepsStart = existing.map { !dateChanged && $0.seconds == seconds } ?? false
        let session = PracticeSession(
            id: existing?.id ?? UUID().uuidString.lowercased(), songId: songID, songTitle: title,
            startedAt: keepsStart ? (existing?.startedAt ?? end) : end.addingTimeInterval(TimeInterval(-seconds)),
            endedAt: end, seconds: seconds, updatedAt: now,
            source: existing.map { $0.source ?? .timer } ?? .manual, drill: songID == existing?.songId ? existing?.drill : nil)
        Haptics.shared.sessionLogged()
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { store.recordSession(session, now: now) }
        dismiss()
        onFinish?(.saved(session))
    }

    private func delete() {
        guard let existing else { return }
        Haptics.shared.warning()
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { store.deleteSession(id: existing.id) }
        dismiss()
        onFinish?(.deleted(existing))
    }
}

// MARK: - Song or exercise

enum SessionChoice: Hashable {
    case id(String)
    case custom
}

struct SessionChoiceItem: Identifiable {
    var choice: SessionChoice
    var title: String
    var subtitle: String
    var song: Song?
    var id: SessionChoice { choice }
}

/// The shelf's cover strip, used to assign a session to a song or exercise.
struct SessionChoiceStrip: View {
    let choices: [SessionChoiceItem]
    @Binding var selection: SessionChoice

    @State private var query = ""
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let searchThreshold = 8
    private static let tileTextWidth: CGFloat = 150

    private var matching: [SessionChoiceItem] {
        let phrase = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !phrase.isEmpty else { return choices }
        return choices.filter { $0.song == nil || ($0.title + " " + $0.subtitle).lowercased().contains(phrase) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if choices.count > Self.searchThreshold {
                HStack(spacing: Theme.Spacing.s) {
                    RepsIconView(.search, size: 17).foregroundStyle(Theme.muted)
                    TextField("Search", text: $query)
                        .focused($searching)
                        .submitLabel(.search)
                        .accessibilityLabel("Search songs or artists")
                }
                .fieldChrome(focused: searching, minHeight: Theme.Size.minTouch)
                .padding(.horizontal, Theme.Spacing.cardPadding.leading)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(matching) { item in tile(item).id(item.choice) }
                    }
                    .padding(.horizontal, Theme.Spacing.cardPadding.leading)
                    .padding(.vertical, Theme.Spacing.xxs)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
                .onChange(of: selection) { _, value in
                    withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { proxy.scrollTo(value, anchor: .center) }
                }
            }
        }
    }

    private func tile(_ item: SessionChoiceItem) -> some View {
        let isSelected = item.choice == selection
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        return Button { selection = item.choice } label: {
            HStack(spacing: Theme.Spacing.s + 2) {
                if item.choice == .custom {
                    RepsIconView(.edit, size: Theme.Size.icon)
                        .foregroundStyle(Theme.muted)
                        .frame(width: Theme.Size.coverSmall, height: Theme.Size.coverSmall)
                } else {
                    CoverArt(song: item.song, size: Theme.Size.coverSmall)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(item.title).repsText(.callout).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(item.subtitle).repsText(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .frame(maxWidth: Self.tileTextWidth, alignment: .leading)
            }
            .padding(Theme.Spacing.s)
            .background(isSelected ? Theme.panelRaised : Theme.body, in: shape)
            .overlay(shape.strokeBorder(isSelected ? Theme.borderBright : Theme.border,
                                        lineWidth: isSelected ? Theme.Stroke.focus : Theme.Stroke.hairline))
            .animation(Theme.Motion.fade, value: isSelected)
        }
        .buttonStyle(.reps(.bare, haptic: .select))
        .accessibilityLabel(item.song == nil ? item.title : "\(item.title), \(item.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
