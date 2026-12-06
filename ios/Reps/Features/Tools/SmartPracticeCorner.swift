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
    @Environment(\.dynamicTypeSize) private var typeSize
    private let smart = SmartPracticeTimer.shared

    var body: some View {
        if smart.enabled || clock.timer != nil {
            let seconds = smart.todaySeconds(in: store)
            let time = Duration.seconds(seconds)
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(smart.counted ? Color.mint : Theme.muted)
                if !typeSize.isAccessibilitySize {
                    Text("Today").foregroundStyle(Theme.muted)
                }
                Text(seconds >= 3600 ? time.formatted(.time(pattern: .hourMinuteSecond)) : PracticeStats.clockText(seconds))
                    .monospacedDigit()
                    .foregroundStyle(smart.counted ? Theme.inkBright : Theme.muted)
            }
            .font(.caption2.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(1)
            .shadow(color: Theme.stage, radius: 1)
            .padding(.vertical, 1)
            .padding(.trailing, Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Practice time today")
            .accessibilityValue("\(time.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))), \(smart.status)")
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
