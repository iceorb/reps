import SwiftUI

/// Decides which window shows the launch animation: the first one to appear, once per process.
@MainActor
@Observable
final class LaunchCurtain {
    static let shared: LaunchCurtain = {
        #if DEBUG
        LaunchCurtain(isDown: LaunchDebug.skips)
        #else
        LaunchCurtain()
        #endif
    }()

    private var owner: UUID?
    private var isDown: Bool

    init(isDown: Bool = false) {
        self.isDown = isDown
    }

    /// True until a window claims the curtain, so every window's first frame is black like the launch screen.
    func isUp(for window: UUID) -> Bool { !isDown && (owner == nil || owner == window) }
    func claim(_ window: UUID) { if owner == nil { owner = window } }
    func drop() { isDown = true }
}

extension View {
    /// Plays the launch animation over this window's root if it is the first window of the process.
    func launchCurtain() -> some View { modifier(LaunchCurtainModifier()) }
}

private struct LaunchCurtainModifier: ViewModifier {
    @State private var window = UUID()
    private let curtain = LaunchCurtain.shared

    func body(content: Content) -> some View {
        content.overlay {
            if curtain.isUp(for: window) {
                LaunchOverlay { curtain.drop() }
                    .ignoresSafeArea()
                    .onAppear { curtain.claim(window) }
            }
        }
    }
}

/// Black curtain with the plucked string and wordmark; opens onto the app laid out underneath.
struct LaunchOverlay: View {
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = LaunchClock()
    @State private var isLifting = false

    var body: some View {
        let reduced = reduceMotion || clock.forcesReduced
        TimelineView(.animation) { timeline in
            let frame = clock.frame(at: timeline.date, reduced: reduced)
            Canvas { context, size in
                LaunchRenderer.paint(&context, size: size, frame: frame)
            }
            .onChange(of: frame.stage) { _, stage in
                switch stage {
                case .opening: break
                case .ringing: Haptics.shared.pluck()
                case .lifting: isLifting = true
                case .done: onFinished()
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { clock.skipToLift() }
        .allowsHitTesting(!isLifting)
        .accessibilityHidden(true)
    }
}

/// Launch time advanced in clamped steps, so a hitch while the app loads slows the animation instead of skipping it.
final class LaunchClock {
    private static let longestStep = 1.0 / 20

    private var elapsed = 0.0
    private var last: Date?
    private var liftStart: Double?
    private let hold: Double?
    let forcesReduced: Bool

    init() {
        #if DEBUG
        hold = LaunchDebug.hold
        forcesReduced = LaunchDebug.reduceMotion
        #else
        hold = nil
        forcesReduced = false
        #endif
    }

    func frame(at date: Date, reduced: Bool) -> LaunchScore.Frame {
        let step = min(Self.longestStep, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        if let hold, liftStart == nil {
            elapsed = hold * LaunchScore.total(reduced: reduced)
        } else {
            elapsed += step
        }
        return LaunchScore.frame(at: elapsed, liftStart: liftStart, reduced: reduced)
    }

    func skipToLift() {
        if liftStart == nil { liftStart = elapsed }
    }
}

#if DEBUG
/// Launch arguments for screenshot runs: `-RepsLaunchHold 0.45` freezes the animation at that share of its length until tapped, `-RepsLaunchReduceMotion YES` forces the Reduce Motion path, `-RepsLaunchSkip YES` turns it off.
enum LaunchDebug {
    private static let defaults = UserDefaults.standard

    static var hold: Double? {
        defaults.object(forKey: "RepsLaunchHold") == nil ? nil : min(1, max(0, defaults.double(forKey: "RepsLaunchHold")))
    }

    static var reduceMotion: Bool { defaults.bool(forKey: "RepsLaunchReduceMotion") }

    /// Off when asked, and when another screenshot argument is driving the app to a specific screen.
    static var skips: Bool {
        if defaults.bool(forKey: "RepsLaunchSkip") { return true }
        if hold != nil || reduceMotion { return false }
        return ProcessInfo.processInfo.arguments.contains {
            ($0.hasPrefix("-Reps") || $0.hasPrefix("-ShelfDebug")) && !$0.hasPrefix("-RepsLaunch")
        }
    }
}
#endif
