import Foundation
import Testing
@testable import Reps

struct PitchDetectorTests {
    /// A plucked string: a weak fundamental under stronger overtones, decaying, with a little noise.
    private func pluck(_ frequency: Double, sampleRate: Double, noise: Float = 0.01, volume: Double = 1) -> [Float] {
        let partials: [Double] = [0.35, 1, 0.7, 0.45, 0.25, 0.12]
        var generator = SystemRandomNumberGenerator()
        return (0..<PitchDetector.windowSize).map { index in
            let time = Double(index) / sampleRate
            var value = 0.0
            for (order, gain) in partials.enumerated() {
                // Real strings run slightly sharp in the overtones (stiffness about 0.00004).
                let partial = Double(order + 1)
                value += gain * sin(2 * .pi * frequency * partial * (1 + 0.00004 * partial * partial).squareRoot() * time)
            }
            return Float(value * 0.12 * volume * exp(-time * 2)) + Float.random(in: -noise...noise, using: &generator)
        }
    }

    @Test func readsEveryOpenStringWithinTwoCents() {
        for sampleRate in [44_100.0, 48_000.0] {
            var detector = PitchDetector(sampleRate: sampleRate)
            for note in GuitarTuning.standard.strings {
                for offset in [-35.0, -6, 0, 4, 28] {
                    let frequency = note.frequency * pow(2, offset / 1200)
                    let estimate = pluck(frequency, sampleRate: sampleRate).withUnsafeBufferPointer { detector.detect($0.baseAddress!) }
                    let error = estimate.map { abs(1200 * log2($0.frequency / frequency)) }
                    #expect(error != nil && error! < 2, "\(note.name)\(note.octave) \(offset) cents at \(sampleRate): \(String(describing: estimate))")
                }
            }
        }
    }

    @Test func readsLowDropTuningsAndHighFrets() {
        var detector = PitchDetector(sampleRate: 48_000)
        for frequency in [61.74, 73.42, 440, 659.25, 987.77] {
            let estimate = pluck(frequency, sampleRate: 48_000).withUnsafeBufferPointer { detector.detect($0.baseAddress!) }
            #expect(estimate.map { abs(1200 * log2($0.frequency / frequency)) < 3 } == true, "\(frequency): \(String(describing: estimate))")
        }
    }

    @Test func staysQuietOnSilenceAndNoise() {
        var detector = PitchDetector(sampleRate: 48_000)
        let silence = [Float](repeating: 0, count: PitchDetector.windowSize)
        #expect(silence.withUnsafeBufferPointer { detector.detect($0.baseAddress!) } == nil)
        var generator = SystemRandomNumberGenerator()
        let hiss = (0..<PitchDetector.windowSize).map { _ in Float.random(in: -0.2...0.2, using: &generator) }
        #expect(hiss.withUnsafeBufferPointer { detector.detect($0.baseAddress!) } == nil)
    }

    /// A string plucked softly across the room, about 40 dB below the other tests (RMS near 0.001).
    @Test func readsAFaintStringInAQuietRoom() {
        var detector = PitchDetector(sampleRate: 48_000)
        var gate = NoiseGate()
        let room = (0..<40).map { _ in pluck(110, sampleRate: 48_000, noise: 0.0003, volume: 0) }
        for window in room {
            let rms = window.withUnsafeBufferPointer { PitchDetector.rms($0.baseAddress!, count: $0.count) }
            let heard = window.withUnsafeBufferPointer { detector.detect($0.baseAddress!, gate: gate.threshold) } != nil
            #expect(!heard)
            gate.update(rms: rms, heard: heard)
        }
        let faint = pluck(110, sampleRate: 48_000, noise: 0.0003, volume: 0.012)
        let estimate = faint.withUnsafeBufferPointer { detector.detect($0.baseAddress!, gate: gate.threshold) }
        // One faint window wobbles a few cents; the tuner smooths across windows.
        #expect(estimate.map { abs(1200 * log2($0.frequency / 110)) < 5 } == true, "\(String(describing: estimate))")
    }

    /// A steady loud hum raises the gate, so the same faint pluck is no longer read over it.
    @Test func aNoisyRoomRaisesTheGate() {
        var gate = NoiseGate()
        for _ in 0..<400 { gate.update(rms: 0.01, heard: false) }
        #expect(gate.threshold > 0.025)
        for _ in 0..<20 { gate.update(rms: 0.0002, heard: false) }
        #expect(gate.threshold == PitchDetector.silenceRMS)
    }
}

