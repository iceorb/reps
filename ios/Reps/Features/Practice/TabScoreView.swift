import SwiftUI

/// Scroll target for a system, by its position among the section's systems.
struct TabSystemID: Hashable {
    let section: Int
    let index: Int
}

/// A section drawn system by system, with the raw text between systems kept as text
/// (web `.fr-tab-score`).
struct TabScoreView: View {
    let score: TabScore
    var section = 0
    var selected = true
    var zoom: CGFloat = 1
    var paper: Color = Theme.tabPaper
    var annotationSong: Song?
    var inkTool: TabInkTool?
    @Environment(LibraryStore.self) private var store
    @State private var draft: SongAnnotation?
    @Environment(\.layoutClass) private var layoutClass

    var body: some View {
        if score.isEmpty {
            Text("This section has no notation.")
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let gap = (layoutClass.isCompact ? PracticeMetrics.Staff.systemGapCompact : PracticeMetrics.Staff.systemGap) * zoom
            let positions = systemPositions
            let notes = annotationSong.map { song in
                (song.annotations ?? []).filter { $0.bar != nil && $0.resolvedSection(in: song) == section }
            } ?? []
            let count = score.systems.count
            VStack(alignment: .leading, spacing: gap) {
                ForEach(Array(score.blocks.enumerated()), id: \.offset) { offset, block in
                    switch block {
                    case .system(let system):
                        let position = positions[offset]
                        let bars = position.firstBar...(position.firstBar + system.barColumns.count)
                        let key = annotationSong?.inkKey(section: section, firstBar: position.firstBar)
                        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                            TabSystemView(system: system, index: position.ordinal, count: count, selected: selected,
                                          zoom: zoom, paper: paper, firstBar: position.firstBar,
                                          inkData: key.flatMap { annotationSong?.staffInk?[$0] },
                                          inkTool: inkTool, saveInk: { data in
                                guard let key, let id = annotationSong?.id else { return }
                                store.updateSong(id) { $0.setStaffInk(data, for: key) }
                            }, onBarTap: annotationSong.map { song in
                                { bar in
                                    guard let name = song.annotationSections[safe: section] else { return }
                                    draft = SongAnnotation(sectionName: name, sectionIndex: section, bar: position.firstBar + bar, text: "")
                                }
                            })
                            ForEach(notes.filter { $0.bar.map(bars.contains) == true }) { note in
                                AnnotationRow(note: note, includesSection: false) { draft = note }
                            }
                        }
                        .id(TabSystemID(section: section, index: position.ordinal))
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
            .sheet(item: $draft) { note in
                if let annotationSong { AnnotationEditor(song: annotationSong, note: note) }
            }
        }
    }

    private var systemPositions: [(ordinal: Int, firstBar: Int)] {
        var ordinal = 0, firstBar = 1
        return score.blocks.map { block in
            let position = (ordinal, firstBar)
            if case .system(let system) = block {
                ordinal += 1
                firstBar += system.barColumns.count + 1
            }
            return position
        }
    }
}

/// IDs are distinct from section chips and the other nested scroll views.
struct SheetSectionAnchor: Hashable {
    let songID: String
    let section: Int
}

/// The ordinary reader participates in the page's scroll. Focus mode supplies its own scroll view.
struct ContinuousSongSheet: View {
    let song: Song
    var expanded = false
    var zoom: CGFloat = 1
    var jumpRequest = 0
    @State private var followsPlayback = true
    @State private var inkSection: Int?
    @Environment(PracticePlayback.self) private var playback
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if expanded {
            ScrollViewReader { proxy in
                ScrollView { contents }
                    .onScrollPhaseChange { _, phase in
                        if phase == .interacting { followsPlayback = false }
                    }
                    .onAppear {
                        if song.currentSectionIndex > 0 {
                            proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: song.currentSectionIndex), anchor: .top)
                        }
                    }
                    .onChange(of: jumpRequest) {
                        proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: song.currentSectionIndex), anchor: .top)
                    }
                    .onChange(of: playback.isPlaying) { _, playing in
                        if playing { followsPlayback = true }
                    }
                    .onChange(of: playback.activeSystem) { _, system in
                        guard followsPlayback, inkSection == nil, let system, let index = playback.soundingSection else { return }
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
                            proxy.scrollTo(TabSystemID(section: index, index: system), anchor: .center)
                        }
                    }
            }
        } else {
            contents
        }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            if expanded { Text(song.title).repsText(.eyebrow).foregroundStyle(Theme.muted) }
            ForEach(song.sections.indices, id: \.self) { offset in
                section(offset)
                    .onGeometryChange(for: Bool.self) { geometry in
                        let frame = geometry.frame(in: .scrollView)
                        let line: CGFloat = expanded ? 20 : 60
                        return frame.minY <= line && frame.maxY > line
                    } action: { visible in
                        if visible && (expanded || !playback.isFocused) { select(offset) }
                    }
            }
            if song.sections.isEmpty {
                Text("This song has no sections.").repsText(.callout).foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, Theme.Spacing.m)
        .padding(.horizontal, expanded ? Theme.Spacing.xl : Theme.Spacing.l)
    }

    private func select(_ index: Int) {
        guard store.song(id: song.id)?.currentSectionIndex != index else { return }
        _ = store.updateSong(song.id) { $0.lastSection = index }
    }

    private func section(_ index: Int) -> some View {
        let prepared = playback.preparedSection(for: song, index: index)
        let selected = song.currentSectionIndex == index
        let name = song.sections[index].name
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if index > 0 { PracticeRule() }
            Button {
                select(index)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(SheetCaption.counter(index, of: song.sections.count)).repsText(.eyebrow).foregroundStyle(Theme.muted)
                        Text(name).repsText(expanded ? .pageTitle : .title).foregroundStyle(Theme.inkBright)
                    }
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.muted) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.repsBare)
            .id(SheetSectionAnchor(songID: song.id, section: index))
            .accessibilityLabel("Select " + name)
            .accessibilityAddTraits(selected ? .isSelected : [])
            SectionNotation(song: song, sectionIndex: index, score: prepared.score, inkSection: $inkSection, style: expanded ? .body : .footnote, zoom: zoom)
        }
    }
}
