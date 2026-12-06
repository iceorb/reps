import SwiftUI

/// The system Liquid Glass `TabView`: bottom bar on compact widths, top bar / sidebar on wide
/// iPad windows. Each tab measures its own width into `layoutClass`.
struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionClock.self) private var clock
    @Environment(LibraryStore.self) private var store

    @State private var playback = PracticePlayback()

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: tab) {
                    screen(for: tab)
                        .smartPracticeCorner()
                        .measuresLayoutClass()
                        .background(Theme.stage)
                } label: {
                    Label { Text(tab.title.uppercased()) } icon: { tab.icon.image }
                }
                .accessibilityLabel(tab.title)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $router.isMusicPlayerOpen) { MusicPlayerSheet() }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Stays up through the finish summary ("12 min logged") before it leaves.
        .modifier(SessionAccessoryModifier(isActive: clock.timer != nil || SessionCompanion.shared.lastFinish != nil || (router.selectedTab != .practice && MusicPlayer.shared.hasTrack)))
        .tint(Theme.inkBright)
        .toast(Bindable(store).saveError)
        .ingestDebugHost()
        .importsOpenedTabFiles()
        .onOpenURL { url in
            if url == TimerActivityAttributes.openURL { router.showTimer(clock) } else { SpotifyMusicBackend.handle(url) }
        }
        .onChange(of: PracticeReminders.shared.wantsPractice, initial: true) { _, wanted in
            guard wanted else { return }
            PracticeReminders.shared.wantsPractice = false
            router.open(.practice)
        }
        // The companion is attached at launch; this keeps the finish summary in the same frame
        // the timer ends on tabs that show no timer card.
        .linksSessionCompanion()
        .tracksSmartPractice(playback: playback)
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .practice: PracticeScreen(playback: playback)
        case .library: LibraryScreen()
        case .notes: LessonNotesScreen()
        case .workspace: WorkspaceScreen()
        }
    }
}

/// Shows the running-session accessory only while a timer exists (iOS 26.1+). On 26.0 the
/// accessory cannot be hidden without rebuilding the TabView, so it stays and shows an idle state.
private struct SessionAccessoryModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isActive) { SessionAccessory() }
        } else {
            content.tabViewBottomAccessory { SessionAccessory() }
        }
    }
}
