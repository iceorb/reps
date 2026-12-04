import SwiftUI

/// Latest sessions, each with swipe actions, a context menu and an Edit button (web "Recent sessions").
struct RecentSessionsCard: View {
    let sessions: [PracticeSession]
    let songs: [Song]
    var day: LocalDay?
    var liveIDs: Set<String> = []
    var onShowAll: (() -> Void)?
    var onEdit: (PracticeSession) -> Void
    var onDelete: ((PracticeSession) -> Void)?

    static let pageSize = 6
    static let pageStep = 12

    @State private var limit = RecentSessionsCard.pageSize
    /// Rows from this index on arrive one after another ("show more").
    @State private var revealFrom = 0
    @State private var openRow: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let valid = PracticeStats.valid(sessions)
        let songsByID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        Card(padding: EdgeInsets(top: Theme.Spacing.l, leading: 0, bottom: Theme.Spacing.s, trailing: 0)) {
            VStack(spacing: 0) {
                SectionHeader(title: day.map { $0.date().formatted(.dateTime.month(.abbreviated).day()) + " sessions" } ?? "Recent sessions") {
                    if day != nil, let onShowAll {
                        Button("Show all", action: onShowAll).buttonStyle(.repsBare).repsText(.callout)
                    }
                    Text("\(valid.count)")
                        .repsText(.callout)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(valid.count)))
                        .accessibilityLabel("\(valid.count) sessions")
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.bottom, Theme.Spacing.s)
                if valid.isEmpty {
                    Text(day == nil ? "Practice a song or log a session to start your history." : "No sessions logged on this day.")
                        .repsText(.callout)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.bottom, Theme.Spacing.l)
                        .transition(.opacity)
                }
                ForEach(Array(valid.prefix(limit).enumerated()), id: \.element.id) { index, session in
                    VStack(spacing: 0) {
                        Divider().overlay(Theme.border)
                        if liveIDs.contains(session.id) {
                            SessionRow(session: session, song: songsByID[session.songId], onEdit: nil)
                                .accessibilityElement(children: .combine)
                        } else {
                            SwipeRow(id: session.id, openRow: $openRow, actions: actions(for: session)) {
                                SessionRow(session: session, song: songsByID[session.songId]) { onEdit(session) }
                            }
                            .contextMenu { menu(for: session) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(session.songTitle), \(SessionRow.detail(session))")
                            .accessibilityValue(PracticeStats.formatDuration(session.seconds))
                            .accessibilityActions { menu(for: session) }
                        }
                    }
                    .transition(arrival(index))
                }
                if valid.count > limit {
                    Divider().overlay(Theme.border)
                    Button {
                        revealFrom = limit
                        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { limit += Self.pageStep }
                    } label: {
                        Text("Show more sessions")
                            .repsText(.callout)
                            .foregroundStyle(Theme.inkBright)
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
                            .padding(.horizontal, Theme.Spacing.xl)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.repsBare)
                    .transition(.opacity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        #if DEBUG
        .onAppear { if DebugLaunch.flag("RepsRecentExpanded") { limit += Self.pageStep } }
        #endif
    }

    private func arrival(_ index: Int) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let delay = Double(max(0, index - revealFrom)) * Theme.Motion.staggerStep
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: Theme.Spacing.m)).animation(Theme.Motion.land.delay(delay)),
            removal: .opacity)
    }

    private func actions(for session: PracticeSession) -> [SwipeRowAction] {
        var list = [SwipeRowAction(title: "Edit", icon: .edit, isDestructive: false) { onEdit(session) }]
        if let onDelete {
            list.append(SwipeRowAction(title: "Delete", icon: .trash, isDestructive: true) { onDelete(session) })
        }
        return list
    }

    @ViewBuilder
    private func menu(for session: PracticeSession) -> some View {
        Button { onEdit(session) } label: { Label { Text("Edit session") } icon: { RepsIcon.edit.image } }
        if let onDelete {
            Button(role: .destructive) { onDelete(session) } label: { Label { Text("Delete session") } icon: { RepsIcon.trash.image } }
        }
    }
}

