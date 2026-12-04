import CryptoKit
import Foundation

/// Times on one particular master. The two ends bound playback; interior marks can follow tempo changes.
struct SectionRecordingCue: Codable, Equatable, Hashable, Sendable {
    struct Mark: Codable, Equatable, Hashable, Sendable {
        var bar: Double
        var seconds: Double
    }

    var trackID: String
    var sectionIndex: Int
    var sectionDigest: String
    var marks: [Mark]
    var capo: Int?
    /// Full chart length when the recorded passage ends before the written section.
    var chartBars: Int?

    static func digest(_ section: TabSection) -> String {
        SHA256.hash(data: Data(section.text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static let bundled: [SectionRecordingCue] = {
        guard let url = Bundle.main.url(forResource: "recording-cues", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cues = try? JSONDecoder().decode([SectionRecordingCue].self, from: data) else { return [] }
        return cues
    }()

    func matches(track: String, section: Int, digest: String, bars: Int) -> Bool {
        guard track == trackID, section == sectionIndex, digest == sectionDigest, bars > 0,
              marks.count >= 2, marks.first?.bar == 0, let end = marks.last?.bar,
              chartBars.map({ $0 == bars && end < Double(bars) }) ?? (end == Double(bars)),
              marks.allSatisfy({ $0.bar.isFinite && $0.seconds.isFinite && $0.seconds >= 0 }) else { return false }
        return zip(marks, marks.dropFirst()).allSatisfy { $0.bar < $1.bar && $0.seconds < $1.seconds }
    }

    func seconds(atBar bar: Double) -> Double? {
        guard bar >= 0, let next = marks.firstIndex(where: { $0.bar > bar }), next > 0 else { return nil }
        let from = marks[next - 1], to = marks[next]
        return from.seconds + (bar - from.bar) * (to.seconds - from.seconds) / (to.bar - from.bar)
    }

    func position(at seconds: Double) -> (bar: Double, barSeconds: Double)? {
        guard let next = marks.firstIndex(where: { $0.seconds > seconds }), next > 0 else { return nil }
        let from = marks[next - 1], to = marks[next]
        let duration = (to.seconds - from.seconds) / (to.bar - from.bar)
        return (from.bar + (seconds - from.seconds) / duration, duration)
    }
}
