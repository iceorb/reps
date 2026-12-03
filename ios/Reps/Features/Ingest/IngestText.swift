import Foundation

/// Pure text rules for ingest: decoding files, naming a tab from its heading, and spotting
/// capo / tuning / tempo lines. No UI and no image work, so it runs anywhere.
enum IngestText {
    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) -> NSRegularExpression {
        // Patterns are literals; a failure is a programming error caught on first use.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    fileprivate static func firstMatch(_ regex: NSRegularExpression, _ text: String) -> [String?]? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? nil : ns.substring(with: match.range(at: $0)) }
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool { firstMatch(regex, text) != nil }

    // MARK: Decoding

    /// Decodes a text file: UTF-8, then UTF-16 (by byte-order mark or its tell-tale zero bytes),
    /// then Windows-1252 and Latin-1. Only the byte-order mark and line endings are changed.
    static func decode(_ data: Data) throws -> String {
        guard !data.isEmpty else { throw IngestError.empty }
        let wide = wideEncoding(of: data)
        if wide == nil, data.prefix(4096).contains(where: isControlByte) { throw IngestError.appFormat }
        let candidates: [String.Encoding] = wide.map { [$0] } ?? [.utf8, .windowsCP1252, .isoLatin1]
        guard var text = candidates.lazy.compactMap({ String(data: data, encoding: $0) }).first else { throw IngestError.unreadable }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        if text.unicodeScalars.prefix(4096).contains(where: { $0.value < 0x20 && !"\t\n\r\u{0C}".unicodeScalars.contains($0) }) {
            throw IngestError.appFormat
        }
        text = normalizeLineEndings(text)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IngestError.noText }
        return text
    }

    static func normalizeLineEndings(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Control bytes that never appear in an 8-bit text tab (web `/[\x00-\x08\x0B\x0E-\x1F]/`).
    private static func isControlByte(_ byte: UInt8) -> Bool {
        byte <= 0x08 || byte == 0x0B || (0x0E...0x1F).contains(byte)
    }

    /// UTF-16/32 by byte-order mark, or UTF-16 without one when every other byte is zero.
    private static func wideEncoding(of data: Data) -> String.Encoding? {
        let head = [UInt8](data.prefix(4))
        if head.starts(with: [0xFF, 0xFE, 0x00, 0x00]) || head.starts(with: [0x00, 0x00, 0xFE, 0xFF]) { return .utf32 }
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return .utf16 }
        let sample = [UInt8](data.prefix(512))
        guard sample.count >= 4, data.count % 2 == 0 else { return nil }
        let pairs = sample.count / 2
        let zeroOdd = stride(from: 1, to: pairs * 2, by: 2).filter { sample[$0] == 0 }.count
        let zeroEven = stride(from: 0, to: pairs * 2, by: 2).filter { sample[$0] == 0 }.count
        if zeroOdd * 10 >= pairs * 7, zeroEven * 10 <= pairs { return .utf16LittleEndian }
        if zeroEven * 10 >= pairs * 7, zeroOdd * 10 <= pairs { return .utf16BigEndian }
        return nil
    }

    // MARK: Naming

    /// One line of a page heading. `size` is the text height and `top` its distance from the
    /// top of the page, both as fractions of the page height (or any consistent unit).
    struct HeadingLine: Sendable, Equatable {
        var text: String
        var size: Double
        var top: Double
        /// How sure the recogniser was, 0...1; a text layer is certain.
        var confidence = 1.0
    }

    struct Naming: Sendable, Equatable {
        var title: String?
        var artist: String?
    }

    static let titleLimit = 180
    private static let headingDepth = 0.45
    private static let headingLineLimit = 14
    private static let minimumConfidence = 0.5

    private static let credit = regex(#"^\s*(?:tab(?:bed|s)?|transcri(?:bed|ption)|arr(?:anged|\.)?|submitted|typed|posted|edited|engraved|copyright|©|\(c\))\b.*$"#)
    private static let byLine = regex(#"^\s*(?:(?:words\s*(?:and|&)\s*music|music|written|composed|performed|recorded|as\s+(?:recorded|performed|played)|song)\s+)?by[:\s]\s*(.+)$"#)
    private static let artistLabel = regex(#"^\s*(?:artist|band|composer|by)\s*[:\-–]\s*(.+)$"#)
    private static let titleLabel = regex(#"^\s*(?:song|title|song\s*title)\s*[:\-–]\s*(.+)$"#)
    /// "Song Chords by Artist". A bare "by" is left alone: it is part of too many titles ("Stand by Me").
    private static let descriptorBy = regex(#"^(.+?)\s+\(?(?:official\s+)?(?:guitar\s+|bass\s+|ukulele\s+)?(?:tabs?|chords?|tablature)(?:\s*(?:&|and)\s*(?:tabs?|chords?|lyrics))?\)?\s+by\s+(.+)$"#)
    /// A tab site's print title: "OFFICIAL SONG CHORDS & TABS by Artist @ Site.com".
    private static let sitePrefix = regex(#"^\s*official\s+"#)
    private static let siteSuffix = regex(#"\s*(?:@|\bat\b|[-–—|])\s*[\w-]+\.(?:com|net|org)\s*$"#)
    private static let separator = regex(#"^(.+?)\s+[-–—|]\s+(.+)$"#)
    private static let descriptorWords = #"(?:official|guitar|bass|ukulele|acoustic|fingerstyle|solo|easy|tabs?|chords?|tablature|lyrics|ver(?:sion|\.)?\s*\d+|v\d+)"#
    private static let descriptorSuffix = regex(#"[\s\-–—(\[]*\b"# + descriptorWords + #"\b[)\]]*\s*$"#)
    private static let descriptorOnly = regex(#"^(?:\W*\b"# + descriptorWords + #"\b\W*)+$"#)
    private static let noise = regex(
        #"https?:|www\.|\b[\w-]+\.(?:com|net|org|io|co|fm)\b|^\s*(?:page\s*)?\d+\s*(?:/|of)\s*\d+\s*$|^\s*\d{1,2}:\d{2}\b|^\s*(?:difficulty|key|time|meter|author|rating|views?|last\s+edit|strumming)\b\s*[:\-–]|^[\W\d_]+$"#)
    private static let sectionLabel = regex(
        #"^\[.*\]:?$|^(?:intro(?:duction)?|verse|pre[- ]?chorus|chorus|refrain|bridge|interlude|instrumental|turnaround|solo|outro|coda|ending|theme|variation|riff)(?:\s+[A-Za-z0-9]+)?:?$"#)
    private static let genericFileName = regex(
        #"^(?:img|image|scan(?:ned)?|screen\s*shot|photo|picture|document|doc|untitled|file|pdf|tabs?|download|pxl|dsc|capture|clipboard|pasted|new|note)?[\s_\-0-9.()a-f]*(?:\bat\b[\s0-9.]*(?:am|pm)?)?$"#)

    /// Whether a line can be a heading at all: not tab, chords, a section label, a hint or page furniture.
    static func isHeadingCandidate(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2, text.count <= 80 else { return false }
        // A misread tab row often comes back as one letter repeated ("TTTTTT").
        let letters = text.lowercased().filter(\.isLetter)
        guard !letters.isEmpty, letters.count < 3 || Set(letters).count > 1 else { return false }
        if TabReader.looksLikeTabLine(text) || dashDensity(text) > 0.3 { return false }
        if matches(noise, text) || matches(sectionLabel, text) || matches(credit, text) { return false }
        if !IngestHints(text: text).isEmpty { return false }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if !words.isEmpty, words.allSatisfy(TabReader.isChord) { return false }
        return true
    }

    private static func dashDensity(_ text: String) -> Double {
        Double(text.filter { "-–—_|=".contains($0) }.count) / Double(max(1, text.count))
    }

    /// Title and artist from the heading of page one: the largest line near the top is the
    /// title; the artist comes from "Title – Artist", "by Artist" or the line just below.
    static func naming(from lines: [HeadingLine]) -> Naming {
        let head = lines.filter { $0.top <= headingDepth }.prefix(headingLineLimit)
        let candidates = head.filter { $0.confidence >= minimumConfidence && isHeadingCandidate($0.text) }
        guard let largest = candidates.map(\.size).max(), largest > 0,
              let titleLine = candidates.first(where: { $0.size >= largest * 0.88 }) else { return Naming() }
        var naming = split(heading: titleLine.text)
        guard naming.title != nil else { return Naming() }
        if naming.artist == nil {
            let below = head.drop { $0 != titleLine }.dropFirst().prefix(3)
            for line in below {
                if let labelled = firstMatch(byLine, line.text)?[1] ?? firstMatch(artistLabel, line.text)?[1] {
                    naming.artist = clean(labelled)
                    break
                }
            }
            if naming.artist == nil, let next = below.first, isHeadingCandidate(next.text), next.text.count <= 48,
               next.size < titleLine.size * 0.97, next.size >= titleLine.size * 0.4, !matches(titleLabel, next.text) {
                naming.artist = clean(next.text)
            }
        }
        return naming
    }

    /// Title and artist from plain text, where only line order is known: the first heading-like
    /// line among the opening lines, before any tab starts.
    static func naming(fromText text: String) -> Naming {
        var lines: [HeadingLine] = []
        for (index, line) in normalizeLineEndings(text).components(separatedBy: "\n").prefix(headingLineLimit).enumerated() {
            if TabReader.looksLikeTabLine(line) { break }
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            // Earlier lines count as larger, so the first candidate wins.
            lines.append(HeadingLine(text: line, size: 1 - Double(lines.count) * 0.2, top: Double(index) * 0.01))
        }
        var naming = naming(from: lines)
        // A single unlabelled line under the title is too weak a signal in plain text.
        if let artist = naming.artist, let title = naming.title,
           !lines.prefix(4).contains(where: { labelsArtist($0.text, artist: artist, title: title) }) { naming.artist = nil }
        return naming
    }

    private static func labelsArtist(_ line: String, artist: String, title: String) -> Bool {
        guard line.localizedCaseInsensitiveContains(artist) else { return false }
        return matches(byLine, line) || matches(artistLabel, line) || matches(descriptorBy, line)
            || (line.localizedCaseInsensitiveContains(title) && matches(separator, line))
    }

    /// Splits one heading line: "Song – Artist", "Song Chords by Artist", "Title: Song".
    static func split(heading raw: String) -> Naming {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let labelled = firstMatch(titleLabel, text)?[1] { text = labelled }
        for site in [sitePrefix, siteSuffix] {
            text = site.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        }
        var artist: String?
        if let parts = firstMatch(descriptorBy, text), let name = parts[1], let by = parts[2] {
            text = name
            artist = by
        } else if let parts = firstMatch(separator, text), let name = parts[1], let by = parts[2],
                  by.contains(where: \.isLetter), !matches(descriptorOnly, by) {
            text = name
            artist = by
        }
        let title = clean(stripDescriptors(text))
        return Naming(title: title, artist: title == nil ? nil : artist.flatMap { clean(stripDescriptors($0)) })
    }

    private static func stripDescriptors(_ text: String) -> String {
        var value = text
        for _ in 0..<4 {
            let ns = value as NSString
            guard let match = descriptorSuffix.firstMatch(in: value, range: NSRange(location: 0, length: ns.length)),
                  match.range.location > 0 else { break }
            value = ns.substring(to: match.range.location)
        }
        return value
    }

    /// Trims quotes, stray punctuation and runs of spaces; all-caps headings become title case.
    static func clean(_ raw: String) -> String? {
        var text = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"“”‘'`*_~:;,-–—|·•"))
        let letters = text.filter(\.isLetter)
        guard letters.count >= 2 else { return nil }
        if letters.count > 3, letters.allSatisfy(\.isUppercase) { text = text.capitalized }
        return String(text.prefix(titleLimit))
    }

    /// "my_song.txt" → "my song" (the web importer's rule), or nil when the name says nothing
    /// about the song ("IMG_2041.jpg", "Scan 3.pdf", "Screenshot 2026-12-01 at 9.41.12.png").
    static func title(fromFileName name: String?) -> String? {
        guard let name else { return nil }
        let base = (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
        guard base.contains(where: \.isLetter), !matches(genericFileName, base) else { return nil }
        return String(base.prefix(titleLimit))
    }

    /// The suggestion for a document: the heading when it has one, else the file name.
    /// `preferFileName` keeps the web importer's rule for text files, whose name is usually the song.
    static func suggestion(heading: Naming, fileName: String?, preferFileName: Bool = false) -> Naming {
        let fromFile = title(fromFileName: fileName).map { split(heading: $0) } ?? Naming()
        let primary = preferFileName ? fromFile : heading
        let secondary = preferFileName ? heading : fromFile
        // When the file name is the title, the heading is still the better source for the artist.
        let artist = preferFileName ? (heading.artist ?? fromFile.artist) : (primary.title == nil ? secondary.artist : primary.artist)
        return Naming(title: primary.title ?? secondary.title, artist: artist)
    }

    /// Placeholder used when neither the page nor the file name names the song, e.g. "Scan Dec 1".
    static func placeholderTitle(_ kind: String, date: Date = Date()) -> String {
        "\(kind) \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

/// Capo, tuning and tempo lines found in a document, each with the line it came from so the
/// import sheet can show its evidence ("Use capo 2?"). Nothing here changes a song.
struct IngestHints: Sendable, Equatable {
    struct Found<Value: Sendable & Equatable>: Sendable, Equatable {
        var value: Value
        /// The line as it appears in the document.
        var line: String
    }

    var capo: Found<Int>?
    var tuning: Found<String>?
    var tempo: Found<Int>?

    var isEmpty: Bool { capo == nil && tuning == nil && tempo == nil }

    /// One chip per hint that would change a new song, in a fixed order. A hint that only
    /// restates the default (no capo, standard tuning) is left out.
    var suggestions: [Suggestion] {
        [capo.flatMap { $0.value == 0 ? nil : .capo($0.value, line: $0.line) },
         tuning.flatMap { $0.value == Song.defaultTuning ? nil : .tuning($0.value, line: $0.line) },
         tempo.flatMap { $0.value == Song.defaultBPM ? nil : .tempo($0.value, line: $0.line) }].compactMap { $0 }
    }

    enum Suggestion: Sendable, Equatable, Identifiable {
        case capo(Int, line: String)
        case tuning(String, line: String)
        case tempo(Int, line: String)

        var id: String { label }

        var label: String {
            switch self {
            case .capo(let fret, _): "Use capo \(fret)?"
            case .tuning(let name, _): "Use \(name) tuning?"
            case .tempo(let bpm, _): "Use \(bpm) bpm?"
            }
        }

        var line: String {
            switch self {
            case .capo(_, let line), .tuning(_, let line), .tempo(_, let line): line
            }
        }
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let capoPattern = regex(#"\bcapo\b\s*(?:on|at|is|[:=\-–])?\s*(?:the\s+)?(?:fret\s*)?(?:(\d{1,2})(?:st|nd|rd|th)?|((?-i:[IVX]{1,4}))|(o))\b"#)
    private static let noCapoPattern = regex(#"\b(?:no\s+capo|capo\s*[:=\-–]?\s*(?:none|no)\b)"#)
    private static let tuningLabel = regex(#"\btuning\b\s*[:=\-–]?\s*(?:is\s+)?(.+?)\s*$"#)
    private static let tuningName = regex(#"\b(standard|drop(?:ped)?\s*[a-g][#b]?|double\s+drop\s*d|open\s*[a-g][#b]?m?|half[- ]step\s+down|whole[- ]step\s+down|dadgad)\b(?:\s+tuning)?"#)
    private static let tuningNotes = regex(#"^[\s(]*((?:[A-G][#b♯♭]?[\s\-–,]*){6})[\s)]*$"#)
    private static let tempoPatterns = [
        regex(#"(?:[♩♪]|\btempo\b|\bbpm\b|\bq\b|\bm\.?m\.?)\s*[=:\-–]?\s*(?:ca\.?\s*|approx\.?\s*)?(\d{2,3})\b"#),
        regex(#"\b(\d{2,3})\s*(?:bpm|b\.p\.m\.)(?!\w)"#),
        // A note glyph usually comes back from recognition as a stray letter: "J = 96".
        regex(#"^\W*\S{0,2}\s*=\s*(\d{2,3})\s*$"#),
    ]

    private static let romans = ["I": 1, "II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6, "VII": 7, "VIII": 8, "IX": 9, "X": 10, "XI": 11, "XII": 12]

    init(capo: Found<Int>? = nil, tuning: Found<String>? = nil, tempo: Found<Int>? = nil) {
        self.capo = capo
        self.tuning = tuning
        self.tempo = tempo
    }

    /// Reads the first capo, tuning and tempo line; tab rows are skipped.
    init(text: String) {
        for raw in IngestText.normalizeLineEndings(text).components(separatedBy: CharacterSet(charactersIn: "\n\u{0C}")) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.count >= 3, line.count <= 120, !TabReader.looksLikeTabLine(line) else { continue }
            if capo == nil, let fret = Self.capo(in: line) { capo = Found(value: fret, line: line) }
            if tuning == nil, let name = Self.tuning(in: line) { tuning = Found(value: name, line: line) }
            if tempo == nil, let bpm = Self.tempo(in: line) { tempo = Found(value: bpm, line: line) }
            if capo != nil, tuning != nil, tempo != nil { break }
        }
    }

    static func capo(in line: String) -> Int? {
        if IngestText.firstMatch(noCapoPattern, line) != nil { return 0 }
        guard let groups = IngestText.firstMatch(capoPattern, line) else { return nil }
        // Recognition often reads a lone zero as the letter O.
        let fret = groups[1].flatMap { Int($0) } ?? groups[2].flatMap { romans[$0] } ?? groups[3].map { _ in 0 }
        return fret.flatMap { Song.capoRange.contains($0) ? $0 : nil }
    }

    static func tempo(in line: String) -> Int? {
        for pattern in tempoPatterns {
            if let bpm = IngestText.firstMatch(pattern, line)?[1].flatMap({ Int($0) }), Song.bpmRange.contains(bpm) { return bpm }
        }
        return nil
    }

    /// "Tuning: D A D G A D" → "DADGAD"; "Drop D tuning" → "Drop D"; standard spellings → "Standard".
    static func tuning(in line: String) -> String? {
        if let value = IngestText.firstMatch(tuningLabel, line)?[1], !value.isEmpty {
            return named(value) ?? String(value.prefix(40))
        }
        guard line.range(of: "tuning", options: .caseInsensitive) != nil else { return nil }
        return IngestText.firstMatch(tuningName, line)?[1].flatMap(named)
    }

    private static func named(_ value: String) -> String? {
        if let notes = IngestText.firstMatch(tuningNotes, value)?[1] {
            let compact = notes.filter { !" -–,".contains($0) }.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
            return compact.uppercased() == "EADGBE" ? Song.defaultTuning : compact
        }
        guard let name = IngestText.firstMatch(tuningName, value)?[1] else { return nil }
        let words = name.replacingOccurrences(of: "-", with: " ").split(separator: " ").map { $0.lowercased() }
        if words == ["standard"] { return Song.defaultTuning }
        if words == ["dadgad"] { return "DADGAD" }
        return words.map { $0.count <= 2 ? $0.prefix(1).uppercased() + $0.dropFirst() : $0.capitalized }.joined(separator: " ")
            .replacingOccurrences(of: "Dropped", with: "Drop")
    }
}
