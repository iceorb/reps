import Accelerate
import Foundation

/// Finds the pitch of one plucked string in a window of mono samples (YIN).
struct PitchDetector {
    struct Estimate: Equatable {
        /// Hz.
        var frequency: Double
        /// 0...1; how periodic the window was.
        var clarity: Double
    }

    /// Samples one call needs: enough for several periods of the lowest note.
    static let windowSize = 4096
    static let range: ClosedRange<Double> = 55...1400
    /// Below this RMS the window is treated as silence, whatever the room sounds like.
    static let silenceRMS: Float = 0.0008

    let sampleRate: Double
    private let minLag: Int
    private let maxLag: Int
    private let span: Int
    private var difference: [Float]

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        span = Self.windowSize / 2
        minLag = max(2, Int(sampleRate / Self.range.upperBound))
        maxLag = min(span - 1, Int(sampleRate / Self.range.lowerBound))
        difference = [Float](repeating: 1, count: maxLag + 2)
    }

    static func rms(_ samples: UnsafePointer<Float>, count: Int) -> Float {
        var value: Float = 0
        vDSP_rmsqv(samples, 1, &value, vDSP_Length(count))
        return value
    }

    /// `samples` must hold `windowSize` values. Returns nil for silence, noise, or anything quieter than `gate`.
    mutating func detect(_ samples: UnsafePointer<Float>, gate: Float = silenceRMS) -> Estimate? {
        guard Self.rms(samples, count: Self.windowSize) >= max(gate, Self.silenceRMS) else { return nil }
        // Cumulative mean normalised difference: dips toward 0 at the period and its multiples.
        var running: Float = 0
        difference[0] = 1
        for lag in 1...maxLag + 1 {
            var distance: Float = 0
            vDSP_distancesq(samples, 1, samples + lag, 1, &distance, vDSP_Length(span))
            running += distance
            difference[lag] = running > 0 ? distance * Float(lag) / running : 1
        }
        guard var lag = firstDip(below: 0.12) ?? firstDip(below: 0.3) else { return nil }
        while lag < maxLag, difference[lag + 1] < difference[lag] { lag += 1 }
        let clarity = Double(1 - difference[lag])
        // Parabola through the dip and its neighbours gives sub-sample lag.
        let before = difference[lag - 1], here = difference[lag], after = difference[lag + 1]
        let curve = before - 2 * here + after
        let shift = curve > 0 ? Double((before - after) / (2 * curve)) : 0
        let frequency = sampleRate / (Double(lag) + min(0.5, max(-0.5, shift)))
        guard Self.range.contains(frequency) else { return nil }
        return Estimate(frequency: frequency, clarity: clarity)
    }

    private func firstDip(below threshold: Float) -> Int? {
        (minLag...maxLag).first { difference[$0] < threshold }
    }
}

/// Follows the room's background level so a soft pluck far from the mic still counts, while steady
/// hum and hiss do not.
struct NoiseGate {
    /// A window must be this many times louder than the room to be read.
    static let margin: Float = 3
    /// Once a note is heard it may fade to this share of the gate before it is dropped.
    static let sustain: Float = 0.6

    private(set) var floor: Float = 0.0004
    private(set) var isOpen = false

    var threshold: Float { max(PitchDetector.silenceRMS, floor * Self.margin) * (isOpen ? Self.sustain : 1) }

    /// Records one window's loudness and whether a pitch was read from it.
    mutating func update(rms: Float, heard: Bool) {
        isOpen = heard
        // Falls quickly to a quieter room; rises slowly, and barely while a note rings.
        let rate: Float = rms < floor ? 0.3 : (heard ? 0.0005 : 0.01)
        floor += (rms - floor) * rate
    }
}