struct GuitarTuningTests {
    @Test func openCScoreUsesTheCapoAndItsOwnChordShapes() throws {
        for alias in ["Open C", "Open C (CGCGCE)", "C G C G C E"] {
            #expect(GuitarTuning(alias) == .openC)
            #expect(GuitarTuning.playable(alias) == .openC)
        }
        let rows = ["e", "C", "G", "C", "G", "C"].map { "\($0)|--0--|" }
        let score = try PlaybackScore.read(systems: [rows], tuning: "Open C", capo: 2).get()
        #expect(score.events.first?.notes.compactMap(\.pitch) == [66, 62, 57, 50, 45, 38])
        if case .success = PlaybackScore.read(systems: [rows], tuning: "Standard", capo: 2) {
            Issue.record("Accepted open C rows for a standard tuning score")
        }

        let shapes = Fingerings.diagrams(for: ["C", "G", "Am", "C/F", "Em"], tuning: "Open C")
        #expect(shapes.map(\.frets) == [[0, 0, 0, 0, 0, 0], [-1, 0, 2, 4, -1, -1],
                                      [-1, 2, 4, -1, 0, 0], [5, -1, 0, 0, 0, 0]])
        #expect(shapes.allSatisfy { $0.tuning == .openC })
        #expect(shapes.last?.baseFret == 5)
    }

    @Test func readsSongTunings() {
        #expect(GuitarTuning("Standard") == .standard)
        #expect(GuitarTuning(nil) == .standard)
        #expect(GuitarTuning("E A D G B E") == .standard)
        #expect(GuitarTuning("Drop D").strings.map(\.midi) == [38, 45, 50, 55, 59, 64])
        #expect(GuitarTuning("Double drop D").strings.map(\.midi) == [38, 45, 50, 55, 59, 62])
        #expect(GuitarTuning("D-A-D-G-A-D").strings.map(\.midi) == [38, 45, 50, 55, 57, 62])
        #expect(GuitarTuning("C# G# C# F# A# D#").strings.map(\.midi) == [37, 44, 49, 54, 58, 63])
        #expect(GuitarTuning("something odd") == .standard)
    }

    @Test func namesNotesAndCents() {
        let note = TunerNote.nearest(to: 82.41)
        #expect(note.name == "E" && note.octave == 2)
        #expect(TunerNote.nearest(to: 185).name == "F♯")
        #expect(abs(TunerNote(midi: 69).cents(from: 440 * pow(2, 10.0 / 1200)) - 10) < 0.001)
        #expect(GuitarTuning.standard.nearestString(to: 105) == 1)
        #expect(GuitarTuning.standard.nearestString(to: 300) == 5)
    }
}

@MainActor
struct TunerModelTests {
    private func sample(_ note: TunerNote, cents: Double = 0) -> TunerSample {
        TunerSample(frequency: note.frequency * pow(2, cents / 1200), clarity: 0.95, level: 0.6)
    }

    @Test func ticksAStringOnceItHoldsInTune() {
        let model = TunerModel(tuning: .standard)
        let a = GuitarTuning.standard.strings[1]
        let start = Date()
        for step in 0..<10 { model.ingest(sample(a, cents: -20), now: start.addingTimeInterval(Double(step) * 0.02)) }
        #expect(model.reading?.string == 1)
        #expect(model.reading?.isInTune == false)
        #expect(model.hint == "Tune up")
        #expect(model.tuned.isEmpty)
        for step in 0..<40 { model.ingest(sample(a, cents: 1), now: start.addingTimeInterval(0.2 + Double(step) * 0.02)) }
        #expect(model.reading?.isInTune == true)
        #expect(model.tuned == [1])
        #expect(model.lockCount == 1)
        // Drifting well off unticks it.
        for step in 0..<10 { model.ingest(sample(a, cents: 30), now: start.addingTimeInterval(1.1 + Double(step) * 0.02)) }
        #expect(model.tuned.isEmpty)
        #expect(model.hint == "Tune down")
    }

    @Test func aPinnedStringIgnoresItsNeighbours() {
        let model = TunerModel(tuning: .standard)
        model.toggleLock(0)
        let a = GuitarTuning.standard.strings[1]
        for step in 0..<6 { model.ingest(sample(a), now: Date().addingTimeInterval(Double(step) * 0.02)) }
        #expect(model.reading?.string == 0)
        #expect(model.reading?.heard == a)
        #expect((model.reading?.cents ?? 0) > 400)
        model.toggleLock(0)
        #expect(model.lockedString == nil)
    }

    @Test func goesQuietAfterTheNoteDies() {
        let model = TunerModel(tuning: .standard)
        let now = Date()
        model.ingest(sample(GuitarTuning.standard.strings[3]), now: now)
        #expect(model.isHearing)
        model.ingest(nil, now: now.addingTimeInterval(0.1))
        #expect(model.isHearing)
        model.ingest(nil, now: now.addingTimeInterval(0.6))
        #expect(!model.isHearing)
        #expect(model.reading != nil)
        #expect(model.hint == "Pluck again")
    }
}
