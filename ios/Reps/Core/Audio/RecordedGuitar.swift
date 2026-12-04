import AVFoundation

/// Each zone points to a single recorded take inside a gapless-decoded audio sprite.
struct GuitarSampleZone: Decodable {
    let bank: String
    let string: Int        // Tab order, high E = 0. -1 for a pitch-indexed recording.
    let root: Int
    let velocity: Double
    let take: Int
    let start: Double
    let duration: Double
    let articulation: String
}

/// Built once per instrument on the loading queue. Selection runs on the scheduling
/// thread, never inside the audio callback.
struct GuitarSampleMap {
    struct Choice {
        let layerID: Int
        let takes: [GuitarSampleZone]
    }

    private struct Key: Hashable {
        let string: Int
        let muted: Bool
    }
    private struct Root {
        let pitch: Int
        let layers: [Choice]
    }
    private var roots: [Key: [Root]] = [:]

    init(_ zones: [GuitarSampleZone]) {
        var id = 0
        let grouped = Dictionary(grouping: zones, by: { Key(string: $0.string, muted: $0.articulation == "mute") })
        for (key, entries) in grouped {
            roots[key] = Dictionary(grouping: entries, by: \.root).map { pitch, samples in
                let layers = Dictionary(grouping: samples, by: \.velocity).sorted { $0.key < $1.key }.map { _, takes in
                    defer { id += 1 }
                    return Choice(layerID: id, takes: takes.sorted { $0.take < $1.take })
                }
                return Root(pitch: pitch, layers: layers)
            }.sorted { $0.pitch < $1.pitch }
        }
    }

    func choose(string: Int, pitch: Int, velocity: Double, muted: Bool) -> Choice? {
        func nearest(_ string: Int) -> Root? {
            roots[Key(string: string, muted: muted)]?.min { abs($0.pitch - pitch) < abs($1.pitch - pitch) }
        }
        var selected = nearest(string)
        if selected == nil || (!muted && abs(selected!.pitch - pitch) > 5) {
            // Prefer the physical string for nearby frets. When it has no sample in
            // range, avoid severely transposing it if another string has that pitch.
            for candidateString in [-1, 0, 1, 2, 3, 4, 5] where candidateString != string {
                guard let candidate = nearest(candidateString) else { continue }
                if selected == nil || abs(candidate.pitch - pitch) < abs(selected!.pitch - pitch) {
                    selected = candidate
                }
            }
        }
        return selected?.layers.min { abs($0.takes[0].velocity - velocity) < abs($1.takes[0].velocity - velocity) }
    }
}

final class RecordedGuitarBank {
    let map: GuitarSampleMap
    let rate: Double
    let frames: Int
    let samples: UnsafePointer<Int16>
    // Retains the allocation behind samples. Mono Int16 uses half the memory of Float32.
    private let buffer: AVAudioPCMBuffer

    init?(url: URL, zones: [GuitarSampleZone]) {
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false),
              file.length > 1, file.length < AVAudioFramePosition(UInt32.max) else { return nil }
        let format = file.processingFormat
        guard let decoded = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: decoded)) != nil, let data = decoded.int16ChannelData?[0] else { return nil }
        let seconds = Double(decoded.frameLength) / format.sampleRate
        let valid = zones.filter {
            (-1...5).contains($0.string) && (0...127).contains($0.root) && (0...1).contains($0.velocity)
                && $0.start >= 0 && $0.duration >= 0.01 && $0.start + $0.duration <= seconds + 0.015
                && ["sustain", "mute"].contains($0.articulation)
        }
        guard valid.contains(where: { $0.articulation == "sustain" }) else { return nil }
        buffer = decoded
        samples = UnsafePointer(data)
        frames = Int(decoded.frameLength)
        rate = format.sampleRate
        map = GuitarSampleMap(valid)
    }
}

/// The released Acoustic and Electric lead voices both read this original Float32
/// recording. AVAudioFile's decoded samples are shared unchanged by every player.
final class ClassicGuitarBank {
    static let shared: ClassicGuitarBank? = {
        guard let url = Bundle.main.url(forResource: "acoustic-guitar", withExtension: "mp3") else { return nil }
        return ClassicGuitarBank(url: url)
    }()

    let buffer: AVAudioPCMBuffer
    let samples: UnsafePointer<Float>
    let frames: Int
    let rate: Double

    private init?(url: URL) {
        guard let file = try? AVAudioFile(forReading: url),
              let decoded = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: decoded)) != nil, let samples = decoded.floatChannelData?[0] else { return nil }
        buffer = decoded
        self.samples = UnsafePointer(samples)
        frames = Int(decoded.frameLength)
        rate = file.processingFormat.sampleRate
    }
}

/// Swift initializes this immutable bank once, on demand, on the instrument loader.
enum GuitarRecordingLibrary {
    private struct Manifest: Decodable {
        let version: Int
        let banks: [String: String]
        let samples: [GuitarSampleZone]
    }

    static let fingerstyle: RecordedGuitarBank? = {
        guard let index = Bundle.main.url(forResource: "guitar-library", withExtension: "json"),
              let data = try? Data(contentsOf: index),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.version == 1,
              let filename = manifest.banks["fingerstyle"],
              let url = Bundle.main.url(forResource: filename, withExtension: nil) else { return nil }
        return RecordedGuitarBank(url: url, zones: manifest.samples.filter { $0.bank == "fingerstyle" })
    }()
}
