import AVFoundation
import Accelerate

enum GuitarTone: String, CaseIterable {
    case acoustic = "Acoustic"
    case fingerstyle = "Fingerstyle"
    case electricLead = "Electric lead"

    static func preferred(for songID: String, defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "practice.guitarTone." + songID).flatMap(Self.init(rawValue:))
            ?? (["about-you-the-1975", "about-you-easy", "about-you-johnmp"].contains(songID) ? .fingerstyle : .acoustic)
    }

    func save(for songID: String, defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "practice.guitarTone." + songID)
    }

    /// Fingerpicked chord tones are pinched together instead of brushed in a downstroke.
    var stringSpacing: Double { self == .fingerstyle ? 0.0015 : 0.008 }
}

/// One filter per ringing string, matching playback.js. The lead stage adds harmonics
/// before the low-pass speaker response. The fingerstyle stage softens the pick transient.
struct GuitarToneFilter {
    let tone: GuitarTone
    private let smoothing: Float
    private let attackStep: Float
    private var attack: Float = 0
    private var lowPass: Float = 0

    init(tone: GuitarTone = .acoustic, sampleRate: Double = 48_000) {
        self.tone = tone
        let cutoff: Double = tone == .electricLead ? 2_700 : 3_400
        smoothing = Float(1 - exp(-2 * .pi * cutoff / sampleRate))
        attackStep = Float(1 / (0.008 * sampleRate))
    }

    @inline(__always) mutating func process(_ sample: Float) -> Float {
        switch tone {
        case .acoustic:
            return sample
        case .fingerstyle:
            lowPass += smoothing * (sample - lowPass)
            attack = min(1, attack + attackStep)
            return lowPass * attack
        case .electricLead:
            let driven = 0.33 * tanhf(6 * sample)
            lowPass += smoothing * (driven - lowPass)
            return lowPass
        }
    }
}

/// Plays the bundled acoustic guitar bank: twelve recordings from E2, a minor third apart, in
/// four-second slots. Voices are mixed on the audio thread so starts and releases are sample-accurate.
final class GuitarSampler: AudioHubSource {
    private static let voiceCount = 20
    private static let slotSeconds = 4.0
    private static let slotLength = 3.95
    /// The decoded slots open with about 20 ms of near-silence; skipping most of it keeps notes on the beat.
    private static let attackSkip = 0.015
    private static let fftSize = 2048

    // A damped string strike combines a brief scrape with a low body knock.
    private static let muteRate = 32_000.0
    private static let mutedStrike: [Float] = {
        var seed: UInt32 = 7
        var noise = 0.0
        return (0..<1920).map { frame in
            let t = Double(frame) / muteRate
            seed = seed &* 1664525 &+ 1013904223
            noise += 0.45 * (Double(seed) / 2147483648 - 1 - noise)
            let scrape = noise * exp(-130 * t)
            let knock = 0.27 * sin(2 * .pi * 185 * t) * exp(-105 * t)
            return Float(min(1, t / 0.001) * (scrape + knock))
        }
    }()

