import AVFoundation
import SwiftUI

@MainActor @Observable
final class SmartPracticeTimer {
    static let shared = SmartPracticeTimer()

    struct Context: Equatable {
        var songID: String
        var title: String
        var localAudio: Bool
        var looping: Bool
        var practice: Bool
        var foreground: Bool
    }

    private(set) var enabled: Bool
    private(set) var microphoneEnabled: Bool
    private(set) var permissionDenied = false
    private(set) var status = "Ready"
    private(set) var counted = false
    private(set) var liveRows: [PracticeSession] = []
    private(set) var currentTime = Date()
    private var clock: SessionClock?
    @ObservationIgnored private weak var store: LibraryStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let mic = SmartPracticeMic()
    @ObservationIgnored private var contexts: [UUID: Context] = [:]
    @ObservationIgnored private var preferredWindow: UUID?
    @ObservationIgnored private var tunerOwners: Set<UUID> = []
    @ObservationIgnored private var span: SmartPracticeSpan?
    @ObservationIgnored private var committed: [PracticeSession] = []
    @ObservationIgnored private var cursor = Date()
    @ObservationIgnored private var lastCommit = Date.distantPast
    @ObservationIgnored private var lastGuitar = Date.distantPast
    @ObservationIgnored private var repeatStarted: Date?
    @ObservationIgnored private var speakerTail = Date.distantPast
    @ObservationIgnored private var manual = false
    private(set) var interrupted = false
    @ObservationIgnored private var previousBacking = false
    @ObservationIgnored private var permissionRequest = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "reps.smartTimer.enabled") as? Bool ?? true
        microphoneEnabled = defaults.bool(forKey: "reps.smartTimer.microphone")
        mic.heard = { [weak self] time in self?.guitar(at: time) }
        observer = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                         object: nil, queue: .main) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            MainActor.assumeIsolated { self?.interruption(type == .began) }
        }
    }

    func attach(store: LibraryStore, clock: SessionClock) {
        self.store = store
        self.clock = clock
        manual = clock.timer != nil
        clock.onOwnershipChange = { [weak self] owns, date in
            guard let self else { return }
            self.advance(to: date)
            self.finish()
            self.manual = owns
            self.refresh(at: date)
        }
    }

    var activeSessionIDs: Set<String> {
        Set((liveRows + (clock?.timer?.sessions(at: currentTime) ?? [])).map(\.id))
    }

    /// Store checkpoints and live partial rows have the same identifiers.
    func history(in store: LibraryStore) -> [PracticeSession] {
        let current = liveRows + (clock?.timer?.sessions(at: currentTime) ?? [])
        guard !current.isEmpty else { return store.sessions }
        let ids = Set(current.map(\.id))
        return (store.sessions.filter { !ids.contains($0.id) } + current)
            .sorted { ($0.endedAt, $0.id) > ($1.endedAt, $1.id) }
    }

    /// Overlay and settings use the same credited seconds, including a live checkpoint only once.
    func todaySeconds(in store: LibraryStore) -> Int {
        let live = liveRows + (clock?.timer?.sessions(at: currentTime) ?? [])
        let replaced = Set(live.map(\.id))
        guard let day = Calendar.current.dateInterval(of: .day, for: currentTime) else { return 0 }
        func credit(_ row: PracticeSession) -> Int {
            row.endedAt >= day.start && row.endedAt < day.end ? max(0, row.seconds) : 0
        }
        return store.sessions.reduce(0) { $0 + (replaced.contains($1.id) ? 0 : credit($1)) }
            + live.reduce(0) { $0 + credit($1) }
    }

    func setEnabled(_ value: Bool) {
        advance(to: Date())
        finish()
        enabled = value
        defaults.set(value, forKey: "reps.smartTimer.enabled")
        refresh(at: Date())
    }

    func setMicrophone(_ value: Bool) async {
        if !value {
            microphoneEnabled = false
            permissionRequest = false
            defaults.set(false, forKey: "reps.smartTimer.microphone")
            mic.stop()
        } else {
            permissionRequest = true
            let granted = await AVAudioApplication.requestRecordPermission()
            guard permissionRequest else { return }
            permissionRequest = false
            microphoneEnabled = granted
            permissionDenied = !granted
            defaults.set(granted, forKey: "reps.smartTimer.microphone")
        }
        refresh(at: Date())
    }

    func update(_ next: Context?, window: UUID, at now: Date = Date()) {
        advance(to: now)
        let old = selected
        contexts[window] = next
        if next?.foreground == true { preferredWindow = window }
        let chosen = selected
        if old?.songID != chosen?.songID || old?.practice != chosen?.practice && chosen?.localAudio != true
            || (old?.foreground == true && chosen == nil) { finish() }
        if old?.localAudio != chosen?.localAudio || old?.looping != chosen?.looping || old?.songID != chosen?.songID {
            repeatStarted = chosen?.localAudio == true && chosen?.looping == true ? now : nil
        }
        if old?.localAudio != true && chosen?.localAudio == true { interrupted = false }
        if old?.localAudio == true && chosen?.localAudio != true { speakerTail = now.addingTimeInterval(0.6) }
        refresh(at: now)
    }

    func tuner(_ open: Bool, owner: UUID) {
        let now = Date()
        advance(to: now)
        if open { tunerOwners.insert(owner) } else { tunerOwners.remove(owner) }
        finish()
        refresh(at: now)
    }

    func tick(at now: Date = Date()) {
        advance(to: now)
        refresh(at: now)
    }

    func resumeAfterInterruption() { interruption(false) }

    private func interruption(_ began: Bool) {
        let now = Date()
        advance(to: now)
        interrupted = began
        finish()
        refresh(at: now)
    }

    private var selected: Context? {
        let preferred = preferredWindow.flatMap { contexts[$0] }
        if let preferred, preferred.foreground, preferred.localAudio { return preferred }
        if let playing = contexts.values.first(where: { $0.foreground && $0.localAudio }) { return playing }
        if let preferred, preferred.foreground, preferred.practice { return preferred }
        return contexts.values.first { $0.foreground && $0.practice }
    }

    private var eligible: Bool { enabled && !manual && !interrupted && tunerOwners.isEmpty }

    /// The recorded guitar and Spotify can come back through the speaker. Headphones isolate
    /// that output. A metronome click is rejected by the pitch detector separately.
    private var privateOutput: Bool {
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs
        return !ports.isEmpty && ports.allSatisfy {
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio].contains($0.portType)
        }
    }

    private var hasBacking: Bool {
        MusicPlayer.shared.isPlaying || (AudioHub.shared.backingPlayer?.rate ?? 0) > 0 ||
        AVAudioSession.sharedInstance().isOtherAudioPlaying
    }

    private func advance(to now: Date) {
        let start = cursor
        cursor = now
        guard now > start else { return }
        guard now.timeIntervalSince(start) < 8 else { finish(); return }
        guard eligible, let target = selected else { return }
        if target.localAudio {
            let end = repeatStarted.map { min(now, $0.addingTimeInterval(SmartPracticeSpan.unattendedLoop)) } ?? now
            if end > start { credit(target, start: start, end: end) }
            if end < now && now.timeIntervalSince(lastGuitar) > 1 { finish() }
        }
        if let span, now.timeIntervalSince(span.range.end) > SmartPracticeSpan.grace { finish() }
    }

    private func guitar(at now: Date) {
        guard eligible, microphoneEnabled, let target = selected, target.practice else { return }
        if !privateOutput, target.localAudio || hasBacking || AudioHub.shared.hasGuitarOutput || now < speakerTail { return }
        advance(to: now)
        if target.localAudio, target.looping { repeatStarted = now }
        lastGuitar = now
        // The detector requires four pitched slices before this callback; include their attack.
        credit(target, start: max(now.addingTimeInterval(-0.09), lastBoundary), end: now)
    }

    @ObservationIgnored private var lastBoundary = Date.distantPast
    private func credit(_ target: Context, start: Date, end: Date) {
        guard end > start else { return }
        if span?.extend(song: target.songID, from: start, to: end) == true { return }
        finish()
        span = SmartPracticeSpan(songID: target.songID, title: target.title, start: start, end: end)
    }

    private func refresh(at now: Date) {
        let target = selected
        let backing = hasBacking
        if backing != previousBacking, target?.localAudio != true { finish() }
        previousBacking = backing
        let wantsMic = eligible && microphoneEnabled && target?.practice == true
        mic.reconcile(wanted: wantsMic, now: now)
        permissionDenied = AVAudioApplication.shared.recordPermission == .denied
        let captured = now.timeIntervalSince(lastGuitar) < 0.8
        let capped = repeatStarted.map { now.timeIntervalSince($0) >= SmartPracticeSpan.unattendedLoop } ?? false
        let next: String
        if manual { next = clock?.isRunning == true ? "Counting · manual timer" : "Manual timer paused" }
        else if !enabled { next = "Off" }
        else if interrupted { next = "Paused · interruption" }
        else if !tunerOwners.isEmpty { next = "Paused · tuner" }
        else if captured { next = "Counting · guitar" }
        else if target?.localAudio == true { next = capped ? "Paused · unattended loop" : "Counting · tab audio" }
        else if backing && !privateOutput { next = "Paused · backing audio" }
        else if span != nil { next = "Holding your place" }
        else if wantsMic && mic.listening { next = "Listening for guitar" }
        else if wantsMic { next = permissionDenied ? "Microphone access off" : "Waiting for microphone" }
        else { next = "Ready · tab audio" }
        if status != next { status = next }
        let counting = next.hasPrefix("Counting")
        if counted != counting { counted = counting }
        let newSecond = floor(now.timeIntervalSinceReferenceDate) != floor(currentTime.timeIntervalSinceReferenceDate)
        if newSecond && (span != nil || manual || !Calendar.current.isDate(currentTime, inSameDayAs: now)) {
            currentTime = now
            if manual, let store, let timer = clock?.timer {
                let base = store.todaySeconds(now: now)
                let live = PracticeStats.todaySeconds(timer.sessions(at: now), now: now)
                store.celebrateGoal(from: base, to: base + live, now: now)
            }
        }
        if let span {
            let rows = span.sessions
            if liveRows.last?.seconds != rows.last?.seconds || liveRows.count != rows.count { liveRows = rows }
            if now.timeIntervalSince(lastCommit) >= 5 || rows.count != committed.count {
                if !persist(rows, at: now) { clearSpan() }
            }
        }
    }

    @discardableResult
    private func persist(_ rows: [PracticeSession], at now: Date) -> Bool {
        guard let store else { return false }
        // A synced edit or deletion wins over this device's next automatic checkpoint.
        for previous in committed {
            guard store.sessions.first(where: { $0.id == previous.id }) == previous else { return false }
        }
        var saved: [PracticeSession] = []
        for var row in rows {
            if let previous = committed.first(where: { $0.id == row.id && $0.seconds == row.seconds }) {
                saved.append(previous)
            } else {
                row.updatedAt = now
                store.recordSession(row, now: now)
                saved.append(store.sessions.first(where: { $0.id == row.id }) ?? row)
            }
        }
        committed = saved
        lastCommit = now
        return true
    }

    private func finish() {
        if let span { persist(span.sessions, at: cursor) }
        clearSpan()
    }

    private func clearSpan() {
        span = nil
        if !liveRows.isEmpty { liveRows = [] }
        committed = []
        lastGuitar = .distantPast
        lastBoundary = cursor
    }
}
