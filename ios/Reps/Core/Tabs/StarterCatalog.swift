import Foundation

/// The starter songs, generated exactly as `tabs.js` builds them so web backups of
/// untouched starters compare equal.
enum StarterCatalog {
    /// One pulse: nothing, or (string, fret) pairs where string 1 is high e.
    typealias Pulse = [(string: Int, fret: Int)]?
    struct Measure {
        let name: String
        let notes: [Pulse]
    }

    private static let stringNames = ["e", "B", "G", "D", "A", "E"]

    private static func notes(_ pairs: [(Int, Int)?]) -> [Pulse] {
        pairs.map { $0.map { [(string: $0.0, fret: $0.1)] } }
    }

    private static let pattern: [String: [Pulse]] = [
        "Em": notes([(6, 0), (4, 2), (3, 0), (2, 0), (3, 0), (4, 2)]),
        "G": notes([(6, 3), (4, 0), (3, 0), (2, 0), (3, 0), (4, 0)]),
        "Am": notes([(5, 0), (4, 2), (3, 2), (2, 1), (3, 2), (4, 2)]),
        "D": notes([(4, 0), (3, 2), (2, 3), (1, 2), (2, 3), (3, 2)]),
        "C": notes([(5, 3), (4, 2), (3, 0), (2, 1), (3, 0), (4, 2)]),
        "A7": notes([(5, 0), (4, 2), (3, 0), (2, 2), (3, 0), (4, 2)]),
    ]

    private static let picking: [String: [Pulse]] = [
        "G": notes([(6, 3), (4, 0), (3, 0), (2, 0)]), "D": notes([(4, 0), (3, 2), (2, 3), (1, 2)]),
        "Em7": notes([(6, 0), (4, 0), (3, 0), (2, 0)]), "B7": notes([(5, 2), (4, 1), (3, 2), (2, 0)]),
        "C": notes([(5, 3), (4, 2), (3, 0), (2, 1)]), "Cm6": notes([(5, 3), (4, 1), (3, 2), (2, 1)]),
        "F": notes([(6, 1), (4, 3), (3, 2), (2, 1)]), "C7": notes([(5, 3), (4, 2), (3, 3), (2, 1)]),
        "Bb": notes([(5, 1), (4, 3), (3, 3), (2, 3)]), "Eb": notes([(5, 6), (4, 8), (3, 8), (2, 8)]),
    ]

    private static func measure(_ name: String, _ notes: [Pulse]? = nil) -> Measure {
        Measure(name: name, notes: notes ?? pattern[name] ?? [])
    }

    private static func padEnd(_ text: String, _ length: Int) -> String {
        text.count >= length ? text : text + String(repeating: " ", count: length - text.count)
    }

    static func system(_ measures: [Measure]) -> String {
        let parts = measures.map { measure -> (label: String, lines: [String]) in
            let width = measure.notes.count * 3 + 2
            var lines = Array(repeating: Array(repeating: Character("-"), count: width), count: 6)
            for (pulse, note) in measure.notes.enumerated() {
                guard let note else { continue }
                for (string, fret) in note {
                    for (index, digit) in String(fret).enumerated() {
                        lines[string - 1][1 + pulse * 3 + index] = digit
                    }
                }
            }
            return (padEnd(" " + measure.name, width + 1), lines.map { String($0) })
        }
        var labels = "  " + parts.map(\.label).joined()
        while labels.last == " " { labels.removeLast() }
        let rows = stringNames.indices.map { i in
            stringNames[i] + "|" + parts.map { $0.lines[i] }.joined(separator: "|") + "|"
        }
        return ([labels] + rows).joined(separator: "\n")
    }

    static func score(_ name: String, _ bars: [Measure]) -> TabSection {
        let systems = stride(from: 0, to: bars.count, by: 2).map { system(Array(bars[$0..<min($0 + 2, bars.count)])) }
        return TabSection(name: name, text: systems.joined(separator: "\n\n"))
    }

    private static func pickedSection(_ name: String, _ chords: [String]) -> TabSection {
        score(name, chords.map { measure($0, picking[$0]) })
    }

