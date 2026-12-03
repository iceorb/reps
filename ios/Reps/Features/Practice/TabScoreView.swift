import SwiftUI

/// Scroll target for a system, by its position among the section's systems.
struct TabSystemID: Hashable {
    let index: Int
}

/// A section drawn system by system, with the raw text between systems kept as text
/// (web `.fr-tab-score`).
struct TabScoreView: View {
    let score: TabScore
    var zoom: CGFloat = 1
    var paper: Color = Theme.tabPaper
    @Environment(\.layoutClass) private var layoutClass

    var body: some View {
        if score.isEmpty {
            Text("This section has no notation.")
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let gap = (layoutClass.isCompact ? PracticeMetrics.Staff.systemGapCompact : PracticeMetrics.Staff.systemGap) * zoom
            let ordinals = systemOrdinals
            let count = score.systems.count
            VStack(alignment: .leading, spacing: gap) {
                ForEach(Array(score.blocks.enumerated()), id: \.offset) { offset, block in
                    switch block {
                    case .system(let system):
                        TabSystemView(system: system, index: ordinals[offset], count: count, zoom: zoom, paper: paper)
                            .id(TabSystemID(index: ordinals[offset]))
                    case .text(let text):
                        ScrollView(.horizontal) {
                            Text(text)
                                .font(Typography.tabText)
                                .lineSpacing(PracticeMetrics.Staff.textLineSpacing)
                                .foregroundStyle(Theme.ink)
                                .fixedSize()
                                .textSelection(.enabled)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// For each block, how many systems come before it.
    private var systemOrdinals: [Int] {
        var seen = 0
        return score.blocks.map { block in
            defer { if case .system = block { seen += 1 } }
            return seen
        }
    }
}

/// Holds a score: grows with it up to `maxHeight`, scrolls beyond that (web `#score`), and
/// brings the system under the cursor into view while it plays.
struct ScoreScroller<Content: View>: View {
    /// nil fills the space offered (focus mode).
    var maxHeight: CGFloat?
    @ViewBuilder var content: Content
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if let maxHeight {
                    ViewThatFits(in: .vertical) {
                        content
                        ScrollView { content }
                    }
                    .frame(maxHeight: maxHeight, alignment: .top)
                } else {
                    ScrollView { content }
                }
            }
            .onChange(of: playback.activeSystem) { _, system in
                guard let system else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                    proxy.scrollTo(TabSystemID(index: system), anchor: .center)
                }
            }
        }
    }
}
