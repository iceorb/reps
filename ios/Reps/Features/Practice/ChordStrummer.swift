import Foundation

/// Strums one chord shape on the sampled guitar when a diagram is tapped. Runs its own
/// `GuitarSampler` because `TabPlayer` keeps its sampler private.
@MainActor
final class ChordStrummer {
    static let shared = ChordStrummer()

    private static let brush = 0.014

    private let sampler = GuitarSampler()
    private var pending: Task<Void, Never>?
    private var release: Task<Void, Never>?

    private init() {}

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
        pending?.cancel()
        if sampler.isPrepared(tone) {
            sound(chord, capo: capo, tone: tone)
        } else {
            pending = Task { [sampler] in
                await Task.detached(priority: .userInitiated) { sampler.loadBank(for: tone) }.value
                guard !Task.isCancelled, AudioHub.shared.engine.isRunning else { return }
                sound(chord, capo: capo, tone: tone)
            }
        }
        return true
    }

    private func sound(_ chord: ChordDiagram, capo: Int, tone: GuitarTone) {
        let rate = sampler.sampleRate
        let start = sampler.clock + Int64(0.02 * rate)
        let held = chord.frets.enumerated().filter { $0.element >= 0 }
        guard let highest = held.last else { return }
        let level = Float(1 / Double(held.count).squareRoot())
        sampler.damp(except: Set(held.map { 5 - $0.offset }), atFrame: start)
        let spacing = tone == .fingerstyle ? tone.stringSpacing : Self.brush
        let stroke = FingerstyleStroke(bar: 0, beats: 4)
        for (order, entry) in held.enumerated() {
            let strength = stroke.velocity(string: 5 - entry.offset, melody: 5 - highest.offset, count: held.count)
            sampler.pluck(string: 5 - entry.offset, pitch: chord.tuning.strings[entry.offset].midi + capo + entry.element,
                          atFrame: start + Int64(Double(order) * spacing * rate), level: level, tone: tone, velocity: strength)
        }
        release?.cancel()
        release = Task {
            try? await Task.sleep(for: .seconds(4.2))
            guard !Task.isCancelled else { return }
            AudioHub.shared.releaseWhenIdle()
        }
    }
}
