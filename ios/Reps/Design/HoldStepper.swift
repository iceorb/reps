import SwiftUI

/// A − / + key that steps once on touch-down and then repeats, accelerating, while held
/// (web `.pt-step`). `step` returns false at a limit, which ends the run.
struct HoldStepper: View {
    let icon: RepsIcon
    let label: String
    let step: () -> Bool
    /// Called once when the finger lifts, to persist the result of the run.
    var onRelease: () -> Void = {}

    @State private var run: Task<Void, Never>?
    /// The press already stepped, so the tap that ends it must not step again.
    @State private var steppedOnPress = false
    @State private var pressCount = 0
    /// When a tap stepped without a press being seen first (VoiceOver, keyboard, a very quick tap).
    @State private var tapSteppedAt = Date.distantPast

    private static let tapWindow: TimeInterval = 0.3

    var body: some View {
        Button {
            if steppedOnPress {
                steppedOnPress = false
            } else {
                tapSteppedAt = Date()
                _ = step()
                onRelease()
            }
        } label: {
            RepsIconView(icon, size: 15)
        }
        .buttonStyle(HoldStepperStyle(pressChanged: pressChanged))
        .accessibilityLabel(label)
        .onDisappear { run?.cancel() }
    }

    private func pressChanged(_ pressed: Bool) {
        run?.cancel()
        guard pressed else {
            onRelease()
            // A press that slides off never reaches the action; forget it unless another began.
            let count = pressCount
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.tapWindow) {
                if pressCount == count { steppedOnPress = false }
            }
            return
        }
        // A quick tap can report its press after its action has already stepped.
        guard Date().timeIntervalSince(tapSteppedAt) > Self.tapWindow else { return }
        pressCount += 1
        steppedOnPress = true
        guard step() else { return }
        run = Task {
            try? await Task.sleep(for: .seconds(Theme.Motion.holdRepeatDelay))
            var interval = Theme.Motion.holdRepeatStart
            while !Task.isCancelled, step() {
                try? await Task.sleep(for: .seconds(interval))
                interval = max(Theme.Motion.holdRepeatFloor, interval * Theme.Motion.holdRepeatDecay)
            }
        }
    }
}

private struct HoldStepperStyle: ButtonStyle {
    let pressChanged: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.chip + 1, style: .continuous)
        configuration.label
            .foregroundStyle(Theme.ink)
            .frame(width: Theme.Size.stepButton, height: Theme.Size.stepButton)
            .background(Theme.panelRaised, in: shape)
            .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
            .opacity(isEnabled ? 1 : 0.37)
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
            .padding(-(Theme.Size.minTouch - Theme.Size.stepButton) / 2)
            .hoverEffect(.highlight)
            .pressResponse(configuration.isPressed, haptic: .none)
            .onChange(of: configuration.isPressed) { _, pressed in
                if isEnabled || !pressed { pressChanged(pressed) }
            }
    }
}
