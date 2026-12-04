import AVFoundation
import Observation
import UIKit

/// Plays a tab section on the sampled guitar, with looping, three speeds and a live tempo.
@Observable
final class TabPlayer {
    static let speeds: [Double] = [0.5, 0.75, 1]

    private(set) var isPlaying = false
    private(set) var isLooping = false
    private(set) var speed: Double = 1
    private(set) var score: PlaybackScore?

    /// Fires on the main queue as each note group sounds: note count, and whether it is a downbeat.
    @ObservationIgnored var onStrum: ((Int, Bool) -> Void)?
    @ObservationIgnored var onFailure: (() -> Void)?

    @ObservationIgnored private let sampler = GuitarSampler()
    @ObservationIgnored private let queue = DispatchQueue(label: "reps.tab-player", qos: .userInteractive)
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var transport = Transport()
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private struct Transport {
        var generation = UUID()
        var running = false
        var tone: GuitarTone = .acoustic
        var tempo: Double = 90
        var beats = 4
        var unit = 4
        var speed: Double = 1
        var next = 0
        var cycle = 0
        var lastCycle = 0
        var originBar: Double = 0
        var originFrame: Int64 = 0
        var firstFrame: Int64 = 0
        var barSeconds: Double = 2

        var barDuration: Double {
            let compound = unit == 8 && beats >= 6 && beats % 3 == 0
            return 60 / min(350, max(20, tempo)) * Double(beats) / (compound ? 3 : 1) / speed
        }
    }

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        })
        observers.append(center.addObserver(forName: AudioHub.didStop, object: nil, queue: .main) { [weak self] _ in
            self?.finish(decay: 0.009)
        })
        queue.async { [sampler] in sampler.loadBank() }
    }

    deinit {
        timer?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Follows the metronome: set whenever the song's tempo changes, even mid-playback.
    var tempo: Double {
        get { lock.withLock { transport.tempo } }
        set { lock.withLock { transport.tempo = newValue } }
    }

    /// Position in bars within the section, nil when stopped. Cheap enough to read every frame.
    var position: Double? {
        guard let bars = score?.bars.count, bars > 0 else { return nil }
        let now = sampler.clock
        let rate = sampler.sampleRate
        return lock.withLock { () -> Double? in
            guard transport.running else { return nil }
            let progress = transport.originBar + Double(now - transport.originFrame) / rate / transport.barSeconds
            return max(0, progress).truncatingRemainder(dividingBy: Double(bars))
        }
    }

    /// Seconds since playback started, for the wave.
    var elapsed: TimeInterval {
        let now = sampler.clock
        let rate = sampler.sampleRate
        return lock.withLock { transport.running ? max(0, Double(now - transport.firstFrame) / rate) : 0 }
    }

    /// Spectrum levels for the wave while playing.
    func levels(_ count: Int = 24) -> [Float] {
        (isPlaying || guideClock != nil) ? sampler.bands(count) : [Float](repeating: 0, count: count)
    }

    func load(_ score: PlaybackScore?, beats: Int, unit: Int) {
        stop()
        self.score = score
        lock.withLock {
            transport.beats = max(1, beats)
            transport.unit = unit
        }
    }

    func setSpeed(_ value: Double) {
        speed = value
        lock.withLock { transport.speed = value }
    }

    func setTone(_ tone: GuitarTone) {
        lock.withLock { transport.tone = tone }
    }

    func setLooping(_ value: Bool) {
        isLooping = value
        guard let bars = score?.bars.count, bars > 0 else { return }
        let now = sampler.clock
        let rate = sampler.sampleRate
        lock.withLock {
            guard transport.running else { return }
            let bar = max(0, transport.originBar + Double(now - transport.originFrame) / rate / transport.barSeconds)
            transport.lastCycle = value ? .max : Int(bar / Double(bars))
        }
    }

    func toggle() {
        isPlaying ? stop() : play()
    }

    func play(repeatRange: Bool? = nil) {
        guard !isPlaying, let score, !score.bars.isEmpty else { return }
        do {
            try AudioHub.shared.start()
        } catch {
            onFailure?()
            return
        }
        let generation = UUID()
        let start = sampler.clock + Int64(0.045 * sampler.sampleRate)
        lock.withLock {
            transport.generation = generation
            transport.next = 0
            transport.cycle = 0
            transport.lastCycle = (repeatRange ?? isLooping) ? .max : 0
            transport.originBar = 0
            transport.originFrame = start
            transport.firstFrame = start
            transport.barSeconds = transport.barDuration
            transport.running = true
        }
        isPlaying = true
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(25), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.schedule(score, generation: generation) }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        finish(decay: 0.009)
    }

    private func finish(decay: Double) {
        guard isPlaying else { return }
        lock.withLock { transport.running = false }
        timer?.cancel()
        timer = nil
        sampler.releaseAll(seconds: decay)
        isPlaying = false
        AudioHub.shared.releaseWhenIdle()
    }

    /// A short lookahead on Spotify's clock, sharing the practice sampler and tone.
    @ObservationIgnored private var guidePrimed = false
    @ObservationIgnored private var guideNext = 0
    @ObservationIgnored private var guideClock: (position: Double, host: Double)?
    @ObservationIgnored private var guideEvents: [(seconds: Double, event: PlaybackScore.Event)] = []

    func prepareGuide(_ cue: SectionRecordingCue, capoOffset: Int) {
        guideNext = 0
        guideClock = nil
        guideEvents = (score?.events ?? []).compactMap { event in
            guard let time = cue.seconds(atBar: event.at) else { return nil }
            let notes = event.notes.map { PlaybackScore.Note(string: $0.string, pitch: $0.pitch.map { $0 + capoOffset }) }
            return (time, PlaybackScore.Event(at: event.at, notes: notes))
        }
    }

    func primeGuide() throws {
        try AudioHub.shared.start()
        guidePrimed = true
    }

    func silenceGuide() {
        guard guidePrimed else { return }
        guidePrimed = false
        guideClock = nil
        sampler.silence()
        AudioHub.shared.releaseWhenIdle()
    }

    func soundGuide(at position: Double) throws {
        guard !guideEvents.isEmpty else { return }
        let host = ProcessInfo.processInfo.systemUptime
        if !guidePrimed || !AudioHub.shared.engine.isRunning { try primeGuide() }
        let jumped = guideClock.map { abs((position - $0.position) - (host - $0.host)) >= 0.05 } ?? true
        if jumped {
            sampler.silence()
            guideNext = guideEvents.firstIndex { $0.seconds >= position - 0.045 } ?? guideEvents.count
        }
        guideClock = (position, host)
        let now = sampler.clock, rate = sampler.sampleRate
        let tone = lock.withLock { transport.tone }
        while guideNext < guideEvents.count, guideEvents[guideNext].seconds <= position + 0.075 {
            let (seconds, event) = guideEvents[guideNext]
            if seconds >= position - 0.045 {
                pluck(event, at: now + Int64(max(0.002, seconds - position) * rate),
                      rate: rate, tone: tone, gain: 0.55)
            }
            guideNext += 1
        }
    }

    private func pluck(_ event: PlaybackScore.Event, at frame: Int64, rate: Double, tone: GuitarTone, gain: Float = 1) {
        if event.notes.count >= 3 {
            sampler.damp(except: Set(event.notes.map(\.string)), atFrame: frame)
        }
        let downbeat = event.at.truncatingRemainder(dividingBy: 1) == 0
        let level = gain * Float((downbeat ? 1 : 0.87) / Double(event.notes.count).squareRoot())
        for (order, note) in event.notes.reversed().enumerated() {
            let offset = Int64(Double(order) * tone.stringSpacing * rate)
            sampler.pluck(string: note.string, pitch: note.pitch, atFrame: frame + offset, level: level, tone: tone)
        }
    }

    private func schedule(_ score: PlaybackScore, generation: UUID) {
        let now = sampler.clock
        let rate = sampler.sampleRate
        var ended = false
        var strums: [(Double, Int, Bool)] = []
        lock.withLock {
            guard transport.running, transport.generation == generation else { return }
            let progress = transport.originBar + Double(now - transport.originFrame) / rate / transport.barSeconds
            let duration = transport.barDuration
            if duration != transport.barSeconds {
                transport.originBar = progress
                transport.originFrame = now
                transport.barSeconds = duration
            }
            let bars = score.bars.count
            if transport.lastCycle != .max, progress >= Double(bars * (transport.lastCycle + 1)) {
                ended = true
                return
            }
            while !score.events.isEmpty && transport.cycle <= transport.lastCycle {
                let event = score.events[transport.next]
                let eventBar = Double(transport.cycle * bars) + event.at
                let frame = transport.originFrame + Int64((eventBar - transport.originBar) * duration * rate)
                if frame > now + Int64(0.10 * rate) { break }
                if frame >= now - Int64(0.03 * rate) {
                    let onset = max(now + Int64(0.002 * rate), frame)
                    let downbeat = event.at.truncatingRemainder(dividingBy: 1) == 0
                    pluck(event, at: onset, rate: rate, tone: transport.tone)
                    strums.append((Double(onset - now) / rate, event.notes.count, downbeat))
                }
                transport.next += 1
                if transport.next == score.events.count {
                    transport.next = 0
                    transport.cycle += 1
                }
            }
        }
        for (delay, count, downbeat) in strums {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isPlaying, self.lock.withLock({ self.transport.generation == generation }) else { return }
                self.onStrum?(count, downbeat)
            }
        }
        if ended {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lock.withLock({ self.transport.generation == generation }) else { return }
                self.finish(decay: 0.08)
            }
        }
    }
}
