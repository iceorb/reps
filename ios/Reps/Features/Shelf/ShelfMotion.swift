import CoreMotion
import UIKit

/// Device tilt for the lid sheen. One motion manager is shared by every stage and runs only
/// while at least one stage is on screen.
@MainActor
final class ShelfMotion {
    static let shared = ShelfMotion()

    private let manager = CMMotionManager()
    private var handlers: [ObjectIdentifier: (CGPoint) -> Void] = [:]
    /// The way the device is usually held; tilt is measured from here so any posture works.
    private var rest: CGPoint?

    private init() {}

    /// `handler` receives tilt in device axes, -1...1, relative to the resting posture.
    func add(_ owner: AnyObject, handler: @escaping (CGPoint) -> Void) {
        handlers[ObjectIdentifier(owner)] = handler
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            MainActor.assumeIsolated { self?.update(CGPoint(x: gravity.x, y: gravity.y)) }
        }
    }

    func remove(_ owner: AnyObject) {
        handlers[ObjectIdentifier(owner)] = nil
        guard handlers.isEmpty else { return }
        manager.stopDeviceMotionUpdates()
        rest = nil
    }

    private func update(_ gravity: CGPoint) {
        var base = rest ?? gravity
        base.x += (gravity.x - base.x) * 0.012
        base.y += (gravity.y - base.y) * 0.012
        rest = base
        let gain: CGFloat = 3.2
        let tilt = CGPoint(x: max(-1, min(1, (gravity.x - base.x) * gain)),
                           y: max(-1, min(1, (gravity.y - base.y) * gain)))
        for handler in handlers.values { handler(tilt) }
    }
}