/// Cover, title, relative day and duration for one session (web `.bv-session`).
private struct SessionRow: View {
    let session: PracticeSession
    let song: Song?
    var onEdit: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: Theme.Spacing.m - 2) {
            CoverArt(song: song, size: Theme.Size.coverSmall)
            if typeSize.isAccessibilitySize {
                // Large type: the duration and Edit drop under the title instead of squeezing it.
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    names
                    HStack(spacing: Theme.Spacing.s) {
                        duration
                        Spacer(minLength: Theme.Spacing.s)
                        edit
                    }
                }
            } else {
                names
                Spacer(minLength: Theme.Spacing.s)
                duration
                edit
            }
        }
        .padding(.leading, Theme.Spacing.l + 1)
        .padding(.trailing, Theme.Spacing.s)
        .padding(.vertical, typeSize.isAccessibilitySize ? Theme.Spacing.s : 0)
        .frame(minHeight: Theme.Size.rowMinHeight)
        .background(Theme.panel)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(session.songTitle).repsText(.bodyStrong).foregroundStyle(Theme.ink).lineLimit(2)
            Text(Self.detail(session)).repsText(.caption).foregroundStyle(Theme.muted).lineLimit(2)
        }
    }

    private var duration: some View {
        Text(PracticeStats.formatDuration(session.seconds))
            .repsText(.callout)
            .monospacedDigit()
            .foregroundStyle(Theme.ink)
            .fixedSize()
            .contentTransition(.numericText())
    }

    @ViewBuilder private var edit: some View {
        if let onEdit {
            Button("Edit", action: onEdit)
            .buttonStyle(.repsBare)
            .repsText(.caption)
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        } else {
            Text("In progress").repsText(.caption).foregroundStyle(Theme.muted)
        }
    }

    static func detail(_ session: PracticeSession) -> String {
        let calendar = Calendar.current
        let day = calendar.isDateInToday(session.endedAt) ? "Today"
            : calendar.isDateInYesterday(session.endedAt) ? "Yesterday"
            : session.endedAt.formatted(.dateTime.year().month(.abbreviated).day())
        if DailyDrill.isCourse(session.songId), let lesson = session.drill?.section { return day + " · " + lesson }
        if session.drill != nil { return day + " · Daily drill" }
        if session.source == .smart { return day + " · Smart timer" }
        return day + " · " + (session.isManual ? "Logged manually" : session.endedAt.formatted(date: .omitted, time: .shortened))
    }
}

struct SwipeRowAction {
    var title: String
    var icon: RepsIcon
    var isDestructive: Bool
    var perform: () -> Void
}

/// A row that scrolls sideways to uncover its actions. Built on a scroll view so it keeps the
/// system's momentum and never fights the page scroll.
struct SwipeRow<Content: View>: View {
    let id: String
    @Binding var openRow: String?
    let actions: [SwipeRowAction]
    @ViewBuilder var content: Content

    @State private var position = ScrollPosition(edge: .leading)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var actionsWidth: CGFloat { CGFloat(actions.count) * Theme.Size.swipeActionWidth }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                content.containerRelativeFrame(.horizontal)
                HStack(spacing: 0) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { _, action in button(action) }
                }
                .accessibilityHidden(true)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.x > Theme.Size.swipeActionWidth / 2 }) { _, isOpen in
            if isOpen {
                Haptics.shared.stepTick(intensity: 0.6)
                openRow = id
            } else if openRow == id {
                openRow = nil
            }
        }
        .onChange(of: openRow) { _, open in
            if open != id { close() }
        }
    }

    private func button(_ action: SwipeRowAction) -> some View {
        Button {
            close()
            action.perform()
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                RepsIconView(action.icon)
                Text(action.title).repsText(.caption)
            }
            .foregroundStyle(action.isDestructive ? Theme.danger : Theme.inkBright)
            .frame(width: Theme.Size.swipeActionWidth)
            .frame(maxHeight: .infinity)
            .background(Theme.panelRaised)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: Theme.Stroke.hairline) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
    }

    private func close() {
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) { position.scrollTo(edge: .leading) }
    }
}
