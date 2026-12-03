import SwiftUI

/// Bordered "value + chevron" label for the range and period menus (web `.jr-select`).
struct MenuPill: View {
    let title: String

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title)
                .repsText(.caption)
                .contentTransition(.opacity)
            RepsIconView(.chevron, size: Theme.Size.iconSmall)
        }
        .foregroundStyle(Theme.inkBright)
        .padding(.horizontal, Theme.Spacing.s)
        .frame(minHeight: Theme.Size.menuPillHeight)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small + 1, style: .continuous)
            .strokeBorder(Theme.borderStrong, lineWidth: Theme.Stroke.hairline))
        .frame(minHeight: Theme.Size.minTouch)
        .contentShape(Rectangle())
    }
}

/// Text field chrome used by the log and import sheets.
struct FieldChrome: ViewModifier {
    var isFocused: Bool
    var minHeight: CGFloat = Theme.Size.fieldHeight

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        content
            .repsText(.body)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.Spacing.m + 2)
            .frame(minHeight: minHeight)
            .background(Theme.body, in: shape)
            .overlay(shape.strokeBorder(isFocused ? Theme.borderBright : Theme.border,
                                        lineWidth: isFocused ? Theme.Stroke.focus : Theme.Stroke.hairline))
            .animation(Theme.Motion.fade, value: isFocused)
    }
}

extension View {
    func fieldChrome(focused: Bool, minHeight: CGFloat = Theme.Size.fieldHeight) -> some View {
        modifier(FieldChrome(isFocused: focused, minHeight: minHeight))
    }
}

/// Small spaced caption above a form field.
struct FieldLabel: View {
    let title: String
    var note: String?

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(title).repsText(.label).foregroundStyle(Theme.ink)
            if let note { Text(note).repsText(.caption).foregroundStyle(Theme.muted) }
        }
        .accessibilityHidden(true)
    }
}

/// Inline validation message (web `.log-form-error`, `.fr-import-error`).
struct FormError: View {
    let message: String?

    var body: some View {
        if let message {
            Text(message)
                .repsText(.callout)
                .foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity.combined(with: .offset(y: -4)))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

/// Rounded-rectangle outline drawn with dashes, for drop zones.
struct DashedOutline: View {
    var radius: CGFloat = Theme.Radius.card
    var isActive = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(isActive ? Theme.inkBright : Theme.borderStrong,
                          style: StrokeStyle(lineWidth: isActive ? Theme.Stroke.focus : Theme.Stroke.hairline, dash: [5, 4]))
    }
}

#if DEBUG
/// Launch arguments for screenshot runs, e.g. `-RepsDemoSessions 1 -RepsJournalSheet log`.
enum DebugLaunch {
    static func string(_ key: String) -> String? { UserDefaults.standard.string(forKey: key) }
    static func flag(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static func int(_ key: String) -> Int? { string(key).flatMap(Int.init) }

    /// Six weeks of varied sessions, written once into an empty store.
    @MainActor static func seedSessionsIfAsked(_ store: LibraryStore) {
        guard flag("RepsDemoSessions"), store.sessions.isEmpty else { return }
        let songs = store.songs
        let today = LocalDay(Date())
        let pattern: [(offset: Int, minutes: Int, song: Int?)] = [
            (0, 22, 0), (0, 9, nil), (1, 35, 1), (2, 14, 2), (3, 62, 0), (5, 18, nil), (6, 31, 3), (7, 12, 1),
            (9, 44, 0), (10, 8, 4), (12, 75, 2), (13, 20, nil), (14, 27, 0), (16, 15, 1), (19, 50, 3), (20, 11, 0),
            (22, 33, 2), (25, 64, 0), (27, 16, 4), (28, 21, 1), (31, 40, 0), (34, 12, nil), (37, 28, 2), (41, 90, 0),
            (48, 17, 1), (55, 36, 3), (63, 24, 0), (70, 58, 2), (84, 19, 1), (120, 45, 0), (200, 30, 2), (300, 66, 0),
        ]
        for (index, entry) in pattern.enumerated() {
            let day = today.adding(days: -entry.offset)
            let end = entry.offset == 0 ? Date().addingTimeInterval(TimeInterval(-index * 1800 - 60)) : day.date().addingTimeInterval(TimeInterval(index * 600))
            let song = entry.song.flatMap { songs.indices.contains($0) ? songs[$0] : nil }
            let seconds = entry.minutes * 60 + (index % 3 == 0 ? 0 : index * 7 % 60)
            store.recordSession(PracticeSession(
                id: "demo-\(index)", songId: song?.id ?? FreePractice.id, songTitle: song?.title ?? FreePractice.title,
                startedAt: end.addingTimeInterval(TimeInterval(-seconds)), endedAt: end, seconds: seconds,
                updatedAt: end, source: index % 4 == 0 ? .manual : .timer))
        }
    }
}
#endif
