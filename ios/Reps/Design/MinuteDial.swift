import SwiftUI

/// A horizontal ruler of minutes under a fixed needle. Drag or fling it; it settles on a whole
/// minute and ticks in the hand at each one it passes, harder on every fifth. Built on a scroll
/// view, so it has the system's momentum and never fights the page scroll.
struct MinuteDial: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var majorEvery = 5
    var labelEvery = 5
    var accessibilityTitle = "Minutes"
    /// Called when the ruler comes to rest.
    var onSettle: () -> Void = {}

    @State private var scroll: ScrollPosition
    /// The minute under the needle right now.
    @State private var shown: Int
    /// Where a programmatic spin (stepper, preset) is heading; the value is already there.
    @State private var target: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var labelHeight: CGFloat = 16

    private static let tickSpacing: CGFloat = 10
    private static let tickMinor: CGFloat = 10
    private static let tickMajor: CGFloat = 20
    private static let needle: CGFloat = 30
    /// Longer rulers (a day of minutes) build their ticks lazily.
    private static let lazyAbove = 500

    init(value: Binding<Int>, range: ClosedRange<Int>, majorEvery: Int = 5, labelEvery: Int = 5,
         accessibilityTitle: String = "Minutes", onSettle: @escaping () -> Void = {}) {
        _value = value
        self.range = range
        self.majorEvery = majorEvery
        self.labelEvery = labelEvery
        self.accessibilityTitle = accessibilityTitle
        self.onSettle = onSettle
        let start = min(range.upperBound, max(range.lowerBound, value.wrappedValue))
        _shown = State(initialValue: start)
        _scroll = State(initialValue: ScrollPosition(x: Self.offset(for: start, in: range)))
    }

    private static func offset(for minute: Int, in range: ClosedRange<Int>) -> CGFloat {
        CGFloat(min(range.upperBound, max(range.lowerBound, minute)) - range.lowerBound) * tickSpacing
    }

    var body: some View {
        GeometryReader { proxy in
            // Spacers rather than content margins, so offset 0 is exactly the first minute under the needle.
            let inset = max(0, (proxy.size.width - Self.tickSpacing) / 2)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    Color.clear.frame(width: inset, height: 1)
                    if range.count > Self.lazyAbove {
                        LazyHStack(alignment: .top, spacing: 0) { ticks }
                    } else {
                        ticks
                    }
                    Color.clear.frame(width: inset, height: 1)
                }
            }
            .scrollIndicators(.hidden)
            .scrollPosition($scroll)
            .scrollTargetBehavior(DialDetents(spacing: Self.tickSpacing))
            .onScrollGeometryChange(for: Int.self) { geometry in
                range.lowerBound + Int((geometry.contentOffset.x / Self.tickSpacing).rounded())
            } action: { _, minute in
                passed(min(range.upperBound, max(range.lowerBound, minute)))
            }
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .idle:
                    target = nil
                    onSettle()
                case .tracking, .interacting:
                    target = nil
                default:
                    break
                }
            }
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Theme.stage, location: 0.22),
                                       .init(color: Theme.stage, location: 0.78), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .frame(height: Self.needle + Theme.Spacing.xs + labelHeight)
        .overlay(alignment: .top) {
            Capsule()
                .fill(Theme.inkBright)
                .frame(width: Theme.Stroke.focus, height: Self.needle)
                .allowsHitTesting(false)
        }
        .onAppear { scroll.scrollTo(x: Self.offset(for: value, in: range)) }
        .onChange(of: value) { _, minute in
            guard minute != shown, range.contains(minute) else { return }
            target = minute
            withAnimation(reduceMotion ? nil : Theme.Motion.reflow) {
                scroll.scrollTo(x: Self.offset(for: minute, in: range))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue("\(value) minutes")
        .accessibilityAdjustableAction { direction in nudge(direction == .increment ? 1 : -1) }
        .accessibilityAction(named: "Add 5 minutes") { nudge(5) }
        .accessibilityAction(named: "Remove 5 minutes") { nudge(-5) }
    }

    private var ticks: some View {
        ForEach(Array(range), id: \.self) { tick($0) }
    }

    private func nudge(_ delta: Int) {
        let next = min(range.upperBound, max(range.lowerBound, value + delta))
        guard next != value else { return }
        value = next
        Haptics.shared.stepTick()
        onSettle()
    }

    private func passed(_ minute: Int) {
        guard minute != shown else { return }
        shown = minute
        if let target {
            if minute == target { self.target = nil }
            return
        }
        value = minute
        Haptics.shared.stepTick(intensity: minute % majorEvery == 0 ? 0.9 : 0.35)
    }

    private func tick(_ minute: Int) -> some View {
        let major = minute % majorEvery == 0
        return VStack(spacing: Theme.Spacing.xs) {
            Rectangle()
                .fill(major ? Theme.muted : Theme.borderStrong)
                .frame(width: Theme.Stroke.hairline, height: major ? Self.tickMajor : Self.tickMinor)
                .frame(height: Self.needle, alignment: .top)
            if minute % labelEvery == 0 {
                Text("\(minute)")
                    .repsText(.caption)
                    .monospacedDigit()
                    .foregroundStyle(minute == value ? Theme.inkBright : Theme.muted)
                    .fixedSize()
                    .frame(width: Self.tickSpacing)
            }
        }
        .frame(width: Self.tickSpacing, alignment: .top)
    }
}

/// Rests the dial on whole minutes while keeping the fling's momentum.
private struct DialDetents: ScrollTargetBehavior {
    let spacing: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.x = (target.rect.origin.x / spacing).rounded() * spacing
    }
}
