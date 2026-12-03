import Foundation
import UserNotifications

/// The local notification for a countdown that ends while the app is in the background.
/// Every notification-centre call in the app runs on `queue`; some of them block on the system
/// daemon, which must never hold up the main thread.
enum TimerNotifications {
    private static let identifier = "reps.countdown.finished"
    static let queue = DispatchQueue(label: "reps.timer-notifications", qos: .utility)
    /// Only touched on `queue`.
    nonisolated(unsafe) private static var generation = 0

    /// Asks for permission the first time (the system only prompts once), then schedules.
    static func schedule(deadline: Date, minutes: Int, songTitle: String) {
        queue.async {
            generation += 1
            let token = generation
            let center = UNUserNotificationCenter.current()
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                guard granted else { return }
                queue.async {
                    // A pause or finish that raced the permission prompt wins.
                    guard token == generation else { return }
                    let interval = deadline.timeIntervalSinceNow
                    guard interval > 1 else { return }
                    let content = UNMutableNotificationContent()
                    content.title = "Practice timer finished"
                    content.body = "\(minutes) min · \(songTitle)"
                    content.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                    center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                }
            }
        }
    }

    static func cancel() {
        queue.async {
            generation += 1
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        }
    }
}
