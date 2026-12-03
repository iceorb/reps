import SwiftUI

/// Minutes-per-day goal editor (web `editGoal`), 1–480.
struct DailyGoalSheet: View {
    static let presets = [15, 20, 30, 45, 60, 90, 120]

    @Environment(LibraryStore.self) private var store

    var body: some View {
        SheetScaffold(title: "Daily practice goal") {
            Card {
                MinuteEditor(initial: store.prefs.dailyGoalMinutes, range: DevicePrefs.goalRange, presets: Self.presets,
                             unit: "min per day", title: "Daily practice goal", labelEvery: 10) { minutes in
                    if store.prefs.dailyGoalMinutes != minutes { store.prefs.dailyGoalMinutes = minutes }
                }
            }
            HStack(spacing: Theme.Spacing.s) {
                Text("Today").foregroundStyle(Theme.muted)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(store.todaySeconds() / 60) min / \(store.prefs.dailyGoalMinutes) min")
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
            }
            .repsText(.caption)
            .animation(Theme.Motion.fade, value: store.prefs.dailyGoalMinutes)
            GoalTrack(value: store.goalProgress())
        }
    }
}
