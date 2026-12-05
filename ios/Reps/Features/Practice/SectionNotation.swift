import SwiftUI

/// The same reader serves the practice card and its expanded sheet.
struct SectionNotation: View {
    let song: Song
    let sectionIndex: Int
    let score: TabScore
    @Environment(PracticePlayback.self) private var playback
    @Binding var inkSection: Int?
    @State private var inkTool = TabInkTool.pen
    var style: UIFont.TextStyle = .footnote
    var zoom: CGFloat = 1

    @AppStorage("practiceShowsTab") private var showsTab = false
    @State private var opensPDF = false

    var body: some View {
        let guide = StarterCatalog.chordGuide(for: song, section: sectionIndex)
        let chart = DailyDrill.isCourse(song.id) ? nil : ChordSheet(score: score, guide: guide)
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if let chart {
                Picker("Notation", selection: $showsTab) {
                    Text(chart.hasLyrics ? "Chords & lyrics" : "Chords").tag(false)
                    Text(score.systems.isEmpty ? "Original" : "Guitar tab").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if UIDevice.current.userInterfaceIdiom == .pad, !score.systems.isEmpty {
                pencilControls
            }
            if let chart, !showsTab {
                ChordSheetView(sheet: chart)
            } else if score.systems.isEmpty {
                if score.isEmpty {
                    Text("This section has no notation.").repsText(.callout).foregroundStyle(Theme.muted)
                } else {
                    VerbatimTab(text: song.sections[safe: sectionIndex]?.text ?? "", style: style)
                }
            } else {
                // The lyric sheet and guitar accompaniment share one playable section.
                let tab = guide == nil && chart?.hasLyrics == true
                    ? TabScore(blocks: score.systems.map(TabBlock.system)) : score
                if tab.systems.contains(where: { $0.strings.contains { $0.notes.contains(where: \.isMuted) } }) {
                    Text("X = muted hit. Rest a finger lightly on the string, then strike it.")
                        .repsText(.caption).foregroundStyle(Theme.muted)
                }
                TabScoreView(score: tab, section: sectionIndex, selected: sectionIndex == (playback.soundingSection ?? song.currentSectionIndex),
                             zoom: zoom, annotationSong: song, inkTool: inkSection == sectionIndex ? inkTool : nil)
            }
            if sectionIndex == song.currentSectionIndex, let tutorial = StarterCatalog.tutorialURL(for: song) {
                Link(destination: tutorial) { Label("Watch the guitar lesson", systemImage: "play.rectangle") }
                    .buttonStyle(.repsPlain)
            }
            if sectionIndex == song.currentSectionIndex, let url = StarterCatalog.referencePDF(for: song) {
                Button(referenceTitle, systemImage: "doc.richtext") { opensPDF = true }
                    .buttonStyle(.repsPlain)
                    .fullScreenCover(isPresented: $opensPDF) { TabDocumentViewer(url: url, title: song.title) }
            }
            let inlineBars = chart != nil && !showsTab ? 0 : score.systems.reduce(0) { $0 + $1.barColumns.count + 1 }
            SectionAnnotationsView(song: song, sectionIndex: sectionIndex, inlineBarCount: inlineBars)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: showsTab) { _, visible in
            if !visible && inkSection == sectionIndex { inkSection = nil }
        }
    }

    private var referenceTitle: String {
        if DailyDrill.isCourse(song.id) { return "Open Carcassi method booklet" }
        switch song.id {
        case "about-you-the-1975": return "Open video tab screenshots"
        case "about-you-easy": return "Open easy practice sheet (PDF)"
        default: return "Open original score (PDF)"
        }
    }

    @ViewBuilder private var pencilControls: some View {
        if inkSection == sectionIndex {
            HStack {
                Picker("Apple Pencil tool", selection: $inkTool) {
                    Label("Pen", systemImage: "pencil.tip").tag(TabInkTool.pen)
                    Label("Eraser", systemImage: "eraser").tag(TabInkTool.eraser)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
                Button("Done") { inkSection = nil }
                    .buttonStyle(.repsPlain)
                    .accessibilityLabel("Finish handwriting")
            }
        } else {
            Button("Write on tab", systemImage: "pencil.tip") {
                showsTab = true
                inkTool = .pen
                inkSection = sectionIndex
            }
            .buttonStyle(.repsPlain)
            .accessibilityHint("Write directly on the strings with Apple Pencil.")
        }
    }
}

private struct ChordSheetView: View {
    let sheet: ChordSheet

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            ForEach(Array(sheet.lines.enumerated()), id: \.offset) { _, line in
                let hasWords = line.contains { $0.contains { !$0.lyric.isEmpty } }
                let hasChords = line.contains { $0.contains { $0.chord != nil } }
                FlowLayout(spacing: hasWords ? 4 : 10, lineSpacing: 6) {
                    ForEach(Array(line.enumerated()), id: \.offset) { _, word in
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(Array(word.enumerated()), id: \.offset) { _, part in
                                VStack(alignment: .leading, spacing: 3) {
                                    if hasChords {
                                        Text(part.chord ?? " ")
                                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                                            .foregroundStyle(Theme.inkBright)
                                            .padding(.horizontal, part.chord == nil ? 0 : 4)
                                            .padding(.vertical, 2)
                                            .background(part.chord == nil ? Color.clear : Theme.track,
                                                        in: RoundedRectangle(cornerRadius: 4))
                                    }
                                    if hasWords {
                                        Text(part.lyric.isEmpty ? " " : part.lyric)
                                            .font(.body).foregroundStyle(Theme.ink)
                                    }
                                }
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line.map { word in
                    word.map { part in part.chord.map { "\($0), " + part.lyric } ?? part.lyric }.joined()
                }.joined(separator: " "))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
