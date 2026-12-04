import AVFoundation

/// A sound generator rendered on the audio thread and mixed by `AudioHub`.
protocol AudioHubSource: AnyObject {
    var node: AVAudioSourceNode { get }
    var isSounding: Bool { get }
    func prepare(sampleRate: Double)
    func silence()
}

/// One shared engine for the metronome and tab playback, so both stay on the same clock.
final class AudioHub {
    static let shared = AudioHub()
    /// Posted on the main queue when a call, route change or engine reset stopped the audio.
    static let didStop = Notification.Name("AudioHub.didStop")

    weak var backingPlayer: AVPlayer?
    var practiceInputActive = false
    var hasGuitarOutput: Bool { sources.contains { $0 is GuitarSampler && $0.isSounding } }
    let engine = AVAudioEngine()
    private(set) var sampleRate: Double = 48_000
    private var sources: [AudioHubSource] = []
    private var attached = Set<ObjectIdentifier>()
    private var idleWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.began.rawValue { self?.halt() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.halt()
        })
    }

    func register(_ source: AudioHubSource) {
        guard !sources.contains(where: { $0 === source }) else { return }
        sources.append(source)
    }

    /// Starts the engine if needed. Mixes with other apps so a lesson or backing track keeps playing.
    func start() throws {
        idleWork?.cancel()
        let running = engine.isRunning
        if !running {
            let session = AVAudioSession.sharedInstance()
            if !practiceInputActive {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try session.setActive(true)
            let hardware = engine.outputNode.outputFormat(forBus: 0).sampleRate
            sampleRate = hardware > 0 ? hardware : 48_000
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        for source in sources {
            let isNew = attached.insert(ObjectIdentifier(source)).inserted
            if isNew { engine.attach(source.node) }
            // A source registered while the engine runs still needs wiring; the rest keep their connection.
            guard isNew || !running else { continue }
            engine.disconnectNodeOutput(source.node)
            engine.connect(source.node, to: engine.mainMixerNode, format: format)
            source.prepare(sampleRate: sampleRate)
        }
        guard !running else { return }
        engine.prepare()
        try engine.start()
    }

    /// Pauses the engine once nothing has sounded for a moment, so tails are not cut.
    func releaseWhenIdle() {
        idleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.sources.contains(where: { $0.isSounding }) else { return }
            self.engine.pause()
            guard self.backingPlayer == nil, !self.practiceInputActive else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    /// Silences everything now, e.g. before the tuner takes the microphone.
    func stopAll() {
        if engine.isRunning { halt() }
    }

    private func halt() {
        sources.forEach { $0.silence() }
        engine.stop()
        NotificationCenter.default.post(name: AudioHub.didStop, object: self)
    }
}

/// A tiny lock for state shared with the audio thread. Critical sections stay a few instructions long.
final class AudioLock {
    private let raw: UnsafeMutablePointer<os_unfair_lock>

    init() {
        raw = .allocate(capacity: 1)
        raw.initialize(to: os_unfair_lock())
    }

    deinit {
        raw.deinitialize(count: 1)
        raw.deallocate()
    }

    @inline(__always) func withLock<T>(_ body: () -> T) -> T {
        os_unfair_lock_lock(raw)
        defer { os_unfair_lock_unlock(raw) }
        return body()
    }
}
