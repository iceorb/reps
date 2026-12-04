import AVFoundation
import Accelerate

enum GuitarTone: String, CaseIterable {
    case acoustic = "Acoustic"
    case fingerstyle = "Fingerstyle"
    case electricLead = "Electric lead"

    static func preferred(for songID: String, defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "practice.guitarTone." + songID).flatMap(Self.init(rawValue:))
            ?? ArrangementRatings.catalog.songs[songID]?.guitarTone.flatMap(Self.init(rawValue:))
            ?? .acoustic
    }

    func save(for songID: String, defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "practice.guitarTone." + songID)
    }

    /// Fingerpicked chord tones are pinched together instead of brushed in a downstroke.
    var stringSpacing: Double { self == .fingerstyle ? 0.0015 : 0.008 }
}

/// Accents and thumb balance for the recorded fingerpicked instrument.
struct FingerstyleStroke {
    let strength: Double

    init(bar: Double, beats: Int) {
        let fraction = bar - floor(bar)
        let pulse = fraction * Double(max(1, beats))
        let accent = fraction < 0.001 ? 0.80 : abs(pulse - pulse.rounded()) < 0.001 ? 0.72 : 0.62
        strength = accent - 0.08
    }

    func velocity(string: Int, melody: Int, count: Int) -> Double {
        guard count > 1 else { return strength }
        if string == melody { return strength + 0.06 }
        return strength - (string >= 3 ? 0.08 : 0)
    }
}

/// Acoustic passes the original recording through. Electric uses its released
/// overdrive and speaker filter. Nylon retains the attack of the recorded fingers.
struct GuitarToneFilter {
    let tone: GuitarTone
    private let smoothing: Float
    private let brightness: Float
    private var low: Float = 0

    init(tone: GuitarTone = .acoustic, sampleRate: Double = 48_000, velocity: Double = 0.72, string: Int = 2, palmMuted: Bool = false) {
        self.tone = tone
        let force = min(1, max(0, velocity))
        let cutoff = tone == .electricLead ? 2_700 : (palmMuted ? 2_100 : 3_200 + 2_000 * force)
        smoothing = Float(1 - exp(-2 * .pi * cutoff / sampleRate))
        brightness = palmMuted ? 0.34 : Float(min(1, 0.78 + 0.21 * force - 0.018 * Double(string)))
    }

    @inline(__always) mutating func process(_ sample: Float) -> Float {
        switch tone {
        case .acoustic:
            return sample
        case .electricLead:
            let driven = 0.33 * tanhf(6 * sample)
            low += smoothing * (driven - low)
            return low
        case .fingerstyle:
            low += smoothing * (sample - low)
            return low + brightness * (sample - low)
        }
    }
}

/// Voices refer directly to a bounded region of an immutable recording. Only the
/// small voice array, output clock and meter buffer are shared with the audio callback.
final class GuitarSampler: AudioHubSource {
    private static let voiceCount = 32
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
    private final class RenderMemory {
        let state = UnsafeMutablePointer<State>.allocate(capacity: 1)
        let voices = UnsafeMutablePointer<Voice>.allocate(capacity: GuitarSampler.voiceCount)
        let ring = UnsafeMutablePointer<Float>.allocate(capacity: GuitarSampler.fftSize)

        init() {
            state.initialize(to: State())
            voices.initialize(repeating: Voice(), count: GuitarSampler.voiceCount)
            ring.initialize(repeating: 0, count: GuitarSampler.fftSize)
        }

        deinit {
            state.deinitialize(count: 1); state.deallocate()
            voices.deinitialize(count: GuitarSampler.voiceCount); voices.deallocate()
            ring.deinitialize(count: GuitarSampler.fftSize); ring.deallocate()
        }
    }

