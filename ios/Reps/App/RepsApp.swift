import SwiftUI
import UIKit

@main
struct RepsApp: App {
    /// App-wide, shared by every window.
    @State private var store: LibraryStore
    @State private var clock: SessionClock
    @State private var sync: SyncEngine

    init() {
        Typography.registerFonts()
        let store = LibraryStore()
        let clock = SessionClock()
        clock.onSessionFinished = { session in
            store.recordSession(session)
            return true
        }
        _store = State(initialValue: store)
        _clock = State(initialValue: clock)
        SmartPracticeTimer.shared.attach(store: store, clock: clock)
        let sync = SyncEngine(store: store)
        sync.start()
        _sync = State(initialValue: sync)
        // Notifications, keep-awake and the finish summary work from launch, on any tab.
        SessionCompanion.shared.attach(clock: clock, store: store)
        PracticeReminders.shared.attach(store: store)
        Self.styleSystemChrome()
        Haptics.shared.prepare()
    }

    var body: some Scene {
        WindowGroup {
            SceneRoot()
                .launchCurtain()
                .environment(store)
                .environment(clock)
                .environment(sync)
                .environment(Haptics.shared)
        }
        .commands { RepsCommands(clock: clock, store: store) }
    }

    /// Condensed uppercase tab labels where the system honours appearance fonts.
    private static func styleSystemChrome() {
        let font = Typography.uiCondensed(size: 12)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .kern: 1.0]
        UITabBarItem.appearance().setTitleTextAttributes(attributes, for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes(attributes, for: .selected)
    }
}

/// Owns this window's router and restores its tab and song across launches.
struct SceneRoot: View {
    @SceneStorage("reps.selectedTab") private var savedTab = AppTab.practice.rawValue
    @SceneStorage("reps.selectedSong") private var savedSong = ""
    @State private var router: AppRouter?
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Group {
            if let router {
                RootView()
                    .environment(router)
                    .focusedSceneValue(\.appRouter, router)
                    .onChange(of: router.selectedTab) { _, tab in savedTab = tab.rawValue }
                    .onChange(of: router.selectedSongID) { _, id in
                        savedSong = id ?? ""
                        store.prefs.selectedSongID = id
                    }
            } else {
                Theme.stage.ignoresSafeArea()
            }
        }
        .onAppear {
            guard router == nil else { return }
            let fallback = store.song(id: store.prefs.selectedSongID)?.id
                ?? store.song(id: "ive-seen-it-olivia-dean")?.id ?? store.songs.first?.id
            let song = store.song(id: savedSong.isEmpty ? nil : savedSong)?.id ?? fallback
            var tab = AppTab(rawValue: savedTab) ?? .practice
            #if DEBUG
            // `simctl launch <device> com.iceorb.reps -RepsInitialTab practice` for screenshot runs.
            if let forced = UserDefaults.standard.string(forKey: "RepsInitialTab").flatMap(AppTab.init) { tab = forced }
            #endif
            router = AppRouter(selectedTab: tab, selectedSongID: song)
        }
    }
}

/// Menu-bar and hardware-keyboard shortcuts: ⌘1…⌘3 for tabs, Space to start or pause the timer.
struct RepsCommands: Commands {
    let clock: SessionClock
    let store: LibraryStore
    @FocusedValue(\.appRouter) private var router

    var body: some Commands {
        CommandMenu("Go") {
            ForEach(AppTab.allCases) { tab in
                Button(tab.title) { router?.open(tab) }
                    .keyboardShortcut(tab.shortcut, modifiers: .command)
                    .disabled(router == nil)
            }
        }
        CommandMenu("Session") {
            Button(clock.isRunning ? "Pause Timer" : (clock.timer == nil ? "Start Timer" : "Resume Timer")) {
                toggleTimer()
            }
            .keyboardShortcut(.space, modifiers: [])
            Button("Finish Session") { clock.finish() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(clock.timer == nil)
        }
    }

    /// Toggles the running timer; with none, starts the one belonging to the current tab.
    private func toggleTimer() {
        if clock.timer != nil {
            clock.toggle(kind: .countdown, songID: "", songTitle: "")
            return
        }
        guard let router else { return }
        switch router.selectedTab {
        case .practice:
            guard let song = store.song(id: router.selectedSongID) else { return }
            clock.start(kind: .countdown, songID: song.id, songTitle: song.title)
        default:
            clock.start(kind: .stopwatch, songID: FreePractice.id, songTitle: FreePractice.title)
        }
    }
}
