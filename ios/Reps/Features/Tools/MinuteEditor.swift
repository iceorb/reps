import SwiftUI

/// Minutes picker shared by the timer length and daily goal editors: rolling numerals between
/// hold-to-repeat steppers, the dial, and preset chips. Edits a draft and commits when a
/// gesture lands, so the stores are not written on every tick.
struct MinuteEditor: View {
    let initial: Int
    let range: ClosedRange<Int>
    let presets: [Int]
    let unit: String
    let title: String
    var labelEvery = 5
    let commit: (Int) -> Void

    @State private var draft: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initial: Int, range: ClosedRange<Int>, presets: [Int], unit: String, title: String, labelEvery: Int = 5,
         commit: @escaping (Int) -> Void) {
        self.initial = initial
        self.range = range
        self.presets = presets
        self.unit = unit
        self.title = title
        self.labelEvery = labelEvery
        self.commit = commit
        _draft = State(initialValue: min(range.upperBound, max(range.lowerBound, initial)))
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.s) {
                HoldStepper(icon: .minus, label: "One minute less", step: { nudge(-1) }, onRelease: { commit(draft) })
                    .disabled(draft <= range.lowerBound)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs + 1) {
                    Text("\(draft)")
                        .repsText(.numeralLarge)
                        .foregroundStyle(Theme.inkBright)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(draft)))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: draft)
                    Text(unit).repsText(.label).foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                HoldStepper(icon: .plus, label: "One minute more", step: { nudge(1) }, onRelease: { commit(draft) })
                    .disabled(draft >= range.upperBound)
            }
            .fixedSize(horizontal: false, vertical: true)
            MinuteDial(value: $draft, range: range, labelEvery: labelEvery, accessibilityTitle: title) { commit(draft) }
            ViewThatFits(in: .horizontal) {
                chips
                ScrollView(.horizontal) { chips }.scrollIndicators(.hidden)
            }
        }
        .onDisappear { commit(draft) }
    }

    private var chips: some View {
        HStack(spacing: Theme.Spacing.xs + 2) {
            ForEach(presets, id: \.self) { minutes in
                Chip(title: "\(minutes)", isSelected: draft == minutes) {
                    draft = minutes
                    commit(minutes)
                }
                .accessibilityLabel("\(minutes) minutes")
            }
        }
    }

    private func nudge(_ delta: Int) -> Bool {
        let next = draft + delta
        guard range.contains(next) else { return false }
        draft = next
        Haptics.shared.stepTick(intensity: next % 5 == 0 ? 0.9 : 0.45)
        return next != range.lowerBound && next != range.upperBound
    }
}
