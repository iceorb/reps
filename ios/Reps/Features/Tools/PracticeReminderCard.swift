import SwiftUI
import UIKit

/// The practice reminder card on the Profile tab: the switch, the time, and what to do when
/// notifications are off for the app.
struct PracticeReminderCard: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var editingTime = false
    /// The switch was turned on and the system said no.
    @State private var refused = false
    @State private var isDenied = false

    private var isOn: Bool { store.prefs.practiceReminderEnabled }

    var body: some View {
        Card {
            SectionHeader(title: "Practice reminder", icon: .clock)
            Toggle(isOn: Binding(get: { isOn }, set: toggle)) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Remind me to practice").repsText(.bodyStrong).foregroundStyle(Theme.ink)
                    Text("One notification a day, skipped once you reach your daily goal.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.muted)

            if isOn {
                Button { editingTime = true } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        Text("Time").repsText(.bodyStrong).foregroundStyle(Theme.ink)
                        Spacer(minLength: Theme.Spacing.s)
                        Text(PracticeReminderTime.text(store.prefs.practiceReminderMinute))
                            .repsText(.numeral)
                            .foregroundStyle(Theme.inkBright)
                            .contentTransition(reduceMotion ? .opacity : .numericText())
                            .fixedSize()
                        RepsIconView(.chevron, size: Theme.Size.icon)
                            .foregroundStyle(Theme.muted)
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(minHeight: Theme.Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.reps(.bare, haptic: .tap))
                .accessibilityLabel("Reminder time")
                .accessibilityValue(PracticeReminderTime.text(store.prefs.practiceReminderMinute))
                .accessibilityHint("Changes when the reminder arrives")
                .transition(.opacity.combined(with: .offset(y: -Theme.Spacing.xs)))
            }
            if refused || (isOn && isDenied) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Notifications are off for Reps. Turn them on in Settings, then switch the reminder on.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    } label: {
                        Text("Open Settings")
                            .repsText(.callout)
                            .foregroundStyle(Theme.inkBright)
                            .underline()
                            .frame(minHeight: Theme.Size.iconButton)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.repsBare)
                }
                .transition(.opacity)
            }
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: isOn)
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: refused || isDenied)
        .animation(Theme.Motion.reduced(Theme.Motion.roll, reduce: reduceMotion), value: store.prefs.practiceReminderMinute)
        .sheet(isPresented: $editingTime) { ReminderTimeSheet(initial: store.prefs.practiceReminderMinute) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            isDenied = await PracticeReminderNotifications.isDenied()
            if !isDenied { refused = false }
        }
    }

    private func toggle(_ on: Bool) {
        Haptics.shared.toggle()
        store.prefs.practiceReminderEnabled = on
        guard on else {
            refused = false
            return
        }
        Task {
            if await PracticeReminderNotifications.authorize() {
                refused = false
                isDenied = false
                PracticeReminders.shared.replan(force: true)
            } else {
                store.prefs.practiceReminderEnabled = false
                refused = true
                isDenied = true
                Haptics.shared.error()
            }
        }
    }
}

/// Reminder times as minutes after midnight, shown the way the device writes a time of day.
enum PracticeReminderTime {
    static let presets = [8 * 60, 12 * 60, 19 * 60, 21 * 60]

    static func date(_ minute: Int, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }

    static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func text(_ minute: Int) -> String {
        date(minute).formatted(date: .omitted, time: .shortened)
    }
}

/// Time-of-day editor for the practice reminder.
private struct ReminderTimeSheet: View {
    @Environment(LibraryStore.self) private var store
    @State private var time: Date

    init(initial: Int) {
        _time = State(initialValue: PracticeReminderTime.date(initial))
    }

    var body: some View {
        SheetScaffold(title: "Reminder time") {
            Card {
                DatePicker("Reminder time", selection: $time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                ViewThatFits(in: .horizontal) {
                    chips
                    ScrollView(.horizontal) { chips }.scrollIndicators(.hidden)
                }
            }
            Text("Reps reminds you at this time on days you have not reached your daily goal.")
                .repsText(.caption)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: time) { _, time in
            let minute = PracticeReminderTime.minute(of: time)
            if store.prefs.practiceReminderMinute != minute { store.prefs.practiceReminderMinute = minute }
        }
    }

    private var chips: some View {
        HStack(spacing: Theme.Spacing.xs + 2) {
            ForEach(PracticeReminderTime.presets, id: \.self) { minute in
                Chip(title: PracticeReminderTime.text(minute), isSelected: PracticeReminderTime.minute(of: time) == minute) {
                    withAnimation(Theme.Motion.reflow) { time = PracticeReminderTime.date(minute) }
                }
            }
        }
    }
}
