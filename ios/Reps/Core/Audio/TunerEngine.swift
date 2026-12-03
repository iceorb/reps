import AVFoundation
import Observation

/// One analysed slice of microphone input.
struct TunerSample: Equatable, Sendable {
    /// Hz.
    var frequency: Double
    /// 0...1; how periodic the slice was.
    var clarity: Double
    /// 0...1 loudness, for visuals only.
    var level: Double
}

/// Listens on the microphone while the tuner is open and reports the pitch it hears; it can
/// also sound a reference note to tune against by ear.
@MainActor
@Observable
final class TunerEngine {
    enum State: Equatable {
        case idle, starting, listening
        /// The user refused microphone access.
        case denied
        /// No usable input, or the audio session could not start.
        case unavailable
    }

    private(set) var state: State = .idle
    /// Each analysed slice, on the main actor; nil while the input is quiet or unpitched.
    @ObservationIgnored var onSample: ((TunerSample?) -> Void)?

    /// How long a reference note rings.
    static let toneSeconds = 2.0

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private var player: AVAudioPlayerNode?
    @ObservationIgnored private var toneFormat: AVAudioFormat?
    @ObservationIgnored private var tones: [Int: AVAudioPCMBuffer] = [:]
    /// Input is ignored until this moment, so the tuner does not grade its own reference note.
    @ObservationIgnored private var deafUntil = Date.distantPast

    func start() async {
        guard state != .starting, state != .listening else { return }
        state = .starting
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .denied
            return
        }
        // Closed while the permission prompt was up.
        guard state == .starting else { return }
        AudioHub.shared.stopAll()
        do {
            let session = AVAudioSession.sharedInstance()
            // Measurement mode turns off the system's gain control and voice processing, which bend pitch readings.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker])
            try? session.setPreferredIOBufferDuration(0.02)
            try session.setActive(true)
            if session.isInputGainSettable { try? session.setInputGain(1) }
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            let analyzer = TunerAnalyzer(sampleRate: format.sampleRate) { [weak self] sample in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.onSample?(Date() < self.deafUntil ? nil : sample)
                    }
                }
            }
            let player = AVAudioPlayerNode()
            engine.attach(player)
            let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            if outputRate > 0, let toneFormat = AVAudioFormat(standardFormatWithSampleRate: outputRate, channels: 1) {
                engine.connect(player, to: engine.mainMixerNode, format: toneFormat)
                self.player = player
                self.toneFormat = toneFormat
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in analyzer.consume(buffer) }
            engine.prepare()
            try engine.start()
            self.engine = engine
            interruption = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.stop() }
            }
            state = .listening
        } catch {
            teardown()
            state = .unavailable
        }
    }

    func stop() {
        guard state != .idle else { return }
        teardown()
        state = .idle
    }

    /// Sounds a plucked reference note; false when the tuner is not running.
    @discardableResult
    func playTone(_ note: TunerNote) -> Bool {
        guard state == .listening, let player, let toneFormat,
              let buffer = tones[note.midi] ?? Self.pluck(note.frequency, format: toneFormat) else { return false }
        tones[note.midi] = buffer
        deafUntil = Date().addingTimeInterval(Self.toneSeconds + 0.25)
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
        return true
    }

    /// A plucked-string tone built from exact harmonics, so its pitch is right to a fraction of a cent.
    private static func pluck(_ frequency: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(rate * toneSeconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let partials = (1...8).filter { Double($0) * frequency < rate * 0.45 }
        for index in 0..<Int(frames) {
            let time = Double(index) / rate
            var value = 0.0
            for partial in partials {
                let order = Double(partial)
                // Upper partials start quieter and die sooner, as on a real string.
                value += pow(order, -1.2) * exp(-time * (1.5 + 0.9 * order)) * sin(2 * .pi * frequency * order * time)
            }
            let attack = min(1, time / 0.004), release = min(1, (toneSeconds - time) / 0.06)
            samples[index] = Float(value * 0.55 * attack * release)
        }
        return buffer
    }

    private func teardown() {
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        player?.stop()
        player = nil
        toneFormat = nil
        tones.removeAll()
        deafUntil = .distantPast
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        // Back to playback, so the metronome and other apps' music are not left in call-quality routing.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Buffers microphone audio and runs the detector off the main thread, one estimate per hop.
private final class TunerAnalyzer: @unchecked Sendable {
    private static let hop = 1024

    private var detector: PitchDetector
    private var gate = NoiseGate()
    private var window = [Float](repeating: 0, count: PitchDetector.windowSize)
    private var filled = 0
    private var pending = 0
    private let emit: (TunerSample?) -> Void

    init(sampleRate: Double, emit: @escaping (TunerSample?) -> Void) {
        detector = PitchDetector(sampleRate: sampleRate)
        self.emit = emit
    }

    func consume(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        var offset = 0
        while offset < count {
            let take = min(Self.hop - pending, count - offset)
            append(channel + offset, take)
            pending += take
            offset += take
            if pending == Self.hop {
                pending = 0
                analyse()
            }
        }
    }

    private func append(_ samples: UnsafePointer<Float>, _ count: Int) {
        let size = window.count
        window.withUnsafeMutableBufferPointer { store in
            guard let base = store.baseAddress else { return }
            memmove(base, base + count, (size - count) * MemoryLayout<Float>.stride)
            memcpy(base + size - count, samples, count * MemoryLayout<Float>.stride)
        }
        filled = min(size, filled + count)
    }

    private func analyse() {
        guard filled == window.count else { return }
        let sample: TunerSample? = window.withUnsafeBufferPointer { store in
            guard let base = store.baseAddress else { return nil }
            let rms = PitchDetector.rms(base, count: store.count)
            let estimate = detector.detect(base, gate: gate.threshold)
            gate.update(rms: rms, heard: estimate != nil)
            guard let estimate else { return nil }
            let decibels = 20 * log10(Double(max(rms, 1e-6)))
            return TunerSample(frequency: estimate.frequency, clarity: estimate.clarity,
                               level: min(1, max(0, (decibels + 62) / 44)))
        }
        emit(sample)
    }
}
