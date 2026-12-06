import SwiftUI

/// The Profile tab: how practice is going (summary, heatmap, sessions), then settings, then
/// credits and licenses last.
struct WorkspaceScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(SyncEngine.self) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.containerWidth) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingGoal = false
    @State private var selectedDay: LocalDay?
    @State private var creditsOpen = false
    @State private var license: BundledText?
    @State private var logSheet: LogPracticeRequest?
    @State private var message: String?
    @State private var undo: ActionToast?

    var body: some View {
        ScrollViewReader { reader in
            profile {
                withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) {
                    reader.scrollTo("profile-sync", anchor: .center)
                }
            }
        }
    }

    private func profile(showSync: @escaping () -> Void) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                PageHeader(title: "Your practice") {
                    Button { logSheet = LogPracticeRequest() } label: {
                        Label { Text("Log practice") } icon: { RepsIconView(.plus, size: 15) }
                    }
                    .buttonStyle(.repsPrimary)
                }
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: Theme.Spacing.cardGap) {
                        profileHistory(today: LocalDay(context.date), showSync: showSync)
                    }
                }
                Text("Settings")
                    .repsText(.eyebrow)
                    .foregroundStyle(Theme.muted)
                    .padding(.top, Theme.Spacing.s)
                    .accessibilityAddTraits(.isHeader)
                ColumnsLayout(stacked: width < Theme.Layout.regularMinWidth || typeSize.isAccessibilitySize,
                              ratio: Theme.Layout.secondaryColumnRatio, minSecondary: Theme.Layout.secondaryColumnMin,
                              spacing: Theme.Spacing.cardGap, secondaryIndex: 1) {
                    VStack(spacing: Theme.Spacing.cardGap) {
                        goalCard
                        PracticeReminderCard()
                        SyncSettingsSection().id("profile-sync")
                    }
                    storageCard
                }
                CreditsCard(isOpen: $creditsOpen) { license = $0 }
            }
            .readableContent()
            .padding(.bottom, Theme.Spacing.xxxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.stage)
        .sheet(isPresented: $editingGoal) { DailyGoalSheet() }
        .sheet(item: $license) { LicenseSheet(text: $0) }
        .sheet(item: $logSheet) { request in
            LogPracticeSheet(day: request.day, existing: request.existing) { finished($0) }
        }
        .toast($message)
        .actionToast($undo)
        .onAppear {
            #if DEBUG
            DebugLaunch.seedSessionsIfAsked(store)
            if DebugLaunch.string("RepsWorkspaceState") == "credits" { creditsOpen = true }
            switch DebugLaunch.string("RepsJournalSheet") {
            case "log": logSheet = LogPracticeRequest()
            case "edit": logSheet = store.sessions.first.map { LogPracticeRequest(existing: $0) }
            default: break
            }
            #endif
        }
    }

    @ViewBuilder
    private func profileHistory(today: LocalDay, showSync: @escaping () -> Void) -> some View {
        let sessions = SmartPracticeTimer.shared.history(in: store)
        let validSelection = selectedDay.flatMap { $0 <= today ? $0 : nil }
        let visible = validSelection.map { selected in sessions.filter { LocalDay($0.endedAt) == selected } } ?? sessions
        let columns = width >= 760 && !typeSize.isAccessibilitySize
        ColumnsLayout(stacked: !columns, ratio: 0.45, minSecondary: 320,
                      spacing: Theme.Spacing.cardGap, secondaryIndex: 1) {
            VStack(spacing: Theme.Spacing.cardGap) {
                ProfileSummaryCard(sessions: sessions, selection: $selectedDay, today: today,
                                   goal: store.prefs.dailyGoalMinutes, spacious: columns) { editingGoal = true }
                HeatmapCard(sessions: sessions, picked: $selectedDay) { logSheet = LogPracticeRequest(day: $0) }
            }
            VStack(spacing: Theme.Spacing.cardGap) {
                GuitarPassportCard(sessions: sessions, songs: store.songs, today: today,
                                   syncLabel: sync.historyStatusText, showSync: showSync)
                RecentSessionsCard(sessions: visible, songs: store.songs, day: validSelection,
                                   liveIDs: SmartPracticeTimer.shared.activeSessionIDs,
                                   onShowAll: { selectedDay = nil },
                                   onEdit: { logSheet = LogPracticeRequest(existing: $0) }, onDelete: delete)
            }
        }
    }

    // MARK: Sessions

    private func finished(_ outcome: LogPracticeOutcome) {
        switch outcome {
        case .saved:
            undo = nil
            message = "Practice session saved."
        case .deleted(let session):
            offerUndo(session)
        }
    }

    private func delete(_ session: PracticeSession) {
        Haptics.shared.warning()
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { store.deleteSession(id: session.id) }
        offerUndo(session)
    }

    private func offerUndo(_ session: PracticeSession) {
        message = nil
        undo = ActionToast(message: "Session deleted.", actionTitle: "Undo") {
            Haptics.shared.tap()
            withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { store.recordSession(session) }
        }
    }

    // MARK: Cards

    private var goalCard: some View {
        Button { editingGoal = true } label: {
            Card {
                HStack(spacing: Theme.Spacing.m) {
                    RepsIconView(.target).foregroundStyle(Theme.inkBright)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Daily goal").repsText(.title).foregroundStyle(Theme.inkBright)
                        Text("How long you aim to practice each day.")
                            .repsText(.caption)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    Text("\(store.prefs.dailyGoalMinutes) min")
                        .repsText(.numeral)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(store.prefs.dailyGoalMinutes)))
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .tap))
        .animation(Theme.Motion.reduced(Theme.Motion.roll, reduce: reduceMotion), value: store.prefs.dailyGoalMinutes)
        .accessibilityLabel("Daily goal")
        .accessibilityValue("\(store.prefs.dailyGoalMinutes) minutes")
        .accessibilityHint("Changes the daily goal")
    }

    private var storageCard: some View {
        Card {
            SectionHeader(title: "Storage", icon: .file)
            Text(storageLine)
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
    }

    /// Where the library lives, true with sync on, off, or on with nowhere to reach.
    private var storageLine: String {
        let library = "Your songs, song PDFs, song notes and practice history"
        let local = "The running timer stays on this device."
        guard sync.isEnabled else {
            return "\(library) are kept on this device, along with the running timer and your preferences. Sync is off."
        }
        let folder = sync.folderName.map { "the \($0) folder" } ?? "the Reps folder in iCloud Drive"
        switch sync.status {
        case .unavailable, .error:
            return "\(library) are kept on this device. Sync is on but cannot reach \(folder) right now, so changes wait here until it can. \(local)"
        case .upToDate where !sync.issues.isEmpty:
            return "Some files in \(folder) could not be read. Open sync settings for details. \(local)"
        case .syncing, .off:
            return "\(library) are kept on this device while Reps checks \(folder). \(local)"
        case .upToDate:
            return "\(library) are kept on this device and in \(folder), so every device that syncs there has the same library. \(local)"
        }
    }

}

