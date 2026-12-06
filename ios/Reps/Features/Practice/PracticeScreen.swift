import SwiftUI

/// Practice room (web `#practice`): header with the tuner, quick song strip, song banner, then
/// the studio grid — tab viewer and notes on the left, timer and metronome on the right;
/// when compact the timer leads: tools, viewer, notes. With nothing on the stand the same tools
/// run as free practice.
struct PracticeScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutClass) private var layoutClass
    let playback: PracticePlayback
    @State private var showingOptions = false
    @State private var showsPinnedMetronome = false
    @State private var followsScore = false
    @State private var readsFromScroll = true
    @State private var pinnedReaderSongID: String?
    @State private var viewportHeight: CGFloat = 1
    @State private var contentAfterLastHeading: CGFloat?

    private enum Anchor: Hashable {
        case banner, viewer, notes
    }

    /// Everything the player follows; a change reloads the section or retunes the tempo.
    private struct Stand: Equatable {
        var song: Song?
        var tempo: Int
    }

    var body: some View {
        @Bindable var router = router
        let song = store.song(id: router.selectedSongID)
        let stand = Stand(song: song, tempo: song.map { store.prefs.tempo(for: $0) } ?? Song.defaultBPM)
        ScrollViewReader { proxy in
            ScreenScroll {
                HStack(spacing: Theme.Spacing.s) {
                    Text("Practice").repsText(.pageTitle).foregroundStyle(Theme.inkBright)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !store.songs.isEmpty {
                        Menu {
                            Picker("Song", selection: $router.selectedSongID) {
                                Text("Free practice").tag(String?.none)
                                ForEach(ShelfSort.pins.apply(store.songs)) { choice in
                                    Text(choice.title).tag(Optional(choice.id))
                                }
                            }
                        } label: {
                            RepsIconView(.shelf).frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                        }
                        .accessibilityLabel("Choose practice song")
                    }
                    TunerButton(tuning: song.map { GuitarTuning($0.tuning) } ?? .standard)
                }
                .padding(.top, Theme.Spacing.s)
                .readableContent()
            } content: {
                if let song {
                    SongBanner(song: song, onOptions: { showingOptions = true })
                        .id(Anchor.banner)
                    AdaptiveColumns(secondaryLeads: true) {
                        VStack(spacing: Theme.Spacing.cardGap) {
                            if DailyDrill.isCourse(song.id) {
                                DailyDrillCard(song: song) { section in jump(to: section, in: song, using: proxy) }
                            }
                            SmartPracticeTimerRow(song: song)
                            metronome(for: song)
                        }
                        TabViewerCard(song: song, readsFromScroll: $readsFromScroll, readerCrossesTop: { visible in
                            if visible { pinnedReaderSongID = song.id }
                            else if pinnedReaderSongID == song.id { pinnedReaderSongID = nil }
                        }) { index in
                            jump(to: index, in: song, using: proxy)
                        }
                        .id(Anchor.viewer)
                        BackingVideoCard(song: song)
                        NotesCard(song: song) {
                            withAnimation(reduceMotion ? nil : Theme.Motion.reflow) { proxy.scrollTo(Anchor.notes, anchor: .bottom) }
                        }
                        .id(Anchor.notes)
                    }
                    .backgroundPreferenceValue(LastPhraseBounds.self) { anchor in
                        GeometryReader { grid in
                            let remaining = anchor.map { grid.size.height - grid[$0].minY }
                            Color.clear.onChange(of: remaining, initial: true) { _, height in
                                contentAfterLastHeading = height
                            }
                        }
                    }
                    // Let even the last heading reach the pinned row in a tall window.
                    // Any extra scroll space belongs after the notes, outside the score.
                    .padding(.bottom, contentAfterLastHeading.map {
                        max(0, viewportHeight - ContinuousSongSheet.practiceReadingLine - Theme.Spacing.xxxl - $0)
                    } ?? 0)
                    .id(song.id)
                } else {
                    AdaptiveColumns(secondaryLeads: true) {
                        VStack(spacing: Theme.Spacing.cardGap) {
                            SmartPracticeTimerRow(song: nil)
                            metronome(for: nil)
                        }
                        EmptyStand(hasSongs: !store.songs.isEmpty, browse: { router.showShelf() })
                    }
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                viewportHeight = height
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    followsScore = false
                    readsFromScroll = true
                }
            }
            .onChange(of: playback.isPlaying) { _, active in followsScore = active }
            .onChange(of: playback.soundingSection) { old, current in
                guard followsScore, old != nil, !playback.isFocused, let song, let current else { return }
                readsFromScroll = true
                proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: current), anchor: readingAnchor)
            }
            .onChange(of: playback.activeSystem) { _, system in
                guard followsScore, !playback.isFocused, let system, let index = playback.soundingSection else { return }
                readsFromScroll = true
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                    proxy.scrollTo(TabSystemID(section: index, index: system), anchor: .center)
                }
            }
            .overlay(alignment: .top) {
                pinnedControls(for: song, proxy: proxy)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let song, song.kind == .text, !song.sections.isEmpty {
                    SectionPlaybackActions(song: song)
                        .frame(maxWidth: 540)
                        .padding(.horizontal, Theme.Spacing.m)
                        .padding(.bottom, Theme.Spacing.xs)
                }
            }
            .onAppear {
                #if DEBUG
                PracticeDebug.run(store: store, router: router, playback: playback, showOptions: { showingOptions = true }) { target in
                    switch target {
                    case "banner": proxy.scrollTo(Anchor.banner, anchor: .top)
                    case "viewer": proxy.scrollTo(Anchor.viewer, anchor: .top)
                    case "viewerEnd": proxy.scrollTo(Anchor.viewer, anchor: .bottom)
                    case "notes": proxy.scrollTo(Anchor.notes, anchor: .bottom)
                    default: break
                    }
                }
                MusicDebug.run(store: store, router: router)
                #endif
            }
        }
        .environment(playback)
        .onChange(of: stand, initial: true) { _, stand in
            playback.configure(song: stand.song, tempo: stand.tempo)
        }
        .sheet(isPresented: $showingOptions) { if let song { SongOptionsSheet(song: song) } }
    }

    /// Put the selected heading just below the pinned row on every window height.
    private var readingAnchor: UnitPoint {
        UnitPoint(x: 0, y: min(1, (ContinuousSongSheet.practiceReadingLine - 2) / max(1, viewportHeight)))
    }

    private func jump(to index: Int, in song: Song, using proxy: ScrollViewProxy) {
        followsScore = false
        readsFromScroll = false
        if store.song(id: song.id)?.currentSectionIndex != index {
            store.updateSong(song.id) { $0.lastSection = index }
        }
        proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: index), anchor: readingAnchor)
    }

    @ViewBuilder private func pinnedControls(for song: Song?, proxy: ScrollViewProxy) -> some View {
        let reader = song.flatMap { $0.id == pinnedReaderSongID && $0.kind == .text && !$0.sections.isEmpty ? $0 : nil }
        if layoutClass.isCompact {
            if let reader {
                ReadingPhraseHeader(song: reader, select: { jump(to: $0, in: reader, using: proxy) }) {
                    if showsPinnedMetronome { MetronomeCard(song: reader, readingControls: true) }
                }
                .readableContent()
                .padding(.top, Theme.Spacing.xxs)
            } else if showsPinnedMetronome {
                meter(for: song, compact: true)
                    .frame(maxWidth: 440)
                    .padding(.horizontal, layoutClass.gutter)
                    .padding(.top, Theme.Spacing.xxs)
            }
        } else if reader != nil || showsPinnedMetronome {
            AdaptiveColumns(secondaryLeads: true) {
                ZStack {
                    if showsPinnedMetronome { meter(for: song, compact: true) }
                }
                ZStack {
                    if let reader {
                        ReadingPhraseHeader(song: reader, select: { jump(to: $0, in: reader, using: proxy) }) { EmptyView() }
                    }
                }
            }
            .readableContent()
            .padding(.top, Theme.Spacing.xs)
        }
    }

    private func metronome(for song: Song?) -> some View {
        meter(for: song, compact: false)
            .onGeometryChange(for: Bool.self) { geometry in
                geometry.frame(in: .scrollView).maxY <= 0
            } action: { showsPinnedMetronome = $0 }
    }

    private func meter(for song: Song?, compact: Bool) -> MetronomeCard {
        MetronomeCard(songID: song?.id ?? FreePractice.id, bpm: song?.bpm ?? FreePractice.bpm,
                      meter: song?.meter ?? FreePractice.meter, compact: compact)
    }
}

/// Nothing on the stand: the tools still run as free practice; this points at the library.
private struct EmptyStand: View {
    let hasSongs: Bool
    var browse: () -> Void

    var body: some View {
        Card {
            VStack(spacing: Theme.Spacing.l) {
                RepsIconView(hasSongs ? .shelf : .tab, size: Theme.Size.iconButton)
                    .foregroundStyle(Theme.muted)
                VStack(spacing: Theme.Spacing.s) {
                    Text(hasSongs ? "Free practice" : "Your music stand is ready")
                        .repsText(.title)
                        .foregroundStyle(Theme.inkBright)
                        .accessibilityAddTraits(.isHeader)
                    Text(hasSongs ? "Choose a song to read its tab, or use the tools here for free practice."
                                  : "Add a tab in your library to practice your first song. The timer and metronome work without one.")
                        .repsText(.callout)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: browse) {
                    Label { Text("Open song library") } icon: { RepsIconView(.library, size: 17) }
                }
                .buttonStyle(.repsPlain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.xxl)
        }
    }
}
