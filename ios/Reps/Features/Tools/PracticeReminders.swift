import Foundation
import os
import UIKit
import UserNotifications

/// Which practice reminders to schedule. Pure, so every rule is testable.
enum PracticeReminderPlan {
    struct Reminder: Equatable, Sendable {
        let day: LocalDay
        let fireDate: Date
        let title: String
        let body: String
    }

    /// Local notifications cannot check the goal when they fire, so each day gets its own and the app re-plans.
    static let daysAhead = 7

    /// One reminder per day at `minuteOfDay`, skipping times already past and today once its goal is met.
    static func reminders(now: Date, calendar: Calendar = .current, isEnabled: Bool, minuteOfDay: Int, goalMinutes: Int,
                          todaySeconds: Int, streak: Int, daysAhead: Int = daysAhead) -> [Reminder] {
        guard isEnabled else { return [] }
        let today = LocalDay(now, calendar: calendar)
        let goalSeconds = max(1, goalMinutes) * 60
        return (0..<max(0, daysAhead)).compactMap { offset in
            let day = today.adding(days: offset, calendar: calendar)
            let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: minuteOfDay / 60, minute: minuteOfDay % 60)
            guard let fireDate = calendar.date(from: parts), fireDate > now else { return nil }
            let practiced = offset == 0 ? todaySeconds : 0
            guard practiced < goalSeconds else { return nil }
            // A streak is at stake on the first day with nothing practiced: today, or tomorrow once today counts.
            let streakAtStake = streak >= 2 && (offset == 0 ? todaySeconds == 0 : offset == 1 && todaySeconds > 0)
            if streakAtStake {
                return Reminder(day: day, fireDate: fireDate, title: "Keep your \(streak)-day streak",
                                body: "A short session today keeps it going.")
            }
            let minutes = Int((Double(goalSeconds - practiced) / 60).rounded(.up))
            return Reminder(day: day, fireDate: fireDate, title: "Time to practice",
                            body: "\(minutes) \(minutes == 1 ? "minute" : "minutes") keeps today's goal in reach.")
        }
    }
}

/// Keeps the scheduled practice reminders in step with the library: re-plans at launch, when the
/// app comes forward, and when sessions, the daily goal or the reminder setting change.
@MainActor
@Observable
final class PracticeReminders {
    static let shared = PracticeReminders()

    /// A reminder was tapped; the first window to see it opens Practice and clears it.
    var wantsPractice = false

    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private var scheduled: [PracticeReminderPlan.Reminder]?
    @ObservationIgnored private let responder = ReminderResponder()

    private init() {}

    /// Idempotent; `RepsApp` calls it at launch.
    func attach(store: LibraryStore) {
        guard self.store !== store else { return }
        self.store = store
        PracticeReminderNotifications.listen(responder)
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.replan() }
        }
        replan()
        observe()
    }

    /// Schedules what the plan says now. `force` re-sends an unchanged plan, after permission is granted.
    func replan(force: Bool = false, now: Date = Date()) {
        guard let store else { return }
        let plan = PracticeReminderPlan.reminders(
            now: now, isEnabled: store.prefs.practiceReminderEnabled, minuteOfDay: store.prefs.practiceReminderMinute,
            goalMinutes: store.prefs.dailyGoalMinutes, todaySeconds: store.todaySeconds(now: now),
            streak: PracticeStats.streak(store.sessions, now: now))
        guard force || plan != scheduled else { return }
        scheduled = plan
        PracticeReminderNotifications.schedule(plan)
    }

    private func observe() {
        withObservationTracking {
            _ = store?.sessions
            _ = store?.prefs
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.replan()
                self?.observe()
            }
        }
    }
}

/// The notification-centre side of the reminders, on the queue every such call in the app uses.
enum PracticeReminderNotifications {
    static let prefix = "reps.reminder."
    /// Only touched on the queue.
    nonisolated(unsafe) private static var generation = 0

    /// Asks for permission; the system only prompts the first time.
    static func authorize() async -> Bool {
        await withCheckedContinuation { continuation in
            TimerNotifications.queue.async {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    /// Notifications were refused or switched off in Settings.
    static func isDenied() async -> Bool {
        await withCheckedContinuation { continuation in
            TimerNotifications.queue.async {
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    continuation.resume(returning: settings.authorizationStatus == .denied)
                }
            }
        }
    }

    /// Replaces every pending reminder with `reminders`.
    static func schedule(_ reminders: [PracticeReminderPlan.Reminder], calendar: Calendar = .current) {
        TimerNotifications.queue.async {
            generation += 1
            let token = generation
            let center = UNUserNotificationCenter.current()
            center.getPendingNotificationRequests { pending in
                TimerNotifications.queue.async {
                    // A newer plan that raced this one wins.
                    guard token == generation else { return }
                    center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
                    for reminder in reminders {
                        let content = UNMutableNotificationContent()
                        content.title = reminder.title
                        content.body = reminder.body
                        content.sound = .default
                        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
                        center.add(UNNotificationRequest(identifier: prefix + reminder.day.key, content: content,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                    }
                    #if DEBUG
                    logPending(center)
                    #endif
                }
            }
        }
    }

    /// The delegate has to be in place before a launch from a tapped notification delivers the tap.
    static func listen(_ responder: ReminderResponder) {
        TimerNotifications.queue.async(qos: .userInitiated) { UNUserNotificationCenter.current().delegate = responder }
    }

    #if DEBUG
    private static let log = Logger(subsystem: "com.iceorb.reps", category: "reminders")

    private static func logPending(_ center: UNUserNotificationCenter) {
        center.getPendingNotificationRequests { pending in
            let lines = pending.filter { $0.identifier.hasPrefix(prefix) }.sorted { $0.identifier < $1.identifier }.map { request in
                let parts = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents
                return "\(request.identifier) \(parts?.hour ?? 0):\(String(format: "%02d", parts?.minute ?? 0)) | \(request.content.title) | \(request.content.body)"
            }
            log.notice("pending reminders (\(lines.count, privacy: .public)): \(lines.joined(separator: "; "), privacy: .public)")
        }
    }
    #endif
}

/// Sends a tapped practice reminder to the Practice tab.
final class ReminderResponder: NSObject, UNUserNotificationCenterDelegate {
    // UIKit asserts unless the completion handler runs on the main thread, which the async form does not promise.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let isReminder = response.notification.request.identifier.hasPrefix(PracticeReminderNotifications.prefix)
        DispatchQueue.main.async {
            if isReminder { MainActor.assumeIsolated { PracticeReminders.shared.wantsPractice = true } }
            completionHandler()
        }
    }
}
