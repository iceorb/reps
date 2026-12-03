import SwiftUI

/// "Today 12 / 30 min" with the goal track (web `.deck-goal`). Tapping edits the daily goal.
struct GoalButton: View {
    var action: () -> Void
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrations = 0

    var body: some View {
        let minutes = store.todaySeconds() / 60
        let reached = store.goalProgress() >= 1
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s - 1) {
                    Text("Today").repsText(.callout).foregroundStyle(Theme.muted)
                    Text("\(minutes) / \(store.prefs.dailyGoalMinutes) min")
                        .repsText(.title)
                        .monospacedDigit()
                        .foregroundStyle(reached ? Theme.inkBright : Theme.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    if reached {
                        RepsIconView(.check, size: Theme.Size.iconSmall)
                            .foregroundStyle(Theme.inkBright)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                GoalTrack(value: store.goalProgress(), height: 2, fill: Theme.ink, celebrations: celebrations)
            }
            .fixedSize()
            .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: minutes)
            .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: reached)
            .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.settle, value: store.prefs.dailyGoalMinutes)
        }
        .buttonStyle(.repsBare)
        .celebratesGoal($celebrations)
        .linksSessionCompanion()
        .accessibilityLabel("Today's goal")
        .accessibilityValue("\(minutes) of \(store.prefs.dailyGoalMinutes) minutes" + (reached ? ", reached" : ""))
        .accessibilityHint("Changes the daily practice goal")
    }
}

/// The goal progress bar. Each new `celebrations` value swells it and runs a glint along it.
struct GoalTrack: View {
    private struct Glint {
        var x = -0.3
        var lift = 1.0
        var fade = 1.0
    }

    /// 0...1
    var value: Double
    var height: CGFloat = Theme.Size.track
    var fill: Color = Theme.inkBright
    var track: Color = Theme.track
    var celebrations = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ProgressTrack(value: value, height: height, fill: fill, track: track)
            .keyframeAnimator(initialValue: Glint(), trigger: celebrations) { content, glint in
                content
                    .overlay {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(track)
                                .frame(width: proxy.size.width * 0.2)
                                .offset(x: proxy.size.width * glint.x)
                                .opacity(reduceMotion ? 0 : 0.85)
                        }
                        .clipShape(Capsule())
                        .allowsHitTesting(false)
                    }
                    .scaleEffect(y: reduceMotion ? 1 : glint.lift)
                    .opacity(reduceMotion ? glint.fade : 1)
            } keyframes: { _ in
                KeyframeTrack(\.x) {
                    LinearKeyframe(-0.3, duration: 0.3)
                    CubicKeyframe(1.1, duration: 0.85)
                }
                KeyframeTrack(\.lift) {
                    SpringKeyframe(2.6, duration: 0.3, spring: .bouncy)
                    SpringKeyframe(1, duration: 0.85, spring: .smooth)
                }
                KeyframeTrack(\.fade) {
                    LinearKeyframe(0.35, duration: 0.3)
                    LinearKeyframe(1, duration: 0.7)
                }
            }
    }
}

/// Bumps `count` when a session carries today's total over the daily goal.
private struct GoalCelebration: ViewModifier {
    @Binding var count: Int
    @Environment(LibraryStore.self) private var store

    func body(content: Content) -> some View {
        content.onChange(of: store.todaySeconds()) { old, new in
            let goal = store.prefs.dailyGoalMinutes * 60
            if old < goal, new >= goal { count += 1 }
        }
    }
}

private extension View {
    func celebratesGoal(_ count: Binding<Int>) -> some View { modifier(GoalCelebration(count: count)) }
}
