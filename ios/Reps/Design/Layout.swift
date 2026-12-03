import SwiftUI

/// Width class of the container a screen actually has (window, split pane or Stage Manager
/// window), never the device. Thresholds live in `Theme.Layout`.
enum LayoutClass: Int, Comparable, Sendable {
    /// Phone and narrow split panes: one column.
    case compact
    /// Half-screen iPad, landscape phone: two columns.
    case regular
    /// Full iPad and large windows: the web's desktop arrangement.
    case wide

    init(width: CGFloat) {
        self = width >= Theme.Layout.wideMinWidth ? .wide : width >= Theme.Layout.regularMinWidth ? .regular : .compact
    }

    var gutter: CGFloat {
        switch self {
        case .compact: Theme.Layout.gutterCompact
        case .regular: Theme.Layout.gutterRegular
        case .wide: Theme.Layout.gutterWide
        }
    }

    var isCompact: Bool { self == .compact }

    static func < (lhs: LayoutClass, rhs: LayoutClass) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension EnvironmentValues {
    @Entry var layoutClass: LayoutClass = .compact
    /// Width of the content container the layout class was computed from.
    @Entry var containerWidth: CGFloat = 390
    /// Room the system's window controls take in the top-leading corner of an iPad window; zero full screen.
    @Entry var windowControlsInset: CGSize = .zero
}

extension View {
    /// Measures this view's width and publishes `layoutClass` / `containerWidth` to its content.
    /// Class changes animate so screens reflow smoothly while a split divider is dragged.
    func measuresLayoutClass() -> some View { modifier(LayoutClassReader()) }

    /// Centres content, caps it at `Theme.Layout.maxContentWidth` and applies the class gutter.
    func readableContent(maxWidth: CGFloat = Theme.Layout.maxContentWidth) -> some View {
        modifier(ReadableContent(maxWidth: maxWidth))
    }
}

private struct LayoutClassReader: ViewModifier {
    @State private var width: CGFloat = 0
    @State private var windowControls = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let measured = width > 0 ? width : 390
        content
            .environment(\.layoutClass, LayoutClass(width: measured))
            .environment(\.containerWidth, measured)
            .environment(\.windowControlsInset, windowControls)
            .onGeometryChange(for: CGSize.self, of: { $0.containerCornerInsets.topLeading }) { windowControls = $0 }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { newWidth in
                let crossesClass = LayoutClass(width: newWidth) != LayoutClass(width: width)
                if crossesClass, width > 0, !reduceMotion {
                    withAnimation(Theme.Motion.reflow) { width = newWidth }
                } else {
                    width = newWidth
                }
            }
    }
}

private struct ReadableContent: ViewModifier {
    let maxWidth: CGFloat
    @Environment(\.layoutClass) private var layoutClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: maxWidth)
            .padding(.horizontal, layoutClass.gutter)
            .frame(maxWidth: .infinity)
    }
}

/// Two columns on regular/wide, one stacked column on compact. Children, in order:
/// 1. primary (left, flexible), 2. secondary (right, `ratio` of the width, at least `minSecondary`),
/// 3+. primary footers stacked under the primary column. Stacked order is 1, 2, 3…, which is
/// the web's phone order. With `secondaryLeads` the secondary column is the first child instead,
/// so it leads when stacked (the practice room: tools, tab viewer, notes). Identity is kept
/// across the switch, so state and timers survive a reflow.
struct AdaptiveColumns<Content: View>: View {
    var ratio: CGFloat = Theme.Layout.secondaryColumnRatio
    var minSecondary: CGFloat = Theme.Layout.secondaryColumnMin
    var spacing: CGFloat = Theme.Spacing.cardGap
    /// Force stacking below this class (default: stack only on compact).
    var stackBelow: LayoutClass = .regular
    var secondaryLeads = false
    @ViewBuilder var content: Content

    @Environment(\.layoutClass) private var layoutClass

    var body: some View {
        ColumnsLayout(stacked: layoutClass < stackBelow, ratio: ratio, minSecondary: minSecondary, spacing: spacing,
                      secondaryIndex: secondaryLeads ? 0 : 1) {
            content
        }
    }
}

extension View {
    /// Keeps a column in view while its taller neighbour scrolls: once its top would pass
    /// `inset` below the scroll view's safe top it rides along, for at most `travel` points.
    /// A column too tall for the viewport (a phone on its side, very large type) is not pinned:
    /// pinned, its lower controls would sit off screen or under the floating bars for the
    /// whole scroll.
    func pinnedWhileScrolling(travel: CGFloat, inset: CGFloat) -> some View {
        visualEffect { content, proxy in
            let top = proxy.frame(in: .scrollView).minY
            let room = (proxy.bounds(of: .scrollView)?.height ?? .infinity) - Theme.Size.floatingChrome
            let fits = proxy.size.height + inset <= room
            return content.offset(y: fits ? min(max(0, inset - top), max(0, travel)) : 0)
        }
    }
}

/// The layout behind `AdaptiveColumns`.
struct ColumnsLayout: Layout {
    var stacked: Bool
    var ratio: CGFloat
    var minSecondary: CGFloat
    var spacing: CGFloat
    /// Which child takes the right-hand column: 1, or 0 when it should lead the stacked order.
    var secondaryIndex = 1

    private func widths(_ total: CGFloat) -> (CGFloat, CGFloat) {
        let secondary = min(total * 0.5, max(minSecondary, total * ratio))
        return (max(0, total - secondary - spacing), secondary)
    }

    private func height(of views: [LayoutSubview], width: CGFloat) -> CGFloat {
        views.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.reduce(0, +)
            + spacing * CGFloat(max(0, views.count - 1))
    }

    private func split(_ subviews: Subviews) -> (primary: [LayoutSubview], secondary: [LayoutSubview]) {
        (subviews.indices.filter { $0 != secondaryIndex }.map { subviews[$0] }, [subviews[secondaryIndex]])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        guard !stacked, subviews.count > 1 else {
            return CGSize(width: width, height: height(of: Array(subviews), width: width))
        }
        let (left, right) = widths(width)
        let columns = split(subviews)
        return CGSize(width: width, height: max(height(of: columns.primary, width: left), height(of: columns.secondary, width: right)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        func column(_ views: [LayoutSubview], x: CGFloat, width: CGFloat) {
            var y = bounds.minY
            for view in views {
                let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
                view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: size.height))
                y += size.height + spacing
            }
        }
        guard !stacked, subviews.count > 1 else {
            column(Array(subviews), x: bounds.minX, width: bounds.width)
            return
        }
        let (left, right) = widths(bounds.width)
        let columns = split(subviews)
        column(columns.primary, x: bounds.minX, width: left)
        column(columns.secondary, x: bounds.maxX - right, width: right)
    }
}

/// Left-aligned wrapping rows (CSS `flex-wrap`).
struct FlowLayout: Layout {
    var spacing: CGFloat = Theme.Spacing.s
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, rows.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + (lineSpacing ?? spacing)
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, widest, y + rowHeight)
    }
}
