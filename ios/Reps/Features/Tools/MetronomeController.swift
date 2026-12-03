import AVFoundation
import CoreHaptics
import SwiftUI

/// The app's one metronome: every card drives the same `MetronomeEngine`, so tempo, beat and
/// play state agree wherever a metronome is shown.
@MainActor
@Observable
final class MetronomeController {
    static let shared = MetronomeController()

    let engine = MetronomeEngine()
    /// Whether this device can tick in the hand; without it a silent metronome would be only visual.
    let canFeelBeat = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    /// Silent click: the beat is felt and seen, not heard.
    var hapticsOnly = false {
        didSet { engine.node.volume = hapticsOnly ? 0 : 1 }
    }
    /// The song whose tempo and meter the engine currently carries.
    private(set) var songID: String?
    /// Set when audio could not start (web: "Metronome audio could not start").
    var failed = false

    private init() {
        engine.onBeat = { _, kind in
            MainActor.assumeIsolated { Haptics.shared.beat(accent: kind == .accent) }
        }
        engine.onFailure = { [weak self] in
            MainActor.assumeIsolated { self?.failed = true }
        }
    }

    /// Loads a song's tempo and meter. A different song stops the click, as the web does on remount.
    func adopt(songID: String, tempo: Int, meter: String) {
        if self.songID != songID {
            engine.stop()
            self.songID = songID
        }
        engine.setTempo(tempo)
        let parsed = Self.parseMeter(meter)
        if parsed.beats != engine.beats || parsed.unit != engine.unit {
            engine.setMeter(beats: parsed.beats, unit: parsed.unit)
        }
    }

    func toggle() {
        failed = false
        engine.toggle()
        SessionCompanion.shared.refreshIdleTimer()
    }

    func toggleHapticsOnly() {
        guard canFeelBeat else { return }
        hapticsOnly.toggle()
        Haptics.shared.toggle()
    }

    /// Web `readMeter`: "6/8" → (6, 8); anything unreadable is 4/4.
    static func parseMeter(_ signature: String) -> (beats: Int, unit: Int) {
        let parts = signature.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let beats = Int(parts[0]), let unit = Int(parts[1]), unit > 0, beats >= 0 else { return (4, 4) }
        return (min(16, max(1, beats)), unit)
    }
}
