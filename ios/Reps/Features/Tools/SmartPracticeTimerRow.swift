import SwiftUI

struct SmartPracticeTimerRow: View {
    let song: Song?
    @Environment(LibraryStore.self) private var store
    @Environment(SessionClock.self) private var clock
    @State private var options = false
    private let smart = SmartPracticeTimer.shared

    var body: some View {
        Button { options = true } label: {
            HStack(spacing: 7) {
                Image(systemName: smart.counted ? "waveform.circle.fill" : "timer")
                    .foregroundStyle(smart.enabled || clock.timer != nil ? Color.mint : Theme.muted)
                Text(smart.enabled ? "Smart timer on" : "Smart timer off").repsText(.button)
                Spacer(minLength: 2)
                Text(summary).repsText(.caption).foregroundStyle(Theme.muted)
                Image(systemName: "chevron.right").font(.caption2)
            }
            .frame(minHeight: Theme.Size.minTouch)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open smart timer and manual timer controls")
        .sheet(isPresented: $options) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        Toggle("Smart timer", isOn: Binding(get: { smart.enabled }, set: smart.setEnabled))
                        Toggle("Listen for guitar", isOn: Binding(get: { smart.microphoneEnabled }, set: { value in
                            Task { await smart.setMicrophone(value) }
                        })).disabled(!smart.enabled)
                        Text(smart.permissionDenied
                             ? "Enable microphone access in Settings to count guitar playing. Tab playback and manual timing still work."
                             : "Tab playback counts automatically. Guitar listening detects pitched strings on this device. If you resume within 90 seconds, a short break counts too.")
                            .repsText(.caption).foregroundStyle(Theme.muted)
                        if smart.interrupted { Button("Resume smart timer") { smart.resumeAfterInterruption() } }
                        if smart.status == "Paused · backing audio" {
                            Text("Use headphones to count guitar alongside a recording, or start the manual timer.")
                                .repsText(.caption).foregroundStyle(Theme.muted)
                        }
                        if smart.permissionDenied {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                        }
                        let card = song.map { PracticeTimerCard(song: $0) } ?? PracticeTimerCard.freePractice
                        card
                    }.padding()
                }
                .navigationTitle("Practice timer").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { options = false } } }
            }
            .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    private var summary: String {
        guard smart.counted else { return smart.status }
        let seconds = PracticeStats.todaySeconds(smart.history(in: store))
        return "Counting · " + PracticeStats.clockText(seconds)
    }
}

extension View {
    func tracksSmartPractice(playback: PracticePlayback) -> some View {
        modifier(SmartPracticeBridge(playback: playback))
    }
}

private struct SmartPracticeBridge: ViewModifier {
    let playback: PracticePlayback
    @Environment(AppRouter.self) private var router
    @Environment(LibraryStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var window = UUID()
    @State private var showsGoal = false

    private var context: SmartPracticeTimer.Context {
        let song = store.song(id: router.selectedSongID)
        return .init(songID: song?.id ?? FreePractice.id, title: song?.title ?? FreePractice.title,
                     localAudio: playback.recordingRun == nil && playback.player.isPlaying,
                     looping: playback.player.isLooping && playback.playingSection == nil,
                     practice: router.selectedTab == .practice, foreground: phase == .active)
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if showsGoal {
                    Label("Daily goal reached", systemImage: "checkmark.circle.fill")
                        .repsText(.caption).padding(.horizontal, 14).padding(.vertical, 6)
                        .glassEffect(.regular, in: Capsule()).allowsHitTesting(false)
                }
            }
            .task(id: store.goalCelebration) {
                guard let at = store.goalCelebration, Date().timeIntervalSince(at) < 2 else { return }
                showsGoal = true
                try? await Task.sleep(for: .seconds(2))
                showsGoal = false
            }
            .onChange(of: context, initial: true) { _, next in SmartPracticeTimer.shared.update(next, window: window) }
            .onDisappear { SmartPracticeTimer.shared.update(nil, window: window) }
            .task(id: phase == .active) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    SmartPracticeTimer.shared.tick()
                    try? await Task.sleep(for: .milliseconds(700))
                }
            }
    }
}
