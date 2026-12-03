import SwiftUI

/// Sizes and springs used only by the practice tools.
enum ToolsMetrics {
    /// Web `.pt-beats i`.
    static let beatMark: CGFloat = 11
    static let beatGap: CGFloat = 7
    static let beatGroupGap: CGFloat = 8
    static let tapPadHeight: CGFloat = 46
    static let editorIdealWidth: CGFloat = 340
    static let accessoryPattern = CGSize(width: 56, height: 26)
    static let accessoryPatternInline = CGSize(width: 34, height: 22)
    /// The wave in a timer card, and beside an inline header.
    static let waveHeight: CGFloat = 64
    static let waveHeightCompact: CGFloat = 52
    /// Points of horizontal drag per BPM when scrubbing the tempo numerals.
    static let scrubPointsPerBPM: CGFloat = 5
    /// Points of horizontal drag per minute when scrubbing the idle countdown numerals.
    static let scrubPointsPerMinute: CGFloat = 14
    static let focusControl: CGFloat = 56
    /// Share of the full-screen timer's height given to the pattern field.
    static let focusFieldShare: CGFloat = 0.44
    static let pausedOpacity: Double = 0.45
    static let idlePatternOpacity: Double = 0.62
}

enum ToolsMotion {
    /// Start button splitting into Pause + Finish and back.
    static let morph = Animation.spring(duration: 0.42, bounce: 0.24)
    /// A beat mark or tick popping.
    static let pop = Animation.spring(duration: 0.16, bounce: 0.55)
    static let settle = Animation.spring(duration: 0.5, bounce: 0.3)
    static let breathe = Animation.easeInOut(duration: 1.25).repeatForever(autoreverses: true)
    /// How long a finished session's summary stays before the card returns to idle.
    static let summaryHold: TimeInterval = 4.2
    static let flourish: TimeInterval = 0.9

    /// One line of text or one icon replacing another.
    static func swap(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }
}

/// Opacity that swells and fades while `isActive` (a paused clock); steady dim under Reduce Motion.
struct Breathing: ViewModifier {
    let isActive: Bool
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? (reduceMotion ? 0.7 : (dim ? ToolsMetrics.pausedOpacity : 1)) : 1)
            .animation(isActive && !reduceMotion ? ToolsMotion.breathe : Theme.Motion.fade, value: dim)
            .animation(Theme.Motion.fade, value: isActive)
            .onChange(of: isActive, initial: true) { _, active in dim = active }
    }
}

extension View {
    func breathing(_ isActive: Bool) -> some View { modifier(Breathing(isActive: isActive)) }
}

/// Wide transport buttons of the timer cards (web `.pt-start` / `.pt-finish`).
struct TransportButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        configuration.label
            .repsText(.button)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(kind == .primary ? Theme.onPrimary : Theme.ink)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.Size.minTouch)
            .background(kind == .primary ? Theme.primaryFill : Theme.panelRaised, in: shape)
            .overlay(shape.strokeBorder(kind == .primary ? Color.clear : Theme.border, lineWidth: Theme.Stroke.hairline))
            .opacity(isEnabled ? 1 : 0.37)
            .contentShape(.hoverEffect, shape)
            .contentShape(shape)
            .hoverEffect(.highlight)
            .pressResponse(configuration.isPressed, haptic: .none)
    }
}
