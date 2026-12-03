import Foundation

/// Port of `tabs.js`: splits imported text into sections and reads aligned ASCII tab systems.
enum TabReader {
    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Patterns are literals; a failure is a programming error caught on first launch.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// "Verse 2", "Chorus x2", "Solo (guitar 1)", "Bridge - quiet".
    private static let sectionTitle = regex(
        #"^(?:intro(?:duction)?|verse|pre[- ]?chorus|post[- ]?chorus|chorus|refrain|bridge|interlude|instrumental|turnaround|solo|outro|coda|ending|theme|variation|riff|hook|break|fill)(?:\s+[A-Za-z0-9]+)?(?:\s*[x×]\s*\d+)?(?:\s*\([^)]{1,40}\))?(?:\s*[-–]\s*.{1,30})?$"#,
        .caseInsensitive)
    /// Page furniture a copied web page carries above the music.
    private static let furniture = regex(
        #"https?:|www\.|\b\d[\d,.]*\s*(?:views?|favou?rites?|ratings?|comments?)\b|^\s*(?:difficulty|author|rating|views?|last\s+edit|contributors?|tab(?:bed)?\s+by|transcribed\s+by|submitted\s+by)\b|\bcontributors?\s+total\b|\blast\s+edit\b"#,
        .caseInsensitive)
    private static let chord = regex(
        #"^(?:[A-G](?:#|b|♯|♭)?(?:maj|min|m|M|dim|aug|sus|add|no|alt|[0-9#b♯♭+°()-])*(?:/[A-G](?:#|b|♯|♭)?)?|N\.C\.)$"#)
    private static let bracket = regex(#"^\[([^\[\]]{1,100})\]\s*:?$"#)
    private static let row = regex(
        #"^(\s*)([A-Ga-g][#b♯♭]?)\s*\|([0-9xoXOphbPrRsStTvV~./\\+*()<>\[\]×‒−–| -]+)\|\s*$"#)
    private static let dashOrMute = regex("[-‒−–xX]")
    private static let token = regex(#"[xX]|[^xX\s|\-‒−–]+"#)
    private static let word = regex(#"\S+"#)
    private static let tabLike = regex(#"^\s*(?:[a-g][#b♭♯]?)?\s*\|?[-|]{2,}|^\s*[a-g][#b♭♯]?\s*\|"#,
                                       [.caseInsensitive, .anchorsMatchLines])

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    static func isChord(_ text: String) -> Bool { matches(chord, text) }
    static func looksLikeTabLine(_ text: String) -> Bool { matches(tabLike, text) }

    // MARK: Sections

    /// Text as a fixed-pitch face needs it: tabs become spaces on eight-column stops, odd spaces
    /// become plain ones, invisible characters and trailing spaces go, long blank runs close up.
    static func clean(_ text: String) -> String {
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if normalized.hasPrefix("\u{FEFF}") { normalized.removeFirst() }
        var lines: [String] = []
        var blanks = 0
        for raw in normalized.components(separatedBy: "\n") {
            var line = ""
            for character in raw {
                switch character {
                case "\t": line += String(repeating: " ", count: 8 - line.count % 8)
                case "\u{00A0}", "\u{2007}", "\u{202F}", "\u{2002}", "\u{2003}", "\u{2009}": line.append(" ")
                case "\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}": break
                default: line.append(character)
                }
            }
            while line.last == " " { line.removeLast() }
            blanks = line.isEmpty ? blanks + 1 : 0
            if blanks <= 2 { lines.append(line) }
        }
        return lines.joined(separator: "\n")
    }

    /// Sections for a newly imported tab, plus what stood above the first heading. A copied page
    /// opens with a title, capo and tuning lines and site furniture; that is not a section to
    /// practice, so the useful lines become the song's notes instead.
    static func importSections(_ text: String) -> (sections: [TabSection], notes: String) {
        var sections = parseSections(clean(text))
        guard sections.count > 1, let lead = sections.first, lead.name == "Tab" else { return (sections, "") }
        let lines = lead.text.components(separatedBy: "\n")
        let isMusic = lines.contains { looksLikeTabLine($0) || chordLine($0) != nil }
        guard !isMusic else { return (sections, "") }
        sections.removeFirst()
        let kept = lines.dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !matches(furniture, $0) }
        return (sections, String(kept.joined(separator: "\n").prefix(600)))
    }

    /// Splits pasted or uploaded text on headings like `[Chorus]` or `Verse 2:`.
    static func parseSections(_ text: String) -> [TabSection] {
        var sections: [TabSection] = []
        var name = "Tab"
        var lines: [String] = []
        var hasTitle = false
        func store() {
            let first = lines.firstIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            var end = lines.count
            while end > 0, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
            if first != nil || hasTitle {
                let body = first.map { lines[$0..<end].joined(separator: "\n") } ?? ""
                sections.append(TabSection(name: name, text: body))
            }
            lines = []
        }
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if normalized.hasPrefix("\u{FEFF}") { normalized.removeFirst() }
        for line in normalized.components(separatedBy: "\n") {
            let value = line.trimmingCharacters(in: .whitespaces)
            var heading = value
            if heading.hasSuffix(":") { heading.removeLast() }
            heading = heading.trimmingCharacters(in: .whitespaces)
            let ns = value as NSString
            let bracketName = bracket.firstMatch(in: value, range: NSRange(location: 0, length: ns.length))
                .map { ns.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces) }
            if let bracketName, !isChord(bracketName) {
                store(); name = bracketName; hasTitle = true
            } else if matches(sectionTitle, heading) {
                store(); name = heading; hasTitle = true
            } else {
                lines.append(line)
            }
        }
        store()
        return sections.isEmpty ? [TabSection(name: "Tab", text: "")] : sections
    }

    // MARK: Systems

    private struct Row {
        let name: String
        let body: String
        let offset: Int
        let bars: [Int]
    }

    private static func parseRow(_ line: String) -> Row? {
        let ns = line as NSString
        guard let match = row.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let body = ns.substring(with: match.range(at: 3))
        guard matches(dashOrMute, body) else { return nil }
        let bodyNS = body as NSString
        var bars: [Int] = []
        for index in 0..<bodyNS.length where bodyNS.character(at: index) == 0x7C { bars.append(index) }
        return Row(name: ns.substring(with: match.range(at: 2)), body: body,
                   offset: ns.range(of: "|").location + 1, bars: bars)
    }

    private static func group(_ lines: [String], at index: Int) -> [Row]? {
        guard index + 6 <= lines.count else { return nil }
        let rows = lines[index..<index + 6].compactMap(parseRow)
        guard rows.count == 6, let first = rows.first else { return nil }
        let width = (first.body as NSString).length
        guard rows.allSatisfy({ ($0.body as NSString).length == width && $0.bars == first.bars }) else { return nil }
        return rows
    }

    private static func chordLine(_ line: String) -> [(String, Int)]? {
        let ns = line as NSString
        let words = word.matches(in: line, range: NSRange(location: 0, length: ns.length))
            .map { (ns.substring(with: $0.range), $0.range.location) }
        return !words.isEmpty && words.allSatisfy({ isChord($0.0) }) ? words : nil
    }

    /// The same tab with systems wider than `columns` broken at bar lines, so each line fits the
    /// sheet. Only systems whose six rows share their bar positions are touched; everything else
    /// is returned as written.
    static func wrap(_ text: String, columns: Int) -> String {
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        var index = 0
        while index < lines.count {
            let labels = chordLine(lines[index])
            let start = index + (labels == nil ? 0 : 1)
            guard let rows = group(lines, at: start), let first = rows.first,
                  rows.allSatisfy({ $0.offset == first.offset }),
                  first.offset + (first.body as NSString).length + 1 > columns, !first.bars.isEmpty else {
                out.append(lines[index])
                index += 1
                continue
            }
            let width = (first.body as NSString).length
            let room = max(1, columns - first.offset - 1)
            // Measure boundaries in the body: each chunk takes as many whole measures as fit.
            let edges = [-1] + first.bars + [width]
            var chunks: [(from: Int, to: Int)] = []
            var from = 0
            var position = 1
            while position < edges.count {
                var to = edges[position]
                while position + 1 < edges.count, edges[position + 1] - from <= room {
                    position += 1
                    to = edges[position]
                }
                if to > from { chunks.append((from, to)) }
                from = to + 1
                position += 1
            }
            for (number, chunk) in chunks.enumerated() {
                if number > 0 { out.append("") }
                if let labels {
                    var line = [Character](repeating: " ", count: first.offset + chunk.to - chunk.from)
                    for (name, column) in labels where column >= first.offset + chunk.from && column < first.offset + max(chunk.to, chunk.from + 1) {
                        let place = column - chunk.from
                        if line.count < place + name.count { line += [Character](repeating: " ", count: place + name.count - line.count) }
                        line.replaceSubrange(place..<place + name.count, with: Array(name))
                    }
                    let joined = String(line)
                    if !joined.trimmingCharacters(in: .whitespaces).isEmpty {
                        out.append(String(joined.reversed().drop { $0 == " " }.reversed()))
                    }
                }
                for (row, line) in zip(rows, lines[start..<start + 6]) {
                    let prefix = (line as NSString).substring(to: row.offset)
                    let body = (row.body as NSString).substring(with: NSRange(location: chunk.from, length: chunk.to - chunk.from))
                    out.append(prefix + body + "|")
                }
            }
            index = start + 6
        }
        return out.joined(separator: "\n")
    }

    /// Reads one section's text into systems and raw text blocks (web `render`).
    static func score(_ text: String) -> TabScore {
        guard !text.isEmpty else { return TabScore(blocks: []) }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var blocks: [TabBlock] = []
        var raw: [String] = []
        func flush() {
            if raw.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                var joined = raw.joined(separator: "\n")
                while joined.hasPrefix("\n") { joined.removeFirst() }
                while joined.hasSuffix("\n") { joined.removeLast() }
                blocks.append(.text(joined))
            }
            raw = []
        }
        var index = 0
        while index < lines.count {
            let labels = chordLine(lines[index])
            let start = index + (labels == nil ? 0 : 1)
            if let rows = group(lines, at: start) {
                flush()
                let first = rows[0]
                let system = TabSystem(
                    source: lines[index..<start + 6].joined(separator: "\n"),
                    width: (first.body as NSString).length,
                    barColumns: first.bars,
                    chords: (labels ?? []).map { ChordLabel(name: $0.0, column: $0.1 - first.offset) },
                    strings: rows.map { row in
                        let ns = row.body as NSString
                        let notes = token.matches(in: row.body, range: NSRange(location: 0, length: ns.length))
                            .map { TabNote(text: ns.substring(with: $0.range), column: $0.range.location) }
                        return TabString(name: row.name, notes: notes)
                    })
                blocks.append(.system(system))
                index = start + 6
            } else {
                raw.append(lines[index])
                index += 1
            }
        }
        flush()
        return TabScore(blocks: blocks)
    }

    static func score(for song: Song, sectionIndex: Int) -> TabScore {
        guard song.sections.indices.contains(sectionIndex) else {
            return song.sections.first.map { score($0.text) } ?? TabScore(blocks: [])
        }
        return score(song.sections[sectionIndex].text)
    }
}