    private let state: UnsafeMutablePointer<State>
    private let voices: UnsafeMutablePointer<Voice>
    private let ring: UnsafeMutablePointer<Float>
    private let schedulingLock = NSLock()
    private var ready: Set<GuitarTone> = []
    private var classic: ClassicGuitarBank?
    private var nylon: RecordedGuitarBank?
    private var nextTake: [Int: Int] = [:]
    private var strokes = [Int](repeating: 0, count: 6)
    private static let touch = [0.0, -0.041, 0.018, -0.023, 0.036, -0.011, 0.027]
    private let fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))
    private var smoothed = [Float](repeating: 0, count: GuitarSampler.fftSize / 2)
    private let hann: [Float] = {
        var window = [Float](repeating: 0, count: GuitarSampler.fftSize)
        vDSP_hann_window(&window, vDSP_Length(GuitarSampler.fftSize), Int32(vDSP_HANN_DENORM))
        return window
    }()

    private struct State {
        var sampleRate: Double = 48_000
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
        var palmAfter = -1
        var palmDecay: Float = 1
        var muted = false
        var classicSamples: UnsafePointer<Float>?
        var samples: UnsafePointer<Int16>?
        var endFadeStart: Double = 0
        var endFadeScale: Float = 1
        // Backup for an installation where even the legacy recordings are unavailable.
        var phase: Float = 0
        var phaseStep: Float = 0
        var age: Int64 = 0
    }

    var isSounding: Bool { lock.withLock { state.pointee.sounding } }
    func isPrepared(_ tone: GuitarTone) -> Bool { schedulingLock.withLock { ready.contains(tone) } }
    var sampleRate: Double { lock.withLock { state.pointee.sampleRate } }
    /// Output frames rendered since the engine first started.
    var clock: Int64 { lock.withLock { state.pointee.clock } }

    init(registerWithHub: Bool = true) {
        let lock = AudioLock()
        let memory = RenderMemory()
        let voiceCount = Self.voiceCount
        let ringSize = Self.fftSize
        self.lock = lock
        self.state = memory.state
        self.voices = memory.voices
        self.ring = memory.ring
        let mutedStrike = Self.mutedStrike
        node = AVAudioSourceNode { _, _, frameCount, bufferList in
            let state = memory.state, voices = memory.voices, ring = memory.ring
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let frames = Int(frameCount)
            memset(out, 0, frames * MemoryLayout<Float>.size)
            lock.withLock {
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
                        } else if let data = v.pointee.classicSamples {
                            let position = v.pointee.position
                            if position >= v.pointee.end { v.pointee.active = false; break }
                            let whole = Int(position)
                            let fraction = Float(position - Double(whole))
                            sample = data[whole] + (data[whole + 1] - data[whole]) * fraction
                            v.pointee.position = position + v.pointee.step
                        } else if let data = v.pointee.samples {
                            let position = v.pointee.position
                            if position >= v.pointee.end { v.pointee.active = false; break }
                            let whole = Int(position)
                            let a = Float(data[whole])
                            sample = (a + Float(position - Double(whole)) * (Float(data[whole + 1]) - a)) / 32_768
                            if position > v.pointee.endFadeStart {
                                sample *= Float(v.pointee.end - position) * v.pointee.endFadeScale
                            }
                            v.pointee.position = position + v.pointee.step
                        } else {
                            let t = Float(v.pointee.age) / Float(state.pointee.sampleRate)
                            if t > 1.5 { v.pointee.active = false; break }
                            let shape = asinf(sinf(v.pointee.phase)) * (2 / .pi)
                            sample = shape * (t < 0.005 ? t / 0.005 : powf(0.001, (t - 0.005) / 1.5)) * 0.2
                            v.pointee.phase += v.pointee.phaseStep
                            v.pointee.age += 1
                        }
                        if v.pointee.palmAfter >= 0 {
                            if v.pointee.palmAfter == 0 {
                                v.pointee.envelope *= v.pointee.palmDecay
                                if v.pointee.envelope < 0.0001 { v.pointee.active = false; break }
                            } else { v.pointee.palmAfter -= 1 }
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
        if registerWithHub { AudioHub.shared.register(self) }
    }

    deinit {
        if let fft { vDSP_destroy_fftsetup(fft) }
    }

    /// Loading and decoding are done off the audio thread and shared across sampler instances.
    func loadBank(for tone: GuitarTone = .acoustic) {
        guard !isPrepared(tone) else { return }
        if tone == .fingerstyle, let bank = GuitarRecordingLibrary.fingerstyle {
            schedulingLock.withLock {
                nylon = bank
                ready.insert(.fingerstyle)
            }
        } else {
            let bank = ClassicGuitarBank.shared
            schedulingLock.withLock {
                classic = bank
                ready.formUnion([.acoustic, .electricLead, tone])
            }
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

    func strike(_ event: PlaybackScore.Event, at frame: Int64, rate: Double, tone: GuitarTone,
                beats: Int, gain: Float = 1) {
        let count = event.notes.count
        guard let melody = event.notes.compactMap({ $0.pitch == nil ? nil : $0.string }).min() ?? event.notes.first?.string else { return }
        if count >= 3 {
            damp(except: Set(event.notes.map(\.string)), atFrame: frame)
        }
        let stroke = FingerstyleStroke(bar: event.at, beats: beats)
        let downbeat = event.at.truncatingRemainder(dividingBy: 1) == 0
        let level = gain * Float((downbeat ? 1 : 0.87) / Double(count).squareRoot())
        for (order, note) in event.notes.reversed().enumerated() {
            let velocity = stroke.velocity(string: note.string, melody: melody, count: count)
            let offset = Int64(Double(order) * tone.stringSpacing * rate)
            pluck(string: note.string, pitch: note.pitch, atFrame: frame + offset, level: level,
                  tone: tone, velocity: velocity, palmMuted: note.palmMuted)
        }
    }

    /// Starts a note at an absolute output frame, damping whatever that string was playing.
    func pluck(string: Int, pitch: Int?, atFrame: Int64, level: Float, tone: GuitarTone = .acoustic,
               velocity: Double = 0.72, palmMuted: Bool = false) {
        guard (0..<6).contains(string) else { return }
        let rate = sampleRate
        // The rendering lock below only takes a completed voice. Map lookup, velocity
        // selection and DSP coefficient calculations cannot hold up the output callback.
        let voice = schedulingLock.withLock { () -> Voice in
            var voice = Voice()
            voice.string = Int32(string)
            if tone != .fingerstyle || nylon == nil {
                voice.gain = level * 0.6
                voice.toneFilter = GuitarToneFilter(tone: tone, sampleRate: rate)
                if let pitch {
                    if let bank = classic {
                        let slot = min(11, max(0, Int((Double(pitch - 40) / 3).rounded())))
                        let slotStart = Double(slot) * 4 * bank.rate
                        voice.classicSamples = bank.samples
                        voice.position = slotStart + 0.015 * bank.rate
                        voice.end = min(slotStart + 3.95 * bank.rate, Double(bank.frames - 2))
                        voice.step = pow(2, Double(pitch - 40 - slot * 3) / 12) * bank.rate / rate
                    }
                    voice.phaseStep = Float(2 * .pi * 440 * pow(2, Double(pitch - 69) / 12) / rate)
                } else {
                    voice.muted = true
                    voice.step = Self.muteRate / rate * (1 + 0.04 * Double(5 - string))
                }
                return voice
            }
            let stroke = strokes[string]
            strokes[string] = (stroke + 1) % Self.touch.count
            let force = max(0, min(1, velocity + Self.touch[stroke]))
            voice.gain = level * Float(0.64 + 0.18 * force)
            voice.toneFilter = GuitarToneFilter(tone: tone, sampleRate: rate, velocity: force, string: string, palmMuted: palmMuted)
            if palmMuted, pitch != nil {
                voice.palmAfter = Int(0.014 * rate)
                voice.palmDecay = Float(exp(-1 / ((0.045 + 0.003 * Double(string)) * rate)))
            }
            let target = pitch ?? [64, 59, 55, 50, 45, 40][string]
            if let bank = nylon,
               let group = bank.map.choose(string: string, pitch: target, velocity: force, muted: pitch == nil) {
                let key = group.layerID
                let index = nextTake[key, default: 0]
                let zone = group.takes[index]
                nextTake[key] = (index + 1) % group.takes.count
                voice.samples = bank.samples
                voice.position = zone.start * bank.rate
                voice.end = min(Double(bank.frames - 1), (zone.start + zone.duration) * bank.rate)
                let ratio = pitch.map { pow(2.0, Double($0 - zone.root) / 12) } ?? 1
                voice.step = ratio * bank.rate / rate
                let fade = min(0.009 * bank.rate, (voice.end - voice.position) / 2)
                voice.endFadeStart = voice.end - fade
                voice.endFadeScale = Float(1 / max(1, fade))
            } else if let pitch {
                voice.phaseStep = Float(2 * .pi * 440 * pow(2, Double(pitch - 69) / 12) / rate)
            } else {
                voice.muted = true
                voice.step = Self.muteRate / rate * (1 + 0.035 * Double(5 - string) + Self.touch[stroke])
            }
            return voice
        }
        lock.withLock {
            let delay = max(0, atFrame - state.pointee.clock)
            let damping = tone == .fingerstyle ? (pitch == nil ? 0.005 : 0.011 + 0.0015 * Double(string)) : 0.009
            damp(string: string, delay: delay, seconds: damping, rate: rate)
            let voiceLimit = tone == .fingerstyle ? Self.voiceCount : 20
            guard let free = (0..<voiceLimit).first(where: { !voices[$0].active }) else { return }
            voices[free] = voice
            voices[free].delay = delay
            voices[free].active = true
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
            let reschedule = voices[index].toneFilter.tone == .fingerstyle && delay < voices[index].releaseIn
            guard !voices[index].releasing, voices[index].releaseIn < 0 || reschedule else { continue }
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