// MARK: - Credits

/// A license or credit file shipped in the app bundle.
struct BundledText: Identifiable {
    var title: String
    var resource: String
    var id: String { resource }

    var body: String {
        Bundle.main.url(forResource: resource, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "This text is not available."
    }
}

/// Asset credits and licenses, collapsed until asked for (README "Assets").
private struct CreditsCard: View {
    @Binding var isOpen: Bool
    var onShow: (BundledText) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    private static let fonts = [
        BundledText(title: "Barlow Condensed", resource: "barlow-condensed-license"),
        BundledText(title: "Instrument Sans", resource: "instrument-sans-license"),
    ]
    private static let fingerstyle = BundledText(title: "Fingerstyle guitar samples", resource: "guitar-library-license")
    private static let samples = BundledText(title: "Guitar samples", resource: "guitar-samples-credit")

    var body: some View {
        Card {
            Button {
                withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { isOpen.toggle() }
            } label: {
                HStack(spacing: Theme.Spacing.s + 2) {
                    RepsIconView(.note).foregroundStyle(Theme.inkBright)
                    Text("Credits and licenses").repsText(.title).foregroundStyle(Theme.inkBright)
                    Spacer(minLength: Theme.Spacing.s)
                    RepsIconView(.chevron, size: Theme.Size.icon)
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: Theme.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.reps(.bare, haptic: .select))
            .padding(.vertical, -Theme.Spacing.xs - 1)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    group("Typefaces", "Barlow Condensed and Instrument Sans are distributed under the SIL Open Font License.") {
                        ForEach(Self.fonts) { font in link("\(font.title) license") { onShow(font) } }
                    }
                    Divider().overlay(Theme.border)
                    group("Guitar sound", "Recordings used for acoustic, electric and fingerstyle playback.") {
                        link("Acoustic and electric sample credits") { onShow(Self.samples) }
                        link("Fingerstyle sample credits") { onShow(Self.fingerstyle) }
                    }
                    Divider().overlay(Theme.border)
                    group("Cover artwork", "Song covers identify the recordings. The First Position sleeve includes a detail from Carcassi’s guitar method.") {
                        ForEach(Set(Artwork.catalog.values).sorted { $0.album < $1.album }, id: \.assetName) { artwork in
                            link("\(artwork.album) · \(artwork.artist)") { openURL(artwork.url) }
                        }
                    }
                }
                .transition(.opacity.combined(with: .offset(y: -Theme.Spacing.s)))
            }
        }
    }

    private func group<Links: View>(_ title: String, _ text: String, @ViewBuilder links: () -> Links) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).repsText(.label).foregroundStyle(Theme.ink)
            Text(text).repsText(.callout).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            links()
        }
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .repsText(.callout)
                .foregroundStyle(Theme.inkBright)
                .underline()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.iconButton, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
    }
}

private struct LicenseSheet: View {
    let text: BundledText

    var body: some View {
        SheetScaffold(title: text.title, detents: [.large]) {
            Text(text.body)
                .repsText(.caption)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// What the log sheet opens with: a fresh entry, a heatmap day, or an existing session.
struct LogPracticeRequest: Identifiable {
    var day: LocalDay?
    var existing: PracticeSession?
    var id: String { existing?.id ?? day?.key ?? "new" }
}
