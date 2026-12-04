import SwiftUI

/// Tab viewer: section chips, the score sheet, playback transport, chord fingerings and the
/// "hear the recording" note (web `#tab-viewer`). The expand button opens focus mode.
struct TabViewerCard: View {
    let song: Song
    @Environment(LibraryStore.self) private var store
    @Environment(PracticePlayback.self) private var playback
    @Namespace private var zoom
    @State private var isFocused = false
    @State private var jumpRequest = 0

    private typealias M = PracticeMetrics.Viewer
    private static let zoomSource = "tab-viewer"

    var body: some View {
        let index = playback.playingSection ?? song.currentSectionIndex
        let score = playback.tabScore(for: song)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Card(padding: EdgeInsets()) {
            VStack(alignment: .leading, spacing: 0) {
                header
                if song.kind == .text, !song.sections.isEmpty {
                    SectionChips(sections: song.sections, selected: index, select: select)
                        .padding(.bottom, Theme.Spacing.l)
                }
                PracticeRule()
                if song.kind == .text {
                    VStack(alignment: .leading, spacing: 0) {
                        if let section = song.sections[safe: index] {
                            Text((playback.playingSection != nil ? "Playing through · " : "Playback · ") + section.name)
                                .repsText(.caption).foregroundStyle(Theme.muted)
                                .padding(.top, Theme.Spacing.s)
                        }
                        PlaybackTransport(song: song)
                    }
                        .padding(.horizontal, M.sectionInsets.leading)
                        .padding(.vertical, Theme.Spacing.xs)
                    PracticeRule()
                }
                sheet(index: index)
                if song.kind == .text {
                    let guide = ChordSheet(score: score, guide: StarterCatalog.chordGuide(for: song, section: index))
                    let chords = Fingerings.diagrams(for: guide?.chordNames ?? score.chordNames, tuning: song.tuning)
                    if !chords.isEmpty {
                        PracticeRule()
                        ChordFingeringsView(chords: chords, capo: song.capo, sounding: playback.soundingChord)
                            .padding(M.sectionInsets)
                    }
                }
                if let recording = Artwork.recordingTracks[song.id] {
                    PracticeRule()
                    ArrangementNote(recording: recording, showsAccompanimentLabel: ["hey-jude-the-beatles", "seasons-wave-to-earth",
                                                  "watchtower-jimi-hendrix"].contains(song.id))
                        .padding(M.sectionInsets)
                }
            }
        }
        .clipShape(shape)
        .matchedTransitionSource(id: Self.zoomSource, in: zoom)
        .fullScreenCover(isPresented: $isFocused) {
            Group {
                // A PDF opens in the document viewer: zoom, page stepper, thumbnails.
                if song.kind == .pdf, let url = store.pdfURL(for: song) {
                    TabDocumentViewer(url: url, title: song.title)
                } else {
                    TabFocusView(songID: song.id)
                }
            }
            .navigationTransition(.zoom(sourceID: Self.zoomSource, in: zoom))
        }
        .onChange(of: isFocused) { _, open in
            if !open { playback.isFocused = false }
        }
        .task {
            #if DEBUG
            if let delay = PracticeDebug.focusDelay {
                try? await Task.sleep(for: .seconds(delay))
                openFocus()
            }
            #endif
        }
    }

    private var header: some View {
        SectionHeader(title: "Song sheet", icon: .tab) {
            Button(action: openFocus) { RepsIconView(.expand, size: 17) }
                .buttonStyle(.repsIcon)
                .accessibilityLabel("Expand tab viewer")
        }
        .padding(.leading, M.sectionInsets.leading)
        .padding(.trailing, Theme.Spacing.s)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s + 2)
    }

    private func sheet(index: Int) -> some View {
        VStack(alignment: .leading, spacing: M.captionGap) {
            if song.kind == .pdf {
                SheetCaption(song: song, index: index)
                PDFTabPanel(song: song, onOpen: openFocus)
            } else {
                ContinuousSongSheet(song: song, jumpRequest: jumpRequest)
                    .frame(height: M.maxScoreHeight)
            }
        }
        .padding(song.kind == .pdf ? M.sheetInsets : EdgeInsets())
        .background(Theme.tabPaper)
        .clipped()
    }

    private func openFocus() {
        // Marked before the cover goes up so playback carries straight into focus mode.
        if song.kind == .text { playback.isFocused = true }
        isFocused = true
    }

    private func select(_ offset: Int) {
        playback.stop()
        if offset == song.currentSectionIndex { jumpRequest += 1 }
        else { _ = store.updateSong(song.id) { $0.lastSection = offset } }
    }
}

/// Section name and "Section 01 / 02" (web `.sheet-caption`).
struct SheetCaption: View {
    let song: Song
    let index: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                name
                Spacer(minLength: 0)
                counter
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                name
                counter
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var name: some View {
        Text(song.kind == .pdf ? "PDF tab" : song.sections[safe: index]?.name ?? "Tab")
            .repsText(.bodyStrong)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var counter: some View {
        if song.kind == .text, !song.sections.isEmpty {
            Text(Self.counter(index, of: song.sections.count))
                .repsText(.eyebrow)
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .accessibilityLabel("Section \(index + 1) of \(song.sections.count)")
        }
    }

    static func counter(_ index: Int, of count: Int) -> String {
        String(format: "Section %02d / %02d", index + 1, count)
    }
}

/// The section list (web `#section-list`): a scrolling row of chips that keeps the chosen
/// one in view.
struct SectionChips: View {
    let sections: [TabSection]
    let selected: Int
    var select: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.xs + 1) {
                    ForEach(Array(sections.enumerated()), id: \.offset) { offset, section in
                        Chip(title: section.name, isSelected: offset == selected) { select(offset) }
                            .id(offset)
                    }
                }
                .padding(.horizontal, PracticeMetrics.Viewer.sectionInsets.leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: selected) { _, value in
                withAnimation(reduceMotion ? nil : Theme.Motion.reflow) { proxy.scrollTo(value, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Song sections")
    }
}

/// "Simplified guitar accompaniment · Hear it on Spotify" (web `#arrangement-info`).
struct ArrangementNote: View {
    let recording: URL
    var showsAccompanimentLabel = true

    var body: some View {
        FlowLayout(spacing: Theme.Spacing.s + 1, lineSpacing: Theme.Spacing.xxs) {
            if showsAccompanimentLabel {
                Text("Simplified guitar accompaniment")
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
            }
            Link(destination: recording) {
                Text("Hear it on Spotify")
                    .repsText(.caption)
                    .underline()
                    .foregroundStyle(Theme.inkBright)
            }
            .buttonStyle(.repsBare)
            .accessibilityHint("Opens Spotify")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
