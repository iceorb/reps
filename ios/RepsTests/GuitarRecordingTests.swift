import AVFoundation
import Testing
@testable import Reps

struct GuitarRecordingTests {
    @Test func stringsDynamicsAndRepeatedTakesResolveIndependently() throws {
        func sample(_ string: Int, _ root: Int, _ velocity: Double, _ take: Int) -> GuitarSampleZone {
            GuitarSampleZone(bank: "nylon", string: string, root: root, velocity: velocity, take: take,
                             start: 0, duration: 1, articulation: "sustain")
        }
        let map = GuitarSampleMap([sample(1, 60, 0.55, 0), sample(1, 60, 0.55, 1),
                                   sample(1, 60, 0.96, 0), sample(0, 64, 0.55, 0)])
        let soft = try #require(map.choose(string: 1, pitch: 63, velocity: 0.55, muted: false))
        #expect(soft.takes.map(\.take) == [0, 1])
        #expect(soft.takes.allSatisfy { $0.string == 1 && $0.root == 60 })
        let loud = try #require(map.choose(string: 1, pitch: 63, velocity: 0.9, muted: false))
        #expect(loud.takes.first?.velocity == 0.96)
        #expect(loud.layerID != soft.layerID)
        #expect(map.choose(string: 1, pitch: 68, velocity: 0.55, muted: false)?.takes.first?.root == 64)
        #expect(map.choose(string: 3, pitch: 50, velocity: 0.7, muted: true) == nil)
    }

    @Test func fingerstyleHasRealAlternatePlucksAndDeadNotesForEachString() throws {
        let bank = try #require(GuitarRecordingLibrary.fingerstyle)
        let sustain = try #require(bank.map.choose(string: 1, pitch: 62, velocity: 0.72, muted: false))
        #expect(sustain.takes.count >= 2)
        for string in 0..<6 {
            let mute = try #require(bank.map.choose(string: string, pitch: 60, velocity: 0.72, muted: true))
            #expect(mute.takes.count >= 2)
            #expect(mute.takes.first?.string == string)
        }
    }

    @Test func switchingBackRestoresTheOriginalAcousticAndElectricSamples() throws {
        let renderer = try GuitarOfflineRenderer()
        let sampler = renderer.sampler
        let bank = try #require(ClassicGuitarBank.shared)
        func pluck(_ tone: GuitarTone, pitch: Int?) throws -> [Float] {
            sampler.silence()
            sampler.loadBank(for: tone)
            sampler.pluck(string: 1, pitch: pitch, atFrame: sampler.clock, level: 1, tone: tone)
            return try renderer.render(512)
        }
        // MIDI 61 is an original bank root. Compare its attack to the same Float32
        // decode, offset, interpolation and transfer functions used in the release.
        for tone in [GuitarTone.acoustic, .electricLead] {
            let original = try pluck(tone, pitch: 61)
            var position = 7 * 4 * bank.rate + 0.015 * bank.rate
            var low = Float(0)
            let smoothing = Float(1 - exp(-2 * Double.pi * 2_700 / 48_000))
            for sample in original {
                let i = Int(position)
                let raw = bank.samples[i] + (bank.samples[i + 1] - bank.samples[i]) * Float(position - Double(i))
                low += smoothing * (0.33 * tanhf(6 * raw) - low)
                let expected = tanhf((tone == .acoustic ? raw : low) * 0.6 * 0.9)
                #expect(abs(sample - expected) < 0.000001)
                position += bank.rate / 48_000
            }
            let mute = try pluck(tone, pitch: nil)
            _ = try pluck(.fingerstyle, pitch: 61)
            #expect(try pluck(tone, pitch: 61) == original)
            #expect(try pluck(tone, pitch: nil) == mute)
        }
    }

    @Test func offlineAudioRetainsPitchHasDistinctAttacksAndDampsPalmMutedPitches() throws {
        let renderer = try GuitarOfflineRenderer()
        let sampler = renderer.sampler
        sampler.loadBank(for: .fingerstyle)
        func pluck(palmMuted: Bool = false) throws -> [Float] {
            sampler.silence()
            sampler.pluck(string: 1, pitch: 62, atFrame: sampler.clock + 128, level: 0.9, tone: .fingerstyle,
                          palmMuted: palmMuted)
            return try renderer.render(24_000)
        }
        let first = try pluck(), repeatNote = try pluck(), palm = try pluck(palmMuted: true)
        #expect(first.prefix(128).allSatisfy { $0 == 0 })
        #expect(first.map { abs($0) }.max()! > 0.02)
        #expect(first.allSatisfy { $0.isFinite && abs($0) < 1 })
        let cross = zip(first[200..<4000], repeatNote[200..<4000]).reduce(Float(0)) { $0 + $1.0 * $1.1 }
        let attackSimilarity = abs(cross) / sqrt(energy(first[200..<4000]) * energy(repeatNote[200..<4000]))
        #expect(attackSimilarity < 0.98)
        let lagRange = 151...179  // D4 at 48 kHz has a period of 163.5 samples.
        let strongest = lagRange.max { lhs, rhs in correlation(first, lag: lhs) < correlation(first, lag: rhs) }
        #expect((160...167).contains(try #require(strongest)))
        #expect(energy(palm[12_000..<22_000]) < energy(first[12_000..<22_000]) * 0.05)
    }

    private func energy(_ samples: ArraySlice<Float>) -> Float {
        samples.reduce(Float(0)) { $0 + $1 * $1 }
    }
    private func correlation(_ samples: [Float], lag: Int) -> Float {
        var cross: Float = 0, power: Float = 0
        for i in 1000..<5000 {
            let a = samples[i], b = samples[i + lag]
            cross += a*b
            power += a*a+b*b
        }
        return 2*cross / power
    }
}

/// Uses AVAudioEngine's actual source-node callback without starting the device speaker.
private final class GuitarOfflineRenderer {
    let sampler = GuitarSampler(registerWithHub: false)
    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private let buffer: AVAudioPCMBuffer

    init() throws {
        format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
        sampler.prepare(sampleRate: 48_000)
        engine.attach(sampler.node)
        engine.connect(sampler.node, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: buffer.frameCapacity)
        try engine.start()
    }

    deinit { engine.stop() }

    func render(_ frames: Int) throws -> [Float] {
        var output = [Float]()
        output.reserveCapacity(frames)
        while output.count < frames {
            let n = AVAudioFrameCount(min(frames - output.count, Int(buffer.frameCapacity)))
            let status = try engine.renderOffline(n, to: buffer)
            try #require(status == .success && buffer.frameLength > 0)
            let data = try #require(buffer.floatChannelData?[0])
            output.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        }
        return output
    }
}
