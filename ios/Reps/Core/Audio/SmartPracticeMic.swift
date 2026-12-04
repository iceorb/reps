import AVFoundation

/// Reuses the tuner's noise-floor and pitch estimates. A click or a stationary room hum
/// cannot keep proving the player is present. Audio never leaves the input tap.
struct GuitarActivityGate {
    private var previous: TunerSample?
    private var attackAt: Date?
    private var stable = 0

    mutating func hearsGuitar(_ sample: TunerSample?, at now: Date, audibleClick: Bool) -> Bool {
        guard let sample, (60...1350).contains(sample.frequency), sample.clarity >= 0.78,
              !audibleClick || ![760.0, 1000, 1250].contains(where: { abs(log2(sample.frequency / $0)) < 0.035 })
        else {
            previous = nil
            stable = 0
            return false
        }
        let newPitch = previous.map { abs(log2(sample.frequency / $0.frequency)) > 0.045 } ?? true
        let pickedAgain = previous.map { sample.level - $0.level > 0.1 } ?? false
        if newPitch || pickedAgain {
            attackAt = now
            if newPitch { stable = 0 }
        }
        previous = sample
        stable += 1
        return stable >= 4 && now.timeIntervalSince(attackAt ?? .distantPast) < 6
    }
}

@MainActor
final class SmartPracticeMic {
    private var engine: AVAudioEngine?
    private var gate = GuitarActivityGate()
    private var generation = UUID()
    private var reported = Date.distantPast
    private var retryAfter = Date.distantPast

    var listening: Bool { engine?.isRunning == true }
    var heard: ((Date) -> Void)?

    /// Avoid changing the audio session's category under a running speaker or movie.
    /// If mic listening was active first, the other sources share the play-and-record route.
    func reconcile(wanted: Bool, now: Date) {
        let session = AVAudioSession.sharedInstance()
        guard wanted, AVAudioApplication.shared.recordPermission == .granted else { stop(); return }
        if listening { return }
        if engine != nil { stop() }
        guard now >= retryAfter else { return }
        let hub = AudioHub.shared
        if session.category != .playAndRecord, hub.engine.isRunning || (hub.backingPlayer?.rate ?? 0) != 0 { return }
        let candidate = AVAudioEngine()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
            let input = candidate.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            let epoch = generation
            let analyzer = TunerAnalyzer(sampleRate: format.sampleRate) { [weak self] sample in
                DispatchQueue.main.async {
                    guard let self, self.generation == epoch else { return }
                    let now = Date()
                    let metro = MetronomeController.shared
                    if self.gate.hearsGuitar(sample, at: now, audibleClick: metro.engine.isPlaying && !metro.hapticsOnly),
                       now.timeIntervalSince(self.reported) >= 0.2 {
                        self.reported = now
                        self.heard?(now)
                    }
                }
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in analyzer.consume(buffer) }
            engine = candidate
            candidate.prepare()
            try candidate.start()
            hub.practiceInputActive = true
        } catch {
            stop()
            retryAfter = now.addingTimeInterval(8)
            if !hub.engine.isRunning, hub.backingPlayer == nil {
                try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    func stop() {
        guard let engine else { return }
        generation = UUID()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        gate = GuitarActivityGate()
        let hub = AudioHub.shared
        hub.practiceInputActive = false
        if !hub.engine.isRunning, hub.backingPlayer == nil {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
