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
                                DailyDrillCard(song: song) { proxy.scrollTo(Anchor.viewer, anchor: .top) }
                            }
                            SmartPracticeTimerRow(song: song)
                            metronome(for: song)
                        }
                        TabViewerCard(song: song) { index in
                            followsScore = false
                            proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: index), anchor: UnitPoint(x: 0, y: 0.13))
                        }
                        .id(Anchor.viewer)
                        BackingVideoCard(song: song)
                        NotesCard(song: song) {
                            withAnimation(reduceMotion ? nil : Theme.Motion.reflow) { proxy.scrollTo(Anchor.notes, anchor: .bottom) }
                        }
                        .id(Anchor.notes)
                    }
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
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { followsScore = false }
            }
            .onChange(of: playback.isPlaying) { _, active in followsScore = active }
            .onChange(of: playback.soundingSection) { old, current in
                guard followsScore, old != nil, !playback.isFocused, let song, let current else { return }
                proxy.scrollTo(SheetSectionAnchor(songID: song.id, section: current), anchor: UnitPoint(x: 0, y: 0.13))
            }
            .onChange(of: playback.activeSystem) { _, system in
                guard followsScore, !playback.isFocused, let system, let index = playback.soundingSection else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                    proxy.scrollTo(TabSystemID(section: index, index: system), anchor: .center)
                }
            }
            .overlay(alignment: layoutClass.isCompact ? .top : .topTrailing) {
                if showsPinnedMetronome {
                    meter(for: song, compact: true)
                        .frame(maxWidth: layoutClass.isCompact ? 440 : Theme.Layout.secondaryColumnMin)
                        .padding(.horizontal, layoutClass.gutter)
                        .padding(.top, Theme.Spacing.xxs)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let song, song.kind == .text, !song.sections.isEmpty {
                    SectionPlaybackActions(song: song, showsTimerStatus: showsPinnedMetronome)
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
                    Text(hasSongs ? "Time is logged as free practice. Pick a song above to read its tab."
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
