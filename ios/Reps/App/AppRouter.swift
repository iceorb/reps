import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case practice, library, notes, workspace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .practice: "Practice"
        case .library: "Library"
        case .notes: "Notes"
        case .workspace: "Profile"
        }
    }

    /// Page title shown in the screen header (web `labels`).
    var pageTitle: String {
        switch self {
        case .practice: "Practice room"
        case .library: "Song library"
        case .notes: "Lesson notes"
        case .workspace: "Profile"
        }
    }

    var icon: RepsIcon {
        switch self {
        case .practice: .metronome
        case .library: .library
        case .notes: .note
        case .workspace: .person
        }
    }

    /// Keep the original three keyboard shortcuts available as new tabs are added.
    var shortcut: KeyEquivalent {
        switch self {
        case .practice: "1"
        case .library: "2"
        case .workspace: "3"
        case .notes: "4"
        }
    }
}

/// Per-window navigation state. Each scene owns one; the store and clock are app-wide.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab
    var openedLesson: LessonHandout?
    /// The song on the music stand in this window.
    var selectedSongID: String?
    /// A case the shelf should lift when it next appears (web `requestedCase`).
    var requestedShelfSongID: String?
    /// The full music player sheet is up in this window.
    var isMusicPlayerOpen = false

    init(selectedTab: AppTab = .practice, selectedSongID: String? = nil) {
        self.selectedTab = selectedTab
        self.selectedSongID = selectedSongID
    }

    func open(_ tab: AppTab) { selectedTab = tab }

    /// Puts a song on the stand and goes to the practice room.
    func practice(songID: String) {
        selectedSongID = songID
        selectedTab = .practice
    }

    /// Goes to the library shelf, optionally lifting one case.
    func showShelf(songID: String? = nil) {
        requestedShelfSongID = songID
        selectedTab = .library
    }

    /// Jumps to the running timer in the practice room (bottom accessory tap).
    func showTimerOwner(_ clock: SessionClock) {
        guard let timer = clock.timer else { return }
        selectedSongID = timer.songId == FreePractice.id ? nil : timer.songId
        selectedTab = .practice
    }

    /// Opens the practice room on the timer (Live Activity tap), with or without one running.
    func showTimer(_ clock: SessionClock) {
        showTimerOwner(clock)
        selectedTab = .practice
    }
}

extension FocusedValues {
    /// The key window's router, for menu-bar commands.
    @Entry var appRouter: AppRouter?
}
