import UIKit

/// The one place the screen is kept awake. Each feature holds or releases under its own key, and
/// the screen may sleep only when nobody holds, so the timer, tab playback and the PDF viewer
/// cannot switch each other's request off.
@MainActor
enum KeepAwake {
    private static var holders = Set<AnyHashable>()

    /// Idempotent per `holder`: holding twice still takes one release.
    static func set(_ on: Bool, for holder: AnyHashable) {
        let changed = on ? holders.insert(holder).inserted : holders.remove(holder) != nil
        guard changed else { return }
        UIApplication.shared.isIdleTimerDisabled = !holders.isEmpty
    }
}
