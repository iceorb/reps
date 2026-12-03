import SwiftUI

/// Which haptic a pressable fires on touch-down.
enum PressHaptic: Sendable {
    case tap, select, toggle, none

    @MainActor func fire() {
        switch self {
        case .tap: Haptics.shared.tap()
        case .select: Haptics.shared.select()
        case .toggle: Haptics.shared.toggle()
        case .none: break
        }
    }
}

/// The one physical press response: sink and dim on touch-down with a fast spring, settle back
/// with a slight overshoot, haptic on touch-down. Reduce Motion keeps the dim and drops the scale.
struct PressResponse: ViewModifier {
    let isPressed: Bool
    var haptic: PressHaptic = .tap
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? Theme.Motion.pressedScale : 1)
            .opacity(isPressed ? Theme.Motion.pressedOpacity : 1)
            .animation(isPressed ? Theme.Motion.pressDown : (reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.pressUp), value: isPressed)
            .onChange(of: isPressed) { _, pressed in
                if pressed, isEnabled { haptic.fire() }
            }
    }
}

extension View {
    /// Press response for custom controls that track their own pressed state.
    func pressResponse(_ isPressed: Bool, haptic: PressHaptic = .tap) -> some View {
        modifier(PressResponse(isPressed: isPressed, haptic: haptic))
    }
}

/// Button styles. All share `PressResponse` and a pointer hover effect.
struct PressableButtonStyle: ButtonStyle {
    enum Kind {
        /// Light fill, dark text (web `.primary-button`).
        case primary
        /// Dark, hairline border (web `.plain-button`).
        case plain
        /// Borderless square icon button (web `.icon-button`); give it an accessibility label.
        case icon
        /// No chrome; for rows, covers and cells.
        case bare
    }

    var kind: Kind
    var haptic: PressHaptic = .tap

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        styled(configuration.label)
            .opacity(isEnabled ? 1 : 0.37)
            .contentShape(.hoverEffect, shape)
            .contentShape(shape)
            .hoverEffect(kind == .bare ? .lift : .highlight)
            .pressResponse(configuration.isPressed, haptic: haptic)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: kind == .bare ? Theme.Radius.cover : Theme.Radius.control, style: .continuous)
    }

    @ViewBuilder
    private func styled(_ label: Configuration.Label) -> some View {
        switch kind {
        case .primary:
            label
                .repsText(.button)
                .foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, Theme.Spacing.l)
                .frame(minHeight: Theme.Size.buttonHeight)
                .background(Theme.primaryFill, in: Capsule())
        case .plain:
            label
                .repsText(.button)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Theme.Spacing.l)
                .frame(minHeight: Theme.Size.buttonHeight)
                .background(Theme.body, in: shape)
                .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        case .icon:
            label
                .foregroundStyle(Theme.muted)
                .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
        case .bare:
            label
        }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var repsPrimary: PressableButtonStyle { PressableButtonStyle(kind: .primary) }
    static var repsPlain: PressableButtonStyle { PressableButtonStyle(kind: .plain) }
    static var repsIcon: PressableButtonStyle { PressableButtonStyle(kind: .icon) }
    static var repsBare: PressableButtonStyle { PressableButtonStyle(kind: .bare) }
    static func reps(_ kind: PressableButtonStyle.Kind, haptic: PressHaptic) -> PressableButtonStyle {
        PressableButtonStyle(kind: kind, haptic: haptic)
    }
}
