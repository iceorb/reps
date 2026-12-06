import SwiftUI

/// The weekly chart and calendar share a selection. Today's goal always follows today.
struct ProfileSummaryCard: View {
    let sessions: [PracticeSession]
    @Binding var selection: LocalDay?
    let today: LocalDay
    let goal: Int
    var spacious = false
    var onEditGoal: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let totals = PracticeStats.dailySeconds(sessions)
        let focus = selection ?? today
        let start = focus.startOfWeek()
        let days = (0..<7).map { start.adding(days: $0) }
        let weekTotal = days.reduce(0) { $0 + (totals[$1] ?? 0) }
        let scale = max(goal * 60, days.compactMap { totals[$0] }.max() ?? 0, 1)
        let todaySeconds = totals[today] ?? 0
        let barHeight: CGFloat = spacious ? 108 : 72
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(start == today.startOfWeek() ? "This week" : "Week of \(start.date().formatted(.dateTime.month(.abbreviated).day()))")
                    .repsText(.eyebrow).foregroundStyle(Theme.muted)
                Spacer()
                if selection != nil {
                    Button("Today") { selection = nil }.buttonStyle(.repsBare).repsText(.caption)
                }
            }
            Text(PracticeStats.formatDuration(weekTotal)).repsText(.numeralLarge)
                .foregroundStyle(Theme.inkBright).accessibilityLabel("Week total, \(PracticeStats.formatDuration(weekTotal))")
            HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                ForEach(days) { day in
                    let seconds = totals[day] ?? 0
                    let selected = day == focus
                    Button {
                        selection = day
                    } label: {
                        VStack(spacing: Theme.Spacing.s) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4).fill(Theme.track.opacity(0.45))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(selected ? Theme.heat[4] : Theme.heat[2])
                                    .frame(height: seconds > 0 ? max(4, barHeight * CGFloat(seconds) / CGFloat(scale)) : 0)
                            }
                            .frame(maxWidth: spacious ? 34 : .infinity)
                            .frame(height: barHeight)
                            Text(day.date(), format: .dateTime.weekday(spacious ? .abbreviated : .narrow)).repsText(.caption)
                                .foregroundStyle(selected ? Theme.inkBright : Theme.muted)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.repsBare)
                    .disabled(day > today)
                    .opacity(day > today ? 0.36 : 1)
                    .accessibilityLabel(day.date().formatted(.dateTime.weekday(.wide).month().day().year()))
                    .accessibilityValue(PracticeStats.formatDuration(seconds))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text("\(focus.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) · \(PracticeStats.formatDuration(totals[focus] ?? 0))")
                .repsText(.callout).foregroundStyle(Theme.ink)
            Divider().overlay(Theme.border)
            Button(action: onEditGoal) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    let stack = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    stack {
                        Text(todaySeconds >= goal * 60 ? "Daily goal reached" : "Today’s goal").repsText(.bodyStrong)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Text("\(PracticeStats.formatDuration(todaySeconds)) of \(goal) min")
                            .repsText(.caption).foregroundStyle(Theme.muted)
                    }
                    ProgressView(value: min(1, Double(todaySeconds) / Double(max(1, goal * 60))))
                        .tint(Theme.inkBright).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.repsBare).accessibilityHint("Changes the daily goal")
        }
    }
}

struct GuitarPassportCard: View {
    let sessions: [PracticeSession]
    let songs: [Song]
    let today: LocalDay
    var syncLabel: String
    var showSync: () -> Void
    @State private var range = SummaryRange.all

    var body: some View {
        let passport = PracticeStats.passport(sessions, through: today)
        Card {
            SectionHeader(title: "Guitar passport", icon: .music)
            let lifetime = PracticeStats.summary(sessions, range: .all, now: today.date())
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Total practice").repsText(.eyebrow).foregroundStyle(Theme.muted)
                Text(PracticeStats.formatDuration(lifetime.seconds)).repsText(.numeralLarge)
                    .foregroundStyle(Theme.inkBright)
            }
            .accessibilityElement(children: .combine)
            Button(action: showSync) {
                Label(syncLabel, systemImage: "arrow.triangle.2.circlepath")
                    .repsText(.caption).foregroundStyle(Theme.muted)
                    .frame(minHeight: 32, alignment: .leading)
            }
            .buttonStyle(.repsBare)
            .accessibilityHint("Opens sync settings")
            Divider().overlay(Theme.border)
            if let first = passport.firstSong {
                HStack(spacing: Theme.Spacing.m) {
                    CoverArt(song: songs.first { $0.id == first.songId }, size: Theme.Size.coverThumb)
                        .clipShape(Circle())
                        .padding(4)
                        .overlay { Circle().stroke(Theme.heat[3], style: StrokeStyle(lineWidth: 1.5, dash: [2, 3])) }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("First song practiced").repsText(.eyebrow).foregroundStyle(Theme.muted)
                        Text(first.songTitle).repsText(.bodyStrong)
                        Text(first.endedAt, format: .dateTime.month(.wide).day().year()).repsText(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .combine)
                Divider().overlay(Theme.border)
            } else {
                Text("Practice a song to add your first entry.").repsText(.callout).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                stamp(passport.songCount, "Songs practiced")
                stamp(passport.dayCount, "Days played")
            }
            DisclosureGroup("Practice totals") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Picker("Totals period", selection: $range) {
                        ForEach(SummaryRange.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    let totals = PracticeStats.summary(sessions, range: range, now: today.date())
                    Text("\(PracticeStats.formatDuration(totals.seconds)) · \(totals.sessions) \(totals.sessions == 1 ? "session" : "sessions")")
                        .repsText(.bodyStrong)
                    let streak = PracticeStats.streak(sessions, now: today.date())
                    Text("Current streak · \(streak) \(streak == 1 ? "day" : "days")")
                        .repsText(.caption).foregroundStyle(Theme.muted)
                    if let top = PracticeStats.ranking(sessions).first {
                        Text("Most practiced overall · \(top.name)").repsText(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.top, Theme.Spacing.s)
            }
            .repsText(.callout)
            .tint(Theme.ink)
        }
    }

    private func stamp(_ count: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text("\(count)").repsText(.numeral).foregroundStyle(Theme.inkBright)
            Text(label).repsText(.label).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
