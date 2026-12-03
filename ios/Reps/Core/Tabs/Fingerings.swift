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

    static let stringNames = ["E", "A", "D", "G", "B", "e"]
    static let fretRows = 4

    var accessibilityDescription: String {
        let parts = frets.enumerated().map { index, fret in
            let string = Self.stringNames[index]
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
        "Cm6": ("x31213", "031214"), "Csus4": ("x33011", "034011"), "F7": ("131211", "131211"),
    ]

    private static let standard = try! NSRegularExpression(
        pattern: #"^standard( tuning)?$|^E[ -]?A[ -]?D[ -]?G[ -]?B[ -]?E$"#, options: .caseInsensitive)

    static func isStandardTuning(_ tuning: String?) -> Bool {
        let name = (tuning?.isEmpty == false ? tuning! : Song.defaultTuning)
        return standard.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil
    }

    static func normalizedName(_ label: String) -> String {
        label.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "♭", with: "b").replacingOccurrences(of: "♯", with: "#")
    }

    static func frets(_ name: String) -> [Int]? {
        voicings[name].map { $0.frets.map { $0 == "x" ? -1 : Int(String($0)) ?? 0 } }
    }

    static func diagram(_ name: String) -> ChordDiagram? {
        guard let positions = frets(name), let fingers = voicings[name]?.fingers else { return nil }
        let held = positions.filter { $0 > 0 }
        let base = (held.max() ?? 0) > 4 ? (held.min() ?? 1) : 1
        return ChordDiagram(name: name, frets: positions, fingers: fingers.map { Int(String($0)) ?? 0 }, baseFret: base)
    }

    /// Diagrams for the supported chords a score names; empty outside standard tuning.
    static func diagrams(for score: TabScore, tuning: String?) -> [ChordDiagram] {
        guard isStandardTuning(tuning) else { return [] }
        var seen = Set<String>()
        return score.chordNames.map(normalizedName).filter { seen.insert($0).inserted }.compactMap(diagram)
    }
}
