import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// A sideways drag for scrubbing a value (timer minutes, tempo). A UIKit pan that gives up as
/// soon as the finger heads up or down, so a page scroll that starts on the control still scrolls.
struct HorizontalScrub: UIGestureRecognizerRepresentable {
    var isEnabled = true
    /// Sideways travel in points since the touch began.
    var onChange: (CGFloat) -> Void
    /// The finger lifted, or the system took the touch away.
    var onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> HorizontalPanRecognizer {
        let recognizer = HorizontalPanRecognizer()
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: HorizontalPanRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: HorizontalPanRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(recognizer.translation(in: recognizer.view).x)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}

final class HorizontalPanRecognizer: UIPanGestureRecognizer {
    private var origin: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        origin = touches.first?.location(in: view)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let origin, let now = touches.first?.location(in: view) {
            let across = abs(now.x - origin.x), along = abs(now.y - origin.y)
            if along > across, along > 3 {
                state = .failed
                return
            }
        }
        super.touchesMoved(touches, with: event)
    }
}

/// Answers the instant a finger lands, for pads that must not wait (tap tempo). It neither
/// blocks nor is blocked by a scroll, so the page still scrolls from under the pad; a touch
/// that wanders off is let go.
struct TouchDown: UIGestureRecognizerRepresentable {
    var onDown: (CGPoint) -> Void
    var onUp: () -> Void

    func makeUIGestureRecognizer(context: Context) -> TouchDownRecognizer { TouchDownRecognizer() }

    func handleUIGestureRecognizerAction(_ recognizer: TouchDownRecognizer, context: Context) {
        switch recognizer.state {
        case .began: onDown(context.converter.localLocation)
        case .ended, .cancelled, .failed: onUp()
        default: break
        }
    }
}

final class TouchDownRecognizer: UIGestureRecognizer {
    private static let slop: CGFloat = 10
    private var origin: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let touch = touches.first else { return }
        origin = touch.location(in: nil)
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let origin, let now = touches.first?.location(in: nil) else { return }
        state = hypot(now.x - origin.x, now.y - origin.y) > Self.slop ? .cancelled : .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .ended }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
    override func reset() { origin = nil }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
