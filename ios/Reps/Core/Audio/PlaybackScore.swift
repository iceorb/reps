import Foundation

/// What the tab player needs from a section: when each group of notes sounds, and where each bar
/// sits inside its system so a cursor can follow along.
struct PlaybackScore {
    struct Note: Equatable {
        /// 0 is the high e string, 5 the low E.
        let string: Int
        /// A muted string has no sounding pitch.
        let pitch: Int?
        var palmMuted = false
    }

    struct Event {
        /// Position in bars from the start of the section.
        let at: Double
        let notes: [Note]
    }

    struct Bar {
        let system: Int
        /// Start and width as fractions of the system's tab content, bar lines included.
        let from: Double
        let length: Double
    }

    enum Unavailable: String, Error {
        case notText = "Audio playback is available for text tabs."
        case tuning = "Playback needs tab strings matching standard or open C tuning."
        case capo = "Audio playback needs a numeric capo position."
        case alignment = "Playback needs six aligned strings with fret numbers."
        case techniques = "This section uses techniques outside numeric playback."
        case fret = "This section includes an unsupported fret number."
        case empty = "This section has no fret numbers to play."
    }

    let events: [Event]
    let bars: [Bar]

    private static let row = try? NSRegularExpression(
        pattern: #"^\s*([a-g][b#♭♯]?)\s*\|([\s\S]+)\|\s*$"#, options: .caseInsensitive
    )
    private static let allowed = CharacterSet(charactersIn: "0123456789xX|-‒−–").union(.whitespacesAndNewlines)

    /// `systems` holds the six normalised string lines of each tab system, high e first, in the
    /// form `e|--0--3--|--2--|`.
    static func read(systems: [[String]], tuning: String?, capo: Int, includeRests: Bool = false, performanceNotes: String = "") -> Result<PlaybackScore, Unavailable> {
        guard let guitar = GuitarTuning.playable(tuning) else { return .failure(.tuning) }
        let strings = Array(guitar.strings.reversed())
        guard (0...24).contains(capo) else { return .failure(.capo) }
        guard !systems.isEmpty else { return .failure(.alignment) }

        var events: [Event] = []
        var bars: [Bar] = []
        for (systemIndex, lines) in systems.enumerated() {
            guard lines.count == 6 else { return .failure(.alignment) }
            var contents: [String] = []
            for (string, line) in lines.enumerated() {
                let lineRange = NSRange(line.startIndex..., in: line)
                guard let match = row?.firstMatch(in: line, range: lineRange),
                      let label = Range(match.range(at: 1), in: line),
                      let body = Range(match.range(at: 2), in: line) else { return .failure(.alignment) }
                guard line[label].lowercased() == strings[string].name.lowercased() else { return .failure(.tuning) }
                contents.append(String(line[body]))
            }
            if contents.contains(where: { $0.unicodeScalars.contains { !allowed.contains($0) } }) {
                return .failure(.techniques)
            }
            let measures = contents.map { $0.split(separator: "|", omittingEmptySubsequences: false).map(Array.init) }
            let total = Double(contents[0].count)
            var start = 0
            for index in measures[0].indices {
                let width = measures[0][index].count
                guard width > 0, measures.allSatisfy({ $0.indices.contains(index) && $0[index].count == width }) else {
                    return .failure(.alignment)
                }
                var onsets: [Int: [Note]] = [:]
                for string in 0..<6 {
                    let cells = measures[string][index]
                    var column = 0
                    while column < cells.count {
                        if cells[column] == "x" || cells[column] == "X" {
                            onsets[column, default: []].append(Note(string: string, pitch: nil))
                            column += 1
                            continue
                        }
                        guard cells[column].isASCII, cells[column].isNumber else { column += 1; continue }
                        let first = column
                        var digits = ""
                        while column < cells.count, cells[column].isASCII, cells[column].isNumber {
                            digits.append(cells[column])
                            column += 1
                        }
                        guard let fret = Int(digits), fret <= 36 else { return .failure(.fret) }
                        onsets[first, default: []].append(Note(string: string, pitch: strings[string].midi + capo + fret))
                    }
                }
                let columns = onsets.keys.sorted()
                let even = width > 2 && (width - 2) % 3 == 0 && columns.allSatisfy { ($0 - 1) % 3 == 0 }
                let barIndex = Double(bars.count)
                for column in columns {
                    let within = even ? Double(column - 1) / Double(width - 2) : Double(column) / Double(width)
                    events.append(Event(at: barIndex + within, notes: onsets[column] ?? []))
                }
                bars.append(Bar(
                    system: systemIndex,
                    from: (Double(start) + (even ? 1.5 : 0.5)) / total,
                    length: Double(even ? width - 2 : width) / total
                ))
                start += width + 1
            }
        }
        // Close only short attacks in an explicitly marked passage. Long notes in
        // the same riff (such as the held F# in Kilby Girl) still ring.
        let directive = #"(?im)(?:^|[.;!?]\s+)\s*(?:lightly\s+|back to\s+)?palm[- ]mute(?:d)?\b[^.;!?\n]*"#
        if let match = performanceNotes.range(of: directive, options: .regularExpression) {
            let instruction = performanceNotes[match].lowercased()
            let bassOnly = instruction.contains("bass") || instruction.contains("riff")
            for index in events.indices {
                let event = events[index]
                let next = index+1 < events.count ? events[index+1].at : Double(bars.count)
                guard next - event.at <= 0.125001 else { continue }
                let notes = event.notes.map { n in
                    var note = n
                    note.palmMuted = note.pitch != nil && (!bassOnly || note.string >= 3)
                    return note
                }
                events[index] = Event(at: event.at, notes: notes)
            }
        }
        return events.isEmpty && !includeRests ? .failure(.empty) : .success(PlaybackScore(events: events, bars: bars))
    }
}
