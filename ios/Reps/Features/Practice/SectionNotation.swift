import SwiftUI

enum PracticeFeatures {
    /// Off: sections show the user's tab text verbatim. On: aligned systems are redrawn as a
    /// staff with a playhead (`TabScoreView`). Debug runs can flip it with `-RepsPracticeStaff 1`.
    static var drawsStaff: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "RepsPracticeStaff") { return true }
        #endif
        return false
    }
}

/// A section's notation as the practice room shows it: the text exactly as written, in the
/// fixed-pitch face, shrunk to fit the sheet where it can and scrolling sideways where it cannot.
struct SectionNotation: View {
    let song: Song
    let score: TabScore
    /// The largest size the text is shown at.
    var style: UIFont.TextStyle = .footnote
    /// Staff zoom when the drawn staff is switched on.
    var zoom: CGFloat = 1

    var body: some View {
        let text = song.sections[safe: song.currentSectionIndex]?.text ?? ""
        if PracticeFeatures.drawsStaff {
            TabScoreView(score: score, zoom: zoom)
        } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("This section has no notation.")
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VerbatimTab(text: text, style: style)
        }
    }
}

/// Tab text as written, laid out for the sheet: wide systems break at bar lines, long lines
/// shrink toward `minimumSize`, and what still does not fit scrolls with a fading edge.
struct VerbatimTab: View {
    let text: String
    var style: UIFont.TextStyle = .footnote
    @State private var overflow = Overflow()
    @State private var available: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Tab digits stay legible down to about this size.
    static let minimumSize: CGFloat = 9

    /// Point size that fits the longest line into `width`, between `minimumSize` and `base`.
    static func fittedSize(columns: Int, width: CGFloat, base: CGFloat) -> CGFloat {
        guard width > 0, columns > 0 else { return base }
        let floor = min(base, minimumSize)
        func lineWidth(_ size: CGFloat) -> CGFloat {
            ("0" as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: size, weight: .regular)]).width * CGFloat(columns)
        }
        // Glyph widths do not scale exactly with size, so step down until the line really fits.
        var size = min(base, (base * width / lineWidth(base) * 10).rounded(.down) / 10)
        while size > floor, lineWidth(size) > width { size -= 0.1 }
        return max(floor, (size * 10).rounded() / 10)
    }

    /// The text as shown: systems broken at bar lines to the sheet's width, then sized to fit.
    private var layout: (text: String, size: CGFloat) {
        // Reading `typeSize` re-runs this when the text size setting changes.
        _ = typeSize
        let base = UIFont.preferredFont(forTextStyle: style).pointSize
        guard available > 0 else { return (text, base) }
        // Break lines for a slightly smaller face than the largest, so more measures share a line.
        let comfortable = max(Self.minimumSize, base * 0.82)
        let advance = ("0" as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: comfortable, weight: .regular)]).width
        let shown = TabReader.wrap(text, columns: max(24, Int(available / advance)))
        let columns = shown.split(separator: "\n", omittingEmptySubsequences: false).map(\.count).max() ?? 0
        return (shown, Self.fittedSize(columns: columns, width: available, base: base))
    }

    private struct Overflow: Equatable {
        var leading = false
        var trailing = false
    }

    var body: some View {
        let layout = layout
        ScrollView(.horizontal) {
            Text(layout.text)
                .font(.system(size: layout.size, design: .monospaced))
                .lineSpacing(PracticeMetrics.Staff.textLineSpacing)
                .foregroundStyle(Theme.ink)
                .fixedSize()
                .textSelection(.enabled)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { available = $0 }
        .onScrollGeometryChange(for: Overflow.self) { geometry in
            Overflow(leading: geometry.contentOffset.x > 1,
                     trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1)
        } action: { _, value in
            overflow = value
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [Theme.stage.opacity(overflow.leading ? 0 : 1), Theme.stage], startPoint: .leading, endPoint: .trailing)
                    .frame(width: PracticeMetrics.Staff.edgeFade)
                Theme.stage
                LinearGradient(colors: [Theme.stage, Theme.stage.opacity(overflow.trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: PracticeMetrics.Staff.edgeFade)
            }
        }
        .animation(.easeOut(duration: 0.2), value: overflow)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
