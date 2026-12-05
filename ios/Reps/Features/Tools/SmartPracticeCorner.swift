import SwiftUI

/// A fixed readout at the edge of the app, above scrolling notation and tool controls.
extension View {
    func smartPracticeCorner() -> some View {
        VStack(spacing: 0) {
            SmartPracticeCorner()
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SmartPracticeCorner: View {
    @Environment(LibraryStore.self) private var store
    @Environment(SessionClock.self) private var clock
    private let smart = SmartPracticeTimer.shared

    var body: some View {
        if smart.enabled || clock.timer != nil {
            let seconds = smart.todaySeconds(in: store)
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(smart.counted ? Color.mint : Theme.muted)
                Text("Today")
                    .foregroundStyle(Theme.muted)
                Text(PracticeStats.clockText(seconds))
                    .monospacedDigit()
                    .foregroundStyle(smart.counted ? Theme.inkBright : Theme.muted)
            }
            .font(.caption.weight(.semibold))
            .shadow(color: Theme.stage, radius: 1)
            .padding(.vertical, 1)
            .padding(.trailing, Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Practice time today")
            .accessibilityValue("\(PracticeStats.formatDuration(seconds)), \(smart.status)")
            .allowsHitTesting(false)
        }
    }

    private var symbol: String {
        if smart.counted { return "stopwatch.fill" }
        if smart.status.hasPrefix("Paused") || smart.status == "Holding your place" || clock.timer != nil {
            return "pause.circle"
        }
        return "stopwatch"
    }
}
