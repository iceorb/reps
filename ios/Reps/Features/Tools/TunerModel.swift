import Foundation
import Observation

/// Turns raw pitch samples into what the tuner shows: the string being tuned, how far off it
/// is, and which strings have settled in tune.
@MainActor
@Observable
final class TunerModel {
    struct Reading: Equatable {
        /// Index into `tuning.strings` of the string being tuned.
        var string: Int
        /// The nearest note to what is heard, which is not the target while a string is far off.
        var heard: TunerNote
        var frequency: Double
        /// Distance from the target string in cents; negative is flat.
        var cents: Double
        var level: Double
        var isInTune: Bool
    }

    /// Within this many cents counts as in tune; leaving takes a little more, so it does not flicker.
    static let tolerance = 4.0
    static let release = 7.0
    /// How long a string must hold in tune before it is ticked off.
    static let holdSeconds = 0.45
    /// A ticked string is unticked once it drifts this far.
    static let driftCents = 12.0
    static let quietSeconds = 0.35

    let tuning: GuitarTuning
    let engine = TunerEngine()

    /// The string the player pinned; nil follows whichever string is heard.
    var lockedString: Int? {
        didSet {
            guard lockedString != oldValue else { return }
            history.removeAll()
            holdStart = nil
        }
    }
    /// The last thing heard; kept, dimmed, after the note dies away.
    private(set) var reading: Reading?
    private(set) var isHearing = false
    private(set) var tuned: Set<Int> = []
    /// Counts strings settling in tune, to trigger the pulse.
    private(set) var lockCount = 0
    /// The string whose reference note is ringing.
    private(set) var toneString: Int?

    @ObservationIgnored private var history: [Double] = []
    @ObservationIgnored private var lastHeard = Date.distantPast
    @ObservationIgnored private var holdStart: Date?
    @ObservationIgnored private var heldLock = false
    @ObservationIgnored private var lastZone: Int?
    @ObservationIgnored private var lastTick = Date.distantPast
    @ObservationIgnored private var toneTask: Task<Void, Never>?

    init(tuning: GuitarTuning) {
        self.tuning = tuning
        engine.onSample = { [weak self] in self?.ingest($0) }
    }

    var target: TunerNote? { reading.map { tuning.strings[$0.string] } }
    var allTuned: Bool { tuned.count == tuning.strings.count }

    func toggleLock(_ string: Int) {
        lockedString = lockedString == string ? nil : string
    }

    /// Stays on a string and sounds its note to tune against by ear.
    func playTone(_ string: Int) {
        lockedString = string
        guard engine.playTone(tuning.strings[string]) else { return }
        goQuiet()
        toneString = string
        toneTask?.cancel()
        toneTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TunerEngine.toneSeconds))
            if !Task.isCancelled { self?.toneString = nil }
        }
    }

    func ingest(_ sample: TunerSample?, now: Date = Date()) {
        guard let sample else {
            if isHearing, now.timeIntervalSince(lastHeard) > Self.quietSeconds { goQuiet() }
            return
        }
        lastHeard = now
        history.append(sample.frequency)
        if history.count > 5 { history.removeFirst() }
        // The median drops the odd octave slip without lagging like an average.
        let frequency = history.sorted()[history.count / 2]
        let string = lockedString ?? tuning.nearestString(to: frequency)
        let raw = tuning.strings[string].cents(from: frequency)
        var cents = raw
        if let previous = reading, isHearing, previous.string == string, abs(raw - previous.cents) < 30 {
            cents = previous.cents + (raw - previous.cents) * 0.4
        }
        let wasInTune = isHearing && reading?.string == string && reading?.isInTune == true
        let isInTune = abs(cents) <= (wasInTune ? Self.release : Self.tolerance)
        reading = Reading(string: string, heard: .nearest(to: frequency), frequency: frequency,
                          cents: cents, level: sample.level, isInTune: isInTune)
        isHearing = true
        settle(string: string, cents: cents, isInTune: isInTune, now: now)
    }

    private func goQuiet() {
        isHearing = false
        history.removeAll()
        holdStart = nil
        heldLock = false
        lastZone = nil
    }

    private func settle(string: Int, cents: Double, isInTune: Bool, now: Date) {
        if isInTune {
            let start = holdStart ?? now
            holdStart = start
            if !heldLock, now.timeIntervalSince(start) >= Self.holdSeconds {
                heldLock = true
                lockCount += 1
                let isNew = tuned.insert(string).inserted
                if isNew, allTuned { Haptics.shared.goalReached() } else { Haptics.shared.tunerLock() }
            }
            lastZone = 0
            return
        }
        holdStart = nil
        heldLock = false
        if abs(cents) > Self.driftCents { tuned.remove(string) }
        // A tick each time the string moves a step closer, firmer near the centre.
        let zone = min(5, Int(abs(cents) / 10) + 1)
        if let lastZone, zone < lastZone, now.timeIntervalSince(lastTick) > 0.08 {
            lastTick = now
            Haptics.shared.stepTick(intensity: 1 - Double(zone) / 6)
        }
        lastZone = zone
    }

    // MARK: Text

    var hint: String {
        if toneString != nil { return "Match this note" }
        guard let reading, isHearing else { return reading == nil ? "Pluck a string" : "Pluck again" }
        if reading.isInTune { return "In tune" }
        return reading.cents < 0 ? "Tune up" : "Tune down"
    }

    var detail: String {
        if let toneString {
            let note = tuning.strings[toneString]
            return "\(note.name)\(note.octave) · " + String(format: "%.1f Hz", note.frequency)
        }
        guard let reading, isHearing else { return tuning.name + " tuning" }
        let cents = Int(reading.cents.rounded())
        let offset: String
        if abs(cents) >= 50 {
            let steps = max(1, Int((abs(reading.cents) / 100).rounded()))
            offset = "\(steps) semitone\(steps == 1 ? "" : "s") \(cents < 0 ? "flat" : "sharp")"
        } else {
            offset = cents == 0 ? "0 cents" : "\(cents > 0 ? "+" : "−")\(abs(cents)) cent\(abs(cents) == 1 ? "" : "s")"
        }
        return offset + " · " + String(format: "%.1f Hz", reading.frequency)
    }

    var footer: String {
        if let lockedString {
            return "Staying on the \(tuning.strings[lockedString].name) string. Tap it to hear it again."
        }
        if allTuned { return "All six strings are in tune." }
        if tuned.isEmpty { return "Listening for any string. Tap one to hear its note." }
        return "\(tuned.count) of \(tuning.strings.count) strings in tune."
    }

    // MARK: Demo

    #if DEBUG
    /// Scripted input for screenshots: "flat", "sharp", "tuned", "far" or "sweep".
    func runDemo(_ name: String) async {
        let string = 1
        let base = tuning.strings[string].frequency
        func feed(_ cents: Double) { ingest(TunerSample(frequency: base * pow(2, cents / 1200), clarity: 0.95, level: 0.7)) }
        if name == "tuned" { tuned = [0, 2] }
        var step = 0
        while !Task.isCancelled {
            switch name {
            case "flat": feed(-18 + sin(Double(step) / 9) * 1.5)
            case "sharp": feed(27 + sin(Double(step) / 9) * 1.5)
            case "far": feed(-190)
            case "tuned": feed(sin(Double(step) / 7) * 1.2)
            default: feed(max(0, 46 - Double(step) * 0.5) * (step / 240 % 2 == 0 ? -1 : 1))
            }
            step += 1
            try? await Task.sleep(for: .milliseconds(33))
        }
    }
    #endif
}
