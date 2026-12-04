import SwiftUI

/// Practice room (web `#practice`): header with the tuner, quick song strip, song banner, then
/// the studio grid — tab viewer and notes on the left, timer and metronome pinned on the right;
/// when compact the timer leads: tools, viewer, notes. With nothing on the stand the same tools
/// run as free practice.
struct PracticeScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(SessionClock.self) private var clock
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutClass) private var layoutClass
    let playback: PracticePlayback
    @State private var showingOptions = false
    @State private var editingGoal = false
    @State private var gridHeight: CGFloat = 0
    @State private var toolsHeight: CGFloat = 0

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
                PageHeader(title: AppTab.practice.pageTitle) {
                    GoalButton { editingGoal = true }
                    TunerButton(tuning: song.map { GuitarTuning($0.tuning) } ?? .standard)
                }
                .readableContent()
            } shelf: {
                if store.songs.count > 1 || song == nil, !store.songs.isEmpty {
                    // Tapping the song already on the stand takes it off, for free practice.
                    ShelfStrip(songs: ShelfSort.pins.apply(store.songs), selection: song?.id) { chosen in
                        router.selectedSongID = chosen.id == song?.id ? nil : chosen.id
                    }
                    .frame(maxWidth: Theme.Layout.maxContentWidth + layoutClass.gutter * 2)
                }
            } content: {
                if let song {
                    SongBanner(song: song, onOptions: { showingOptions = true })
                        .id(Anchor.banner)
                    AdaptiveColumns(secondaryLeads: true) {
                        VStack(spacing: Theme.Spacing.cardGap) {
                            if DailyDrill.isCourse(song.id) {
                                DailyDrillCard(song: song) { proxy.scrollTo(Anchor.viewer, anchor: .top) }
                            }
                            if !DailyDrill.isCourse(song.id) || clock.timer.map({ $0.drill == nil || $0.songId != song.id }) == true {
                                PracticeTimerCard(song: song)
                            }
                            MetronomeCard(song: song)
                        }
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { toolsHeight = $0 }
                        .pinnedWhileScrolling(travel: layoutClass.isCompact ? 0 : gridHeight - toolsHeight,
                                              inset: Theme.Spacing.l)
                        .zIndex(1)
                        TabViewerCard(song: song)
                            .id(Anchor.viewer)
                        BackingVideoCard(song: song)
                        NotesCard(song: song) {
                            withAnimation(reduceMotion ? nil : Theme.Motion.reflow) { proxy.scrollTo(Anchor.notes, anchor: .bottom) }
                        }
                        .id(Anchor.notes)
                    }
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { gridHeight = $0 }
                    .id(song.id)
                } else {
                    AdaptiveColumns(secondaryLeads: true) {
                        VStack(spacing: Theme.Spacing.cardGap) {
                            PracticeTimerCard.freePractice
                            MetronomeCard.freePractice
                        }
                        EmptyStand(hasSongs: !store.songs.isEmpty, browse: { router.showShelf() })
                    }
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
        .onDisappear {
            if !playback.isFocused && playback.recordingRun == nil { playback.stop() }
        }
        .sheet(isPresented: $showingOptions) { if let song { SongOptionsSheet(song: song) } }
        .sheet(isPresented: $editingGoal) { DailyGoalSheet() }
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
