import AVFoundation
import Observation
import UIKit

enum MetronomeBeat {
    case accent, pulse, beat
}

/// Sample-accurate metronome. Clicks are synthesised on the audio thread; `onBeat` fires on the
/// main queue as each click sounds, for the beat strip and haptics.
@Observable
final class MetronomeEngine: AudioHubSource {
    static let bpmRange = 30...300

    private(set) var bpm = 90
    private(set) var beats = 4
    private(set) var unit = 4
    private(set) var isPlaying = false
    /// Beat sounding now, nil when stopped.
    private(set) var currentBeat: Int?
    /// Increments on every beat, so one-beat meters still animate.
    private(set) var beatCount = 0

    @ObservationIgnored var onBeat: ((Int, MetronomeBeat) -> Void)?
    @ObservationIgnored var onFailure: (() -> Void)?

    var isCompound: Bool { unit == 8 && beats >= 6 && beats % 3 == 0 }
    var isSounding: Bool { isPlaying }

    @ObservationIgnored let node: AVAudioSourceNode
    @ObservationIgnored private let state: UnsafeMutablePointer<State>
    @ObservationIgnored private let lock: AudioLock
    @ObservationIgnored private var poll: DispatchSourceTimer?
    @ObservationIgnored private var seenSerial: UInt64 = 0
    @ObservationIgnored private var taps: [TimeInterval] = []
    @ObservationIgnored private var background: NSObjectProtocol?

    private struct State {
        var running = false
        var sampleRate: Double = 48_000
        var samplesPerBeat: Double = 32_000
        var beats: Int32 = 4
        var compound = false
        var untilNext: Double = 0
        var beatIndex: Int32 = 0
        var clickAge: Int32 = -1
        var clickPhase: Float = 0
        var clickStep: Float = 0
        var clickAmp: Float = 0
        var serial: UInt64 = 0
        var lastBeat: Int32 = 0
    }

    init() {
        let state = UnsafeMutablePointer<State>.allocate(capacity: 1)
        state.initialize(to: State())
        let lock = AudioLock()
        self.state = state
        self.lock = lock
        node = AVAudioSourceNode { _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let frames = Int(frameCount)
            lock.withLock {
                let s = state
                let rate = Float(s.pointee.sampleRate)
                for frame in 0..<frames {
                    if s.pointee.running {
                        if s.pointee.untilNext <= 0 {
                            let index = s.pointee.beatIndex
                            let accent = index == 0
                            let pulse = s.pointee.compound && index % 3 == 0
                            let hertz: Float = accent ? 1250 : pulse ? 1000 : 760
                            s.pointee.clickStep = 2 * .pi * hertz / rate
                            s.pointee.clickAmp = accent || pulse ? 0.5 : 0.3
                            s.pointee.clickPhase = 0
                            s.pointee.clickAge = 0
                            s.pointee.lastBeat = index
                            s.pointee.serial &+= 1
                            s.pointee.beatIndex = (index + 1) % max(1, s.pointee.beats)
                            s.pointee.untilNext += s.pointee.samplesPerBeat
                        }
                        s.pointee.untilNext -= 1
                    }
                    var sample: Float = 0
                    if s.pointee.clickAge >= 0 {
                        let t = Float(s.pointee.clickAge) / rate
                        let envelope = t < 0.002 ? t / 0.002 : expf(-(t - 0.002) / 0.009)
                        sample = sinf(s.pointee.clickPhase) * envelope * s.pointee.clickAmp
                        s.pointee.clickPhase += s.pointee.clickStep
                        s.pointee.clickAge = t > 0.06 ? -1 : s.pointee.clickAge + 1
                    }
                    out[frame] = sample
                }
            }
            for buffer in buffers.dropFirst() {
                if let data = buffer.mData { memcpy(data, out, frames * MemoryLayout<Float>.size) }
            }
            return noErr
        }
        AudioHub.shared.register(self)
        background = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop() }
    }

    deinit {
        poll?.cancel()
        if let background { NotificationCenter.default.removeObserver(background) }
    }

    func setTempo(_ value: Int) {
        let clamped = min(max(value, Self.bpmRange.lowerBound), Self.bpmRange.upperBound)
        guard clamped != bpm else { return }
        bpm = clamped
        push()
    }

    func resetTempo(to value: Int) {
        taps.removeAll()
        setTempo(value)
    }

    func setMeter(beats: Int, unit: Int) {
        self.beats = min(max(beats, 1), 16)
        self.unit = unit
        push()
    }

    /// Returns false when the tap was a bounce and was ignored.
    @discardableResult
    func tap(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if let last = taps.last, now - last > 2.1 { taps = [] }
        if let last = taps.last, now - last < 0.13 { return false }
        taps = Array(taps.suffix(5)) + [now]
        if taps.count > 1, let first = taps.first, now > first {
            setTempo(Int((60 * Double(taps.count - 1) / (now - first)).rounded()))
        }
        return true
    }

    func toggle() {
        isPlaying ? stop() : start()
    }

    func start() {
        guard !isPlaying else { return }
        do {
            try AudioHub.shared.start()
        } catch {
            onFailure?()
            return
        }
        push()
        lock.withLock {
            state.pointee.beatIndex = 0
            state.pointee.untilNext = state.pointee.sampleRate * 0.025
            state.pointee.running = true
            seenSerial = state.pointee.serial
        }
        isPlaying = true
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.report() }
        timer.resume()
        poll = timer
    }

    func stop() {
        guard isPlaying else { return }
        silence()
        AudioHub.shared.releaseWhenIdle()
    }

    func prepare(sampleRate: Double) {
        lock.withLock { state.pointee.sampleRate = sampleRate }
        push()
    }

    func silence() {
        lock.withLock { state.pointee.running = false }
        poll?.cancel()
        poll = nil
        isPlaying = false
        currentBeat = nil
    }

    private func push() {
        let perBeat = 60 / Double(bpm) / (isCompound ? 3 : 1)
        let count = Int32(beats)
        let compound = isCompound
        lock.withLock {
            let samples = perBeat * state.pointee.sampleRate
            state.pointee.samplesPerBeat = samples
            state.pointee.untilNext = min(state.pointee.untilNext, samples)
            state.pointee.beats = count
            state.pointee.compound = compound
            if state.pointee.beatIndex >= count { state.pointee.beatIndex = 0 }
        }
    }

    private func report() {
        let (serial, beat) = lock.withLock { (state.pointee.serial, Int(state.pointee.lastBeat)) }
        guard serial != seenSerial, isPlaying else { return }
        seenSerial = serial
        currentBeat = beat
        beatCount += 1
        let kind: MetronomeBeat = beat == 0 ? .accent : (isCompound && beat % 3 == 0) ? .pulse : .beat
        onBeat?(beat, kind)
    }
}