    let node: AVAudioSourceNode
    private let lock: AudioLock
    private let state: UnsafeMutablePointer<State>
    private let voices: UnsafeMutablePointer<Voice>
    private let ring: UnsafeMutablePointer<Float>
    private var bank: UnsafeMutablePointer<Float>?
    private let fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))
    private var smoothed = [Float](repeating: 0, count: GuitarSampler.fftSize / 2)
    private let hann: [Float] = {
        var window = [Float](repeating: 0, count: GuitarSampler.fftSize)
        vDSP_hann_window(&window, vDSP_Length(GuitarSampler.fftSize), Int32(vDSP_HANN_DENORM))
        return window
    }()

    private struct State {
        var sampleRate: Double = 48_000
        var bank: UnsafeMutablePointer<Float>?
        var bankFrames = 0
        var bankRate: Double = 32_000
        var clock: Int64 = 0
        var ringIndex = 0
        var sounding = false
    }

    private struct Voice {
        var active = false
        var string: Int32 = -1
        var position: Double = 0
        var end: Double = 0
        var step: Double = 0
        var gain: Float = 0
        var delay: Int64 = 0
        var releaseIn: Int64 = -1
        var releasing = false
        var envelope: Float = 1
        var decay: Float = 1
        var toneFilter = GuitarToneFilter()
        var muted = false
        var usesBank = false
        // Triangle fallback when the bank could not be decoded.
        var phase: Float = 0
        var phaseStep: Float = 0
        var age: Int64 = 0
    }

    var isSounding: Bool { lock.withLock { state.pointee.sounding } }
    var isBankLoaded: Bool { bank != nil }
    var sampleRate: Double { lock.withLock { state.pointee.sampleRate } }
    /// Output frames rendered since the engine first started.
    var clock: Int64 { lock.withLock { state.pointee.clock } }

    init() {
        let lock = AudioLock()
        let state = UnsafeMutablePointer<State>.allocate(capacity: 1)
        state.initialize(to: State())
        let voices = UnsafeMutablePointer<Voice>.allocate(capacity: Self.voiceCount)
        voices.initialize(repeating: Voice(), count: Self.voiceCount)
        let ring = UnsafeMutablePointer<Float>.allocate(capacity: Self.fftSize)
        ring.initialize(repeating: 0, count: Self.fftSize)
        let voiceCount = Self.voiceCount
        let ringSize = Self.fftSize
        self.lock = lock
        self.state = state
        self.voices = voices
        self.ring = ring
        let mutedStrike = Self.mutedStrike
        node = AVAudioSourceNode { _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let frames = Int(frameCount)
            memset(out, 0, frames * MemoryLayout<Float>.size)
            lock.withLock {
                let bank = state.pointee.bank
                let limit = Double(state.pointee.bankFrames - 2)
                var sounding = false
                for index in 0..<voiceCount {
                    let v = voices + index
                    guard v.pointee.active else { continue }
                    sounding = true
                    for frame in 0..<frames {
                        if v.pointee.releaseIn == 0 { v.pointee.releasing = true }
                        if v.pointee.releaseIn >= 0 { v.pointee.releaseIn -= 1 }
                        if v.pointee.delay > 0 {
                            v.pointee.delay -= 1
                            if v.pointee.releasing { v.pointee.active = false; break }
                            continue
                        }
                        var sample: Float
                        if v.pointee.muted {
                            let index = Int(v.pointee.position)
                            if index >= mutedStrike.count { v.pointee.active = false; break }
                            sample = mutedStrike[index]
                            v.pointee.position += v.pointee.step
                        } else if v.pointee.usesBank, let bank {
                            let position = v.pointee.position
                            if position >= v.pointee.end || position >= limit { v.pointee.active = false; break }
                            let whole = Int(position)
                            let fraction = Float(position - Double(whole))
                            sample = bank[whole] + (bank[whole + 1] - bank[whole]) * fraction
                            v.pointee.position = position + v.pointee.step
                        } else {
                            let t = Float(v.pointee.age) / Float(state.pointee.sampleRate)
                            if t > 1.5 { v.pointee.active = false; break }
                            let shape = asinf(sinf(v.pointee.phase)) * (2 / .pi)
                            sample = shape * (t < 0.005 ? t / 0.005 : powf(0.001, (t - 0.005) / 1.5)) * 0.2
                            v.pointee.phase += v.pointee.phaseStep
                            v.pointee.age += 1
                        }
                        if v.pointee.releasing {
                            v.pointee.envelope *= v.pointee.decay
                            if v.pointee.envelope < 0.0001 { v.pointee.active = false; break }
                        }
                        out[frame] += v.pointee.toneFilter.process(sample) * v.pointee.gain * v.pointee.envelope
                    }
                }
                var ringIndex = state.pointee.ringIndex
                for frame in 0..<frames {
                    let shaped = tanhf(out[frame] * 0.9)
                    out[frame] = shaped
                    ring[ringIndex] = shaped
                    ringIndex = (ringIndex + 1) % ringSize
                }
                state.pointee.ringIndex = ringIndex
                state.pointee.clock += Int64(frames)
                state.pointee.sounding = sounding
            }
            for buffer in buffers.dropFirst() {
                if let data = buffer.mData { memcpy(data, out, frames * MemoryLayout<Float>.size) }
            }
            return noErr
        }
        AudioHub.shared.register(self)
    }

    /// Decodes the sample bank once. Safe to call from a background queue before first playback.
    func loadBank(from url: URL? = Bundle.main.url(forResource: "acoustic-guitar", withExtension: "mp3")) {
        guard bank == nil, let url, let file = try? AVAudioFile(forReading: url) else { return }
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let channel = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        let copy = UnsafeMutablePointer<Float>.allocate(capacity: frames)
        copy.update(from: channel, count: frames)
        bank = copy
        lock.withLock {
            state.pointee.bank = copy
            state.pointee.bankFrames = frames
            state.pointee.bankRate = format.sampleRate
        }
    }

    func prepare(sampleRate: Double) {
        lock.withLock { state.pointee.sampleRate = sampleRate }
    }

    func silence() {
        lock.withLock {
            for index in 0..<Self.voiceCount { voices[index].active = false }
        }
    }

    /// Starts a note at an absolute output frame, damping whatever that string was playing.
    func pluck(string: Int, pitch: Int?, atFrame: Int64, level: Float, tone: GuitarTone = .acoustic) {
        lock.withLock {
            let rate = state.pointee.sampleRate
            let delay = max(0, atFrame - state.pointee.clock)
            damp(string: string, delay: delay, seconds: 0.009, rate: rate)
            guard let free = (0..<Self.voiceCount).first(where: { !voices[$0].active }) else { return }
            var voice = Voice()
            voice.active = true
            voice.usesBank = state.pointee.bank != nil
            voice.toneFilter = GuitarToneFilter(tone: tone, sampleRate: rate)
            voice.string = Int32(string)
            voice.gain = level * 0.6
            voice.delay = delay
            if let pitch {
                let slot = min(11, max(0, Int((Double(pitch - 40) / 3).rounded())))
                let ratio = pow(2, Double(pitch - 40 - slot * 3) / 12)
                let slotStart = Double(slot) * Self.slotSeconds * state.pointee.bankRate
                voice.position = slotStart + Self.attackSkip * state.pointee.bankRate
                voice.end = slotStart + Self.slotLength * state.pointee.bankRate
                voice.step = ratio * state.pointee.bankRate / rate
                voice.phaseStep = Float(2 * .pi * 440 * pow(2, Double(pitch - 69) / 12) / rate)
            } else {
                voice.muted = true
                voice.step = Self.muteRate / rate * (1 + 0.04 * Double(5 - string))
            }
            voices[free] = voice
        }
    }

    /// Lets every string not in `keeping` ring out quickly, as a strum mutes the strings it skips.
    func damp(except keeping: Set<Int>, atFrame: Int64) {
        lock.withLock {
            let delay = max(0, atFrame - state.pointee.clock)
            for string in 0..<6 where !keeping.contains(string) {
                damp(string: string, delay: delay, seconds: 0.012, rate: state.pointee.sampleRate)
            }
        }
    }

    func releaseAll(seconds: Double) {
        lock.withLock {
            for string in 0..<6 {
                damp(string: string, delay: 0, seconds: seconds, rate: state.pointee.sampleRate)
            }
        }
    }

    /// Call with the lock held.
    private func damp(string: Int, delay: Int64, seconds: Double, rate: Double) {
        for index in 0..<Self.voiceCount where voices[index].active && voices[index].string == Int32(string) {
            guard !voices[index].releasing, voices[index].releaseIn < 0 else { continue }
            voices[index].releaseIn = delay
            voices[index].decay = Float(exp(-1 / (seconds * rate)))
        }
    }

    /// Log-spaced spectrum peaks, 0...1, matching the web analyser the wave is tuned against.
    func bands(_ count: Int = 24) -> [Float] {
        guard let fft else { return [Float](repeating: 0, count: count) }
        let size = Self.fftSize
        let half = size / 2
        var recent = [Float](repeating: 0, count: size)
        let rate = lock.withLock { () -> Double in
            let start = state.pointee.ringIndex
            for index in 0..<size { recent[index] = ring[(start + index) % size] }
            return state.pointee.sampleRate
        }
        var window = [Float](repeating: 0, count: size)
        vDSP_vmul(recent, 1, hann, 1, &window, 1, vDSP_Length(size))
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                guard let realBase = realPointer.baseAddress, let imaginaryBase = imaginaryPointer.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
                window.withUnsafeBufferPointer { raw in
                    raw.baseAddress?.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, 11, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }
        var result = [Float](repeating: 0, count: count)
        for index in 0..<half {
            // zrip scales by 2; the analyser reports |X| / N.
            let magnitude = magnitudes[index] / Float(2 * size)
            smoothed[index] = smoothed[index] * 0.72 + magnitude * 0.28
        }
        let bin: (Double) -> Int = { min(half - 1, Int($0 * Double(size) / rate)) }
        for band in 0..<count {
            let low = bin(75 * pow(64, Double(band) / Double(count)))
            let high = max(low, bin(75 * pow(64, Double(band + 1) / Double(count))))
            var peak: Float = 0
            for index in low...high { peak = max(peak, smoothed[index]) }
            let decibels = 20 * log10f(max(peak, 1e-7))
            result[band] = min(1, max(0, (decibels + 100) / 70))
        }
        return result
    }
}
