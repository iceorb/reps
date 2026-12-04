import Foundation

/// A note the tuner can name or aim at. MIDI 69 is A4 at 440 Hz.
struct TunerNote: Hashable, Sendable {
    let midi: Int

    private static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]

    var name: String { Self.names[((midi % 12) + 12) % 12] }
    /// The letter alone, for the big readout.
    var letter: String { String(name.prefix(1)) }
    /// "♯", "♭" or empty.
    var accidental: String { String(name.dropFirst()) }
    var octave: Int { midi / 12 - 1 }
    var frequency: Double { 440 * pow(2, Double(midi - 69) / 12) }
    var spoken: String {
        name.replacingOccurrences(of: "♯", with: " sharp").replacingOccurrences(of: "♭", with: " flat")
    }

    static func nearest(to frequency: Double) -> TunerNote {
        TunerNote(midi: Int((69 + 12 * log2(frequency / 440)).rounded()))
    }

    /// How far `frequency` sits from this note, in cents; negative is flat.
    func cents(from frequency: Double) -> Double { 1200 * log2(frequency / self.frequency) }
}

/// Six open strings, low to high.
struct GuitarTuning: Hashable, Sendable {
    let name: String
    let strings: [TunerNote]

    static let standard = GuitarTuning(name: "Standard", midi: [40, 45, 50, 55, 59, 64])

    static let openC = GuitarTuning(name: "Open C", midi: [36, 43, 48, 55, 60, 64])

    /// Tunings with both playable tabs and chord shapes in the library.
    static func playable(_ text: String?) -> GuitarTuning? {
        let name = (text ?? "").lowercased().filter { !$0.isWhitespace && $0 != "-" }
        switch name {
        case "", "standard", "standardtuning", "eadgbe", "standard(eadgbe)", "standardtuning(eadgbe)",
             "standardeadgbe", "standardtuningeadgbe":
            return .standard
        case "openc", "openctuning", "cgcgce", "openc(cgcgce)", "openctuning(cgcgce)":
            return .openC
        default:
            return nil
        }
    }

    private static let named: [(pattern: String, tuning: GuitarTuning)] = [
        ("drop d", GuitarTuning(name: "Drop D", midi: [38, 45, 50, 55, 59, 64])),
        ("double drop d", GuitarTuning(name: "Double drop D", midi: [38, 45, 50, 55, 59, 62])),
        ("dadgad", GuitarTuning(name: "DADGAD", midi: [38, 45, 50, 55, 57, 62])),
        ("open g", GuitarTuning(name: "Open G", midi: [38, 43, 50, 55, 59, 62])),
        ("open d", GuitarTuning(name: "Open D", midi: [38, 45, 50, 54, 57, 62])),
        ("open e", GuitarTuning(name: "Open E", midi: [40, 47, 52, 56, 59, 64])),
        ("half step down", GuitarTuning(name: "Half step down", midi: [39, 44, 49, 54, 58, 63])),
        ("eb standard", GuitarTuning(name: "Half step down", midi: [39, 44, 49, 54, 58, 63])),
        ("whole step down", GuitarTuning(name: "Whole step down", midi: [38, 43, 48, 53, 57, 62])),
        ("d standard", GuitarTuning(name: "Whole step down", midi: [38, 43, 48, 53, 57, 62])),
    ]

    private init(name: String, midi: [Int]) {
        self.name = name
        strings = midi.map(TunerNote.init)
    }

    /// Reads a song's free-text tuning: a known name, or six note letters such as "D A D G B E".
    /// Anything else falls back to standard.
    init(_ text: String?) {
        let phrase = (text ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        if let tuning = Self.playable(phrase) {
            self = tuning
        } else if let match = Self.named.sorted(by: { $0.pattern.count > $1.pattern.count }).first(where: { phrase.contains($0.pattern) }) {
            self = match.tuning
        } else if let spelled = Self.spelled(phrase) {
            self = spelled
        } else {
            self = .standard
        }
    }

    var summary: String { strings.map(\.name).joined(separator: " ") }

    /// The string a pitch most likely belongs to.
    func nearestString(to frequency: Double) -> Int {
        strings.indices.min { abs(strings[$0].cents(from: frequency)) < abs(strings[$1].cents(from: frequency)) } ?? 0
    }

    /// Six letters, each placed at the octave closest to that string's standard pitch.
    private static func spelled(_ phrase: String) -> GuitarTuning? {
        let semitones: [Character: Int] = ["c": 0, "d": 2, "e": 4, "f": 5, "g": 7, "a": 9, "b": 11]
        var classes: [Int] = []
        var characters = Array(phrase)[...]
        while let first = characters.first {
            characters = characters.dropFirst()
            guard let base = semitones[first] else {
                guard first == " " || first == "-" || first == "," else { return nil }
                continue
            }
            var value = base
            if let mark = characters.first, mark == "#" || mark == "♯" { value += 1; characters = characters.dropFirst() }
            else if let mark = characters.first, mark == "♭" { value -= 1; characters = characters.dropFirst() }
            classes.append((value + 12) % 12)
        }
        guard classes.count == 6 else { return nil }
        let midi = zip(classes, standard.strings).map { pitchClass, reference in
            (-1...1).map { (reference.midi / 12 + $0) * 12 + pitchClass }.min { abs($0 - reference.midi) < abs($1 - reference.midi) } ?? reference.midi
        }
        let tuning = GuitarTuning(name: "Custom", midi: midi)
        return tuning.strings == standard.strings ? .standard : tuning
    }
}
