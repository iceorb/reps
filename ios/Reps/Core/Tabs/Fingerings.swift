import Foundation

/// A chord shape from low E (index 0) to high e (index 5).
struct ChordDiagram: Hashable, Sendable {
    let name: String
    /// -1 muted, 0 open, otherwise the fret.
    let frets: [Int]
    /// 0 for open or muted strings, 1 index … 4 little finger.
    let fingers: [Int]
    /// Lowest fret drawn; 1 means the nut is shown.
    let baseFret: Int

    var tuning: GuitarTuning = .standard
    static let fretRows = 4

    var accessibilityDescription: String {
        let parts = frets.enumerated().map { index, fret in
            let string = tuning.strings[index].name
            switch fret {
            case ..<0: return "\(string) muted"
            case 0: return "\(string) open"
            default: return "\(string) fret \(fret) finger \(fingers[index])"
            }
        }
        return "\(name): " + parts.joined(separator: ", ")
    }
}

/// Port of `fingerings.js`.
enum Fingerings {
    static let voicings: [String: (frets: String, fingers: String)] = [
        "C": ("x32010", "032010"), "D": ("xx0232", "000132"), "E": ("022100", "023100"),
        "F": ("133211", "134211"), "G": ("320003", "320004"), "A": ("x02220", "001230"),
        "B": ("x24442", "013331"), "Bb": ("x13331", "013331"), "Eb": ("x68886", "013331"),
        "Am": ("x02210", "002310"), "Bm": ("x24432", "013421"), "Cm": ("x35543", "013421"),
        "Dm": ("xx0231", "000231"), "Em": ("022000", "023000"), "Fm": ("133111", "134111"),
        "Gm": ("355333", "134111"), "A7": ("x02020", "002030"), "B7": ("x21202", "021304"),
        "C7": ("x32310", "032410"), "D7": ("xx0212", "000213"), "E7": ("020100", "020100"),
        "G7": ("320001", "320001"), "Am7": ("x02010", "002010"), "Em7": ("020000", "020000"),
        "F/G": ("3x3211", "304211"), "Dmaj7": ("xx0222", "000111"), "Gmaj7": ("320002", "310002"), "Gm(maj7)": ("3x0332", "200341"),
        "D9sus4": ("xx0010", "000010"), "Eaug": ("032110", "032110"), "Em/A": ("x02000", "002000"),
        "F#m7": ("242222", "131111"), "Bdim7/F": ("1x0101", "100203"), "Em9": ("020002", "020001"),
        "A6": ("x02222", "001111"), "F#7": ("242322", "131211"), "Amaj7": ("x02120", "002130"),
        "C#m7": ("x46454", "013121"), "C#m": ("x46654", "013421"), "G#": ("466544", "134211"),
        "G#/C": ("x311xx", "021100"), "C#sus4": ("x46674", "012341"), "F#5": ("244xxx", "134000"),
        "Bsus4": ("x24452", "012341"), "A/E": ("002220", "001230"),
        "F#": ("244322", "134211"), "F#m": ("244222", "134111"),
        "Cm6": ("x31213", "031214"), "Csus4": ("x33011", "034011"), "F7": ("131211", "131211"),
    ]

    private static let openCVoicings: [String: (frets: String, fingers: String)] = [
        "C": ("000000", "000000"), "G": ("x024xx", "001300"),
        "Am": ("x24x00", "013000"), "C/F": ("5x0000", "100000"),
    ]

    static func isStandardTuning(_ tuning: String?) -> Bool {
        GuitarTuning.playable(tuning) == .standard
    }

    static func normalizedName(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "♭", with: "b").replacingOccurrences(of: "♯", with: "#")
    }

    private static func positions(_ shape: String) -> [Int] {
        shape.map { $0 == "x" ? -1 : Int(String($0)) ?? 0 }
    }

    static func frets(_ name: String) -> [Int]? {
        voicings[name].map { positions($0.frets) }
    }

    static func diagram(_ name: String, tuning: GuitarTuning = .standard) -> ChordDiagram? {
        let shape: (frets: String, fingers: String)?
        switch tuning {
        case .standard: shape = voicings[name]
        case .openC: shape = openCVoicings[name]
        default: return nil
        }
        guard let shape else { return nil }
        let frets = positions(shape.frets)
        let held = frets.filter { $0 > 0 }
        let base = (held.max() ?? 0) > 4 ? (held.min() ?? 1) : 1
        return ChordDiagram(name: name, frets: frets, fingers: shape.fingers.map { Int(String($0)) ?? 0 }, baseFret: base, tuning: tuning)
    }

    /// Diagrams for the supported chords a score names.
    static func diagrams(for score: TabScore, tuning: String?) -> [ChordDiagram] {
        diagrams(for: score.chordNames, tuning: tuning)
    }

    static func diagrams(for names: [String], tuning: String?) -> [ChordDiagram] {
        guard let guitar = GuitarTuning.playable(tuning) else { return [] }
        var seen = Set<String>()
        return names.map(normalizedName).filter { seen.insert($0).inserted }.compactMap { diagram($0, tuning: guitar) }
    }
}
