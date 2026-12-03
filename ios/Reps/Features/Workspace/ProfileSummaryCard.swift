import SwiftUI

/// The top of the Profile tab: streak, today's goal ring, totals for a chosen period and the most practiced song.
struct ProfileSummaryCard: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var onEditGoal: () -> Void
    @State private var range = SummaryRange.all

    /// Grows with the type so "of 45 min" still fits inside it at accessibility sizes.
    @ScaledMetric(relativeTo: .caption) private var ringScale: CGFloat = 1
    private var ringSize: CGFloat { min(150, 92 * max(1, ringScale)) }
    private static let ringWidth: CGFloat = 6

    var body: some View {
        let sessions = PracticeStats.valid(store.sessions)
        let streak = PracticeStats.streak(sessions)
        let all = PracticeStats.summary(sessions, range: range)
        let top = PracticeStats.ranking(sessions).first
        Card {
            HStack(spacing: Theme.Spacing.m) {
                Text(since(sessions))
                    .repsText(.eyebrow)
                    .foregroundStyle(Theme.muted)
                Spacer(minLength: Theme.Spacing.s)
                Menu {
                    Picker("Totals period", selection: $range) {
                        ForEach(SummaryRange.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    MenuPill(title: range.title)
                }
                .accessibilityLabel("Totals period")
                .accessibilityValue(range.title)
            }
            HStack(alignment: .center, spacing: Theme.Spacing.l) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(streak)")
                        .repsText(.numeralHero)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(streak)))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(streak == 1 ? "Day streak" : "Days streak")
                        .repsText(.label)
                        .foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Current streak")
                .accessibilityValue("\(streak) days")
                Spacer(minLength: Theme.Spacing.s)
                goalRing
            }
            Divider().overlay(Theme.border)
            // Side by side while the type is ordinary; a column at accessibility sizes, where
            // three fixed-width stats would push the card past the screen edge.
            let stats = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
            stats {
                stat(PracticeStats.formatDuration(all.seconds / 60 * 60), "Practice time", value: all.seconds)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                stat("\(all.sessions)", "Sessions", value: all.sessions)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                stat("\(all.daysPracticed)", "Days practiced", value: all.daysPracticed)
            }
            if let top {
                Divider().overlay(Theme.border)
                HStack(spacing: Theme.Spacing.m) {
                    CoverArt(song: store.song(id: top.id), size: Theme.Size.coverSmall)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Most practiced").repsText(.caption).foregroundStyle(Theme.muted)
                        Text(top.name).repsText(.bodyStrong).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    Text(PracticeStats.formatDuration(top.seconds))
                        .repsText(.numeral)
                        .foregroundStyle(Theme.inkBright)
                        .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Theme.Motion.reflow, value: store.sessions.count)
        .animation(Theme.Motion.reduced(Theme.Motion.roll, reduce: reduceMotion), value: range)
        .onChange(of: range) { Haptics.shared.select() }
    }

    private var goalRing: some View {
        let progress = store.goalProgress()
        let minutes = store.todaySeconds() / 60
        return Button(action: onEditGoal) {
            ZStack {
                Circle().stroke(Theme.track, lineWidth: Self.ringWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Theme.inkBright, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.15), value: progress)
                VStack(spacing: 0) {
                    Text("\(minutes)")
                        .repsText(.numeral)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(minutes)))
                    Text("of \(store.prefs.dailyGoalMinutes) min")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(Self.ringWidth * 2)
            }
            .frame(width: ringSize, height: ringSize)
        }
        .buttonStyle(.repsBare)
        .accessibilityLabel("Today's goal")
        .accessibilityValue("\(minutes) of \(store.prefs.dailyGoalMinutes) minutes")
        .accessibilityHint("Changes the daily goal")
    }

    private func stat(_ text: String, _ label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text)
                .repsText(.numeral)
                .foregroundStyle(Theme.inkBright)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
            Text(label).repsText(.label).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }

    private func since(_ sessions: [PracticeSession]) -> String {
        guard let first = sessions.map(\.startedAt).min() else { return "Start your first session" }
        return "Practicing since " + first.formatted(.dateTime.month(.wide).year())
    }
}
