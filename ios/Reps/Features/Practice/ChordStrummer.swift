import Foundation

/// Strums one chord shape on the sampled guitar when a diagram is tapped. Runs its own
/// `GuitarSampler` because `TabPlayer` keeps its sampler private.
@MainActor
final class ChordStrummer {
    static let shared = ChordStrummer()

    /// Open-string pitches in diagram order, low E to high e.
    private static let openPitches = [40, 45, 50, 55, 59, 64]
    private static let brush = 0.014

    private let sampler = GuitarSampler()
    private var release: Task<Void, Never>?

    private init() {
        DispatchQueue.global(qos: .userInitiated).async { [sampler] in sampler.loadBank() }
    }

    /// Registers the sampler with the audio hub before the engine first starts.
    func warmUp() {}

    /// Returns false when the audio engine could not take the strum.
    @discardableResult
    func strum(_ chord: ChordDiagram, capo: Int, tone: GuitarTone = .acoustic) -> Bool {
        do {
            try AudioHub.shared.start()
        } catch {
            return false
        }
        // Never true once `start()` succeeded: the hub wires a source registered mid-run too.
        guard sampler.node.engine != nil else { return false }
        let rate = sampler.sampleRate
        let start = sampler.clock + Int64(0.02 * rate)
        let held = chord.frets.enumerated().filter { $0.element >= 0 }
        guard !held.isEmpty else { return false }
        let level = Float(1 / Double(held.count).squareRoot())
        sampler.damp(except: Set(held.map { 5 - $0.offset }), atFrame: start)
        let spacing = tone == .fingerstyle ? tone.stringSpacing : Self.brush
        for (order, entry) in held.enumerated() {
            sampler.pluck(string: 5 - entry.offset, pitch: Self.openPitches[entry.offset] + capo + entry.element,
                          atFrame: start + Int64(Double(order) * spacing * rate), level: level, tone: tone)
        }
        release?.cancel()
        release = Task {
            try? await Task.sleep(for: .seconds(4.2))
            guard !Task.isCancelled else { return }
            AudioHub.shared.releaseWhenIdle()
        }
        return true
    }
}
