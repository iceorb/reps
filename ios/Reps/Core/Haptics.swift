import CoreHaptics
import UIKit

/// The app's one haptic vocabulary. Uses Core Haptics where the hardware has it and falls back
/// to prepared UIKit feedback generators; silent on devices with neither.
@MainActor
@Observable
final class Haptics {
    static let shared = Haptics()

    @ObservationIgnored private let supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    @ObservationIgnored private var engine: CHHapticEngine?
    @ObservationIgnored private var engineRunning = false
    @ObservationIgnored private var players: [String: CHHapticPatternPlayer] = [:]
    /// When a finish or a logged session last rang, so a goal reached by it rings alone.
    @ObservationIgnored private var lastTimerFinish = Date.distantPast

    @ObservationIgnored private let light = UIImpactFeedbackGenerator(style: .light)
    @ObservationIgnored private let medium = UIImpactFeedbackGenerator(style: .medium)
    @ObservationIgnored private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    @ObservationIgnored private let selection = UISelectionFeedbackGenerator()
    @ObservationIgnored private let notification = UINotificationFeedbackGenerator()

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspend() }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.prepare() }
        }
    }

    /// Warms the engine and generators so the first touch has no latency. Safe to call often.
    func prepare() {
        if supportsCoreHaptics { startEngine() } else { [light, medium, rigid].forEach { $0.prepare() }; selection.prepare(); notification.prepare() }
    }

    // MARK: Vocabulary

    func tap() { play("tap", [transient(0.55, 0.6)]) { $0.light.impactOccurred() } }
    func select() { play("select", [transient(0.4, 0.9)]) { $0.selection.selectionChanged() } }
    func toggle() { play("toggle", [transient(0.7, 0.75), transient(0.35, 0.5, at: 0.05)]) { $0.medium.impactOccurred() } }

    /// Detent ticks for steppers, shelf scrolling and heatmap scrubbing; `intensity` is 0...1.
    func stepTick(intensity: Double = 0.5) {
        let level = Float(max(0.1, min(1, intensity)))
        play(nil, [transient(0.25 + 0.55 * level, 0.95)]) { $0.selection.selectionChanged() }
    }

    /// A string plucked at launch: a soft tick with a short ring behind it.
    func pluck() {
        play("pluck", [transient(0.5, 0.35), continuous(0.3, 0.15, at: 0.01, duration: 0.32, fadeOut: true)]) {
            $0.light.impactOccurred(intensity: 0.6)
        }
    }

    func timerStart() { play("timerStart", [transient(0.5, 0.4), transient(0.85, 0.7, at: 0.08)]) { $0.medium.impactOccurred() } }
    func timerPause() { play("timerPause", [transient(0.75, 0.55), transient(0.4, 0.3, at: 0.07)]) { $0.light.impactOccurred(intensity: 0.8) } }

    /// Three rising taps then a soft swell: a bell rather than an alert.
    func timerFinish() {
        lastTimerFinish = Date()
        play("timerFinish", [
            transient(0.45, 0.5), transient(0.65, 0.6, at: 0.12), transient(1, 0.75, at: 0.24),
            continuous(0.5, 0.2, at: 0.3, duration: 0.45, fadeOut: true),
        ]) { $0.notification.notificationOccurred(.success) }
    }

    func sessionLogged() {
        lastTimerFinish = Date()
        play("sessionLogged", [transient(0.6, 0.45), transient(0.9, 0.6, at: 0.1)]) { $0.notification.notificationOccurred(.success) }
    }
    /// A string settling in tune.
    func tunerLock() { play("tunerLock", [transient(0.95, 0.85), transient(0.45, 0.4, at: 0.07)]) { $0.rigid.impactOccurred() } }

    func goalReached() {
        // A session that ends on the goal rings once: the goal bell replaces the finish bell.
        if Date().timeIntervalSince(lastTimerFinish) < 0.3 {
            for key in ["timerFinish", "sessionLogged"] { try? players[key]?.stop(atTime: CHHapticTimeImmediate) }
        }
        play("goalReached", [
            transient(0.6, 0.5), transient(0.8, 0.6, at: 0.09), transient(1, 0.8, at: 0.18),
            continuous(0.6, 0.3, at: 0.22, duration: 0.6, fadeOut: true),
        ]) { $0.notification.notificationOccurred(.success) }
    }

    /// Metronome click: sharp transient, louder on the downbeat.
    func beat(accent: Bool) {
        play(accent ? "beatAccent" : "beat", [transient(accent ? 1 : 0.55, accent ? 1 : 0.85)]) {
            accent ? $0.rigid.impactOccurred(intensity: 1) : $0.rigid.impactOccurred(intensity: 0.55)
        }
    }

    func warning() { play("warning", [transient(0.8, 0.4), transient(0.8, 0.4, at: 0.14)]) { $0.notification.notificationOccurred(.warning) } }
    func error() { play("error", [transient(1, 0.3), transient(0.8, 0.3, at: 0.1), transient(0.6, 0.3, at: 0.2)]) { $0.notification.notificationOccurred(.error) } }

    // MARK: Engine

    private func play(_ cacheKey: String?, _ events: [CHHapticEvent], fallback: (Haptics) -> Void) {
        guard supportsCoreHaptics else {
            fallback(self)
            prepareFallback()
            return
        }
        startEngine()
        guard let engine, engineRunning else { return }
        do {
            let player: CHHapticPatternPlayer
            if let cacheKey, let cached = players[cacheKey] {
                player = cached
            } else {
                player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
                if let cacheKey { players[cacheKey] = player }
            }
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            players = [:]
            engineRunning = false
        }
    }

    private func prepareFallback() {
        [light, medium, rigid].forEach { $0.prepare() }
        selection.prepare()
        notification.prepare()
    }

    private func startEngine() {
        guard supportsCoreHaptics, !engineRunning else { return }
        do {
            if engine == nil {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                engine.isAutoShutdownEnabled = false
                engine.resetHandler = { [weak self] in
                    Task { @MainActor in
                        self?.players = [:]
                        self?.engineRunning = false
                        self?.startEngine()
                    }
                }
                engine.stoppedHandler = { [weak self] _ in
                    Task { @MainActor in
                        self?.players = [:]
                        self?.engineRunning = false
                    }
                }
                self.engine = engine
            }
            try engine?.start()
            engineRunning = true
        } catch {
            engineRunning = false
        }
    }

    private func suspend() {
        engine?.stop()
        players = [:]
        engineRunning = false
    }

    private func transient(_ intensity: Float, _ sharpness: Float, at time: TimeInterval = 0) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }

    private func continuous(_ intensity: Float, _ sharpness: Float, at time: TimeInterval, duration: TimeInterval, fadeOut: Bool) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            CHHapticEventParameter(parameterID: .decayTime, value: fadeOut ? Float(duration) : 0),
            CHHapticEventParameter(parameterID: .sustained, value: fadeOut ? 0 : 1),
        ], relativeTime: time, duration: duration)
    }
}