    private static func chordStroke(_ name: String, trebleOnly: Bool = false) -> Pulse {
        (Fingerings.frets(name) ?? []).enumerated().compactMap { i, fret in
            fret < 0 || (trebleOnly && i < 2) ? nil : (string: 6 - i, fret: fret)
        }
    }

    /// One or two chord shapes per 4/4 bar; the second change falls on beat three.
    private static func rhythmBar(_ first: String, _ second: String? = nil) -> Measure {
        let label = second.map { padEnd(first, 6) + $0 } ?? first
        return measure(label, [chordStroke(first), nil, chordStroke(second ?? first, trebleOnly: second == nil), nil])
    }

    /// The catalog as first shipped (web `initialSongs`), before arrangement revision 2.
    static func initialSongs() -> [Song] {
        let chords = { (names: [String]) in names.map { measure($0) } }
        return [
            Song(id: "greensleeves", title: "Greensleeves", artist: "Traditional", sections: [
                score("Intro", chords(["Am", "C", "G", "Em"])),
                score("Verse", [
                    measure("Am", notes([(3, 2), nil, nil, (2, 1), nil, nil])),
                    measure("C", notes([(2, 3), nil, (1, 0), (1, 1), nil, (1, 0)])),
                    measure("G", notes([(2, 3), nil, nil, (2, 0), nil, nil])),
                    measure("Em", notes([(3, 0), nil, (3, 2), (2, 0), nil, nil])),
                ]),
                score("Outro", chords(["C", "G", "Em", "Am"])),
            ], bpm: 78, meter: "6/8"),
            Song(id: "ode-to-joy", title: "Ode to Joy", artist: "Ludwig van Beethoven", sections: [
                score("Theme", [
                    measure("C", notes([(1, 0), (1, 0), (1, 1), (1, 3)])),
                    measure("G", notes([(1, 3), (1, 1), (1, 0), (2, 3)])),
                    measure("C", notes([(2, 1), (2, 1), (2, 3), (1, 0)])),
                    measure("G", notes([(1, 0), nil, (2, 3), (2, 3)])),
                ]),
                score("Ending", [
                    measure("C", notes([(1, 0), (1, 0), (1, 1), (1, 3)])),
                    measure("G", notes([(1, 3), (1, 1), (1, 0), (2, 3)])),
                    measure("C", notes([(2, 1), (2, 1), (2, 3), (1, 0)])),
                    measure("C", notes([(2, 3), nil, (2, 1), (2, 1)])),
                ]),
            ], bpm: 96, meter: "4/4"),
            Song(id: "ive-seen-it-olivia-dean", title: "I’ve Seen It", artist: "Olivia Dean", sections: [
                pickedSection("Opening changes", ["G", "D", "Em7", "B7"]),
                pickedSection("Turnaround", ["C", "Cm6", "G", "G"]),
            ], bpm: 76, meter: "4/4",
                 notes: "Simplified picking study. Let each bass note ring while you pick the higher strings. Join the two sections to practice the opening changes.",
                 catalogVersion: 2),
            Song(id: "hey-jude-the-beatles", title: "Hey Jude", artist: "The Beatles", sections: [
                pickedSection("Verse changes", ["F", "C", "C7", "F", "Bb", "F", "C", "F"]),
                pickedSection("Outro loop", ["F", "Eb", "Bb", "F"]),
            ], bpm: 72, meter: "4/4",
                 notes: "Simplified accompaniment. Start the verse with a steady quarter-note pulse. Loop the four outro chords and hum the refrain over them.",
                 catalogVersion: 2),
            Song(id: "watchtower-jimi-hendrix", title: "All Along the Watchtower", artist: "The Jimi Hendrix Experience", sections: [
                score("Bass loop", [
                    measure("Am    G", notes([(5, 0), nil, (6, 3), nil])),
                    measure("F     G", notes([(6, 1), nil, (6, 3), nil])),
                ]),
                score("Rhythm picking", [
                    measure("Am    G", notes([(5, 0), (2, 1), (6, 3), (2, 0)])),
                    measure("F     G", notes([(6, 1), (3, 2), (6, 3), (3, 0)])),
                ]),
            ], capo: 4, bpm: 88, meter: "4/4",
                 notes: "Simplified rhythm study. With a capo at fret 4, Am, G and F shapes sound as C♯m, B and A. Count two beats per chord. Loop the bass line before adding the upper notes.",
                 catalogVersion: 2),
        ]
    }

    static let retiredIDs: Set<String> = ["greensleeves", "ode-to-joy"]
    private static let retiredOriginals = initialSongs().filter { retiredIDs.contains($0.id) }

    static func isRetiredOriginal(_ song: Song) -> Bool {
        guard var original = retiredOriginals.first(where: { $0.id == song.id }) else { return false }
        original.libraryOrder = song.libraryOrder
        original.lastSection = song.lastSection
        original.createdAt = song.createdAt
        original.updatedAt = song.updatedAt
        original.pinned = song.pinned
        return original == song
    }

    /// The starter songs installed on a fresh library: each at its latest arrangement.
    static func seeds() -> [Song] {
        initialSongs().filter { !retiredIDs.contains($0.id) }.map { history(of: $0).last! } + bundledHistories.compactMap(\.last)
    }

    private static func bundledSections(_ name: String) -> [TabSection] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return TabReader.parseSections(text)
    }

    private static let iveSeenItSections = bundledSections("ive-seen-it")
    private static let iveSeenItGuide = bundledSections("ive-seen-it-chords")

    static func chordGuide(for song: Song, section index: Int? = nil) -> String? {
        guard song.id == "ive-seen-it-olivia-dean", let section = song.sections[safe: index ?? song.currentSectionIndex],
              iveSeenItSections.contains(section) else { return nil }
        return iveSeenItGuide.first { $0.name == section.name }?.text
    }

    private struct BundledScore: Decodable {
        let id: String
        let previousResource: String?
        let previousNotes: String?
        let previousBPM: Int?
        let resource: String
        let title: String
        let artist: String
        let bpm: Int
        let capo: Int?
        let tuning: String?
        let hasReferencePDF: Bool?
        let tutorialURL: URL?
        let catalogVersion: Int
        let notes: String
    }

    private static let bundledScores: [BundledScore] = {
        guard let url = Bundle.main.url(forResource: "bundled-songs", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([BundledScore].self, from: data)) ?? []
    }()

    private static let bundledHistories: [[Song]] = bundledScores.map { entry in
        var latest = Song(id: entry.id, title: entry.title, artist: entry.artist, sections: bundledSections(entry.resource),
             tuning: entry.tuning ?? Song.defaultTuning, capo: entry.capo ?? 0, bpm: entry.bpm,
             notes: entry.notes, catalogVersion: entry.catalogVersion)
        guard let prior = entry.previousResource else { return [latest] }
        var previous = latest
        previous.sections = bundledSections(prior)
        previous.notes = entry.previousNotes ?? entry.notes
        previous.bpm = entry.previousBPM ?? entry.bpm
        latest.arrangementRevision = 2
        return [previous, latest]
    }

    static func referencePDF(for song: Song) -> URL? {
        let entry = bundledScores.first { $0.id == song.id }
        guard entry?.hasReferencePDF != false else { return nil }
        let name = song.id == "hey-jude-the-beatles" ? "hey-jude" : entry?.resource
        guard let name else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "pdf")
    }

    static func tutorialURL(for song: Song) -> URL? {
        bundledScores.first { $0.id == song.id }?.tutorialURL
    }

    private static let heyJudeSections = bundledSections("hey-jude")

    /// Every arrangement of a starter, oldest first; one entry for a starter never revised.
    private static func history(of song: Song) -> [Song] {
        var versions = [song]
        guard song.catalogVersion == 2 else { return versions }
        var revised = song
        switch song.id {
        case "ive-seen-it-olivia-dean":
            let turnaround = [rhythmBar("C", "Cm6"), rhythmBar("G")]
            revised.bpm = 88
            revised.notes = "Count four beats per bar. The opening changes twice per bar, then settles on G. Loop the turnaround to hear the major-to-minor color change."
            revised.sections = [score("Opening cycle", [rhythmBar("G", "D"), rhythmBar("Em7", "B7")] + turnaround),
                                score("Turnaround", turnaround)]
        case "hey-jude-the-beatles":
            revised.bpm = 74
            revised.notes = "Use a relaxed four-beat pulse in F. Practice the verse changes first, then loop the four-bar coda. The guitar part supports the vocal melody."
            revised.sections = [score("Verse chords", ["F", "C", "C7", "F", "Bb", "F", "C", "F"].map { rhythmBar($0) }),
                                score("Coda", ["F", "Eb", "Bb", "F"].map { rhythmBar($0) })]
        case "watchtower-jimi-hendrix":
            revised.bpm = 113
            revised.capo = 3
            revised.notes = "For the studio recording, put a capo on fret 3 in standard tuning. Am, G and F shapes then sound as Cm, B♭ and A♭. Practice the two-bar rhythm cycle under the lead guitar."
            revised.sections = [song.sections[0], score("Rhythm chords", [rhythmBar("Am", "G"), rhythmBar("F", "G")])]
        default:
            return versions
        }
        revised.arrangementRevision = 2
        versions.append(revised)
        if song.id == "ive-seen-it-olivia-dean" {
            // The recording's key (E) and tempo, with open shapes under a capo.
            let turnaround = [rhythmBar("F", "Fm"), rhythmBar("C")]
            revised.bpm = 91
            revised.capo = 4
            revised.notes = "In the recording's key: capo on fret 4, so C, G, Am7, E, F and Fm sound as E, B, C♯m7, G♯, A and Am. Two chords per bar. F and Fm are barre chords; loop the turnaround until they feel easy."
            revised.sections = [score("Main cycle", [rhythmBar("C", "G"), rhythmBar("Am7", "E")] + turnaround),
                                score("Turnaround", turnaround)]
            revised.arrangementRevision = 3
            versions.append(revised)

            if !iveSeenItSections.isEmpty {
                revised.sections = bundledSections("ive-seen-it-v4")
                revised.capo = 0
                revised.notes = "Fingerpicked guitar in standard tuning. Let the notes ring. The score starts at 91 BPM and slows to 88 in bar 44 and 70 in bar 45."
                revised.arrangementRevision = 4
                versions.append(revised)
                revised.sections = iveSeenItSections
                revised.arrangementRevision = 5
                versions.append(revised)
            }
        }
        if song.id == "hey-jude-the-beatles", !heyJudeSections.isEmpty {
            revised.sections = heyJudeSections
            revised.notes = "Beginner guitar adaptation in F at 74 BPM. The source PDF is piano notation, not guitar tab; the playable accompaniment uses simplified chords and rhythms. Loop the four-bar outro as desired (18 cycles in the source score)."
            revised.arrangementRevision = 3
            versions.append(revised)
        }
        return versions
    }

    /// Moves a saved starter onto its latest arrangement, keeping fields the user edited.
    static func reviseArrangement(_ saved: Song) -> Song {
        let versions = bundledHistories.first { $0.first?.id == saved.id }
            ?? initialSongs().first(where: { $0.id == saved.id }).map(history(of:)) ?? []
        var result = saved
        let revision = max(1, saved.arrangementRevision ?? 1)
        guard revision < versions.count else { return saved }
        for index in revision..<versions.count {
            let previous = versions[index - 1], next = versions[index]
            if result.sections == previous.sections { result.sections = next.sections }
            if result.bpm == previous.bpm { result.bpm = next.bpm }
            if result.capo == previous.capo { result.capo = next.capo }
            if result.notes == previous.notes { result.notes = next.notes }
            result.arrangementRevision = next.arrangementRevision
        }
        return result
    }

    static var latestCatalogVersion: Int { seeds().map { $0.catalogVersion ?? 1 }.max() ?? 1 }
}
