import Foundation

/// A word stays together when a line reflows, including chord changes inside its syllables.
struct ChordSheet {
    struct Part: Equatable {
        var chord: String?
        var lyric: String
    }
    typealias Word = [Part]
    typealias Line = [Word]

    let lines: [Line]

    var chordNames: [String] { lines.flatMap { $0.flatMap { $0.compactMap(\.chord) } } }
    var hasLyrics: Bool { lines.contains { $0.contains { $0.contains { !$0.lyric.isEmpty } } } }

    init?(score: TabScore, guide: String? = nil) {
        let text = guide.map { [$0] } ?? score.blocks.compactMap { block -> String? in
            if case .text(let text) = block { return text }
            return nil
        }
        let chart = text.flatMap(Self.read)
        if chart.contains(where: { $0.contains { $0.contains { $0.chord != nil } } }) {
            lines = chart
        } else {
            lines = score.systems.map { system in
                system.chords.map { [Part(chord: $0.name, lyric: "")] }
            }.filter { !$0.isEmpty }
        }
        if lines.isEmpty { return nil }
    }

    private struct Mark {
        let chord: String
        let column: Int
    }

    private static let inline = try! NSRegularExpression(pattern: #"\[([^\[\]]+)\]"#)

    private static func inlineLine(_ line: String) -> Line? {
        let ns = line as NSString
        var lyric = "", cursor = 0
        var marks: [Mark] = []
        for match in inline.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let chord = ns.substring(with: match.range(at: 1))
            guard TabReader.isChord(chord) else { continue }
            lyric += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            marks.append(Mark(chord: chord, column: lyric.count))
            cursor = NSMaxRange(match.range)
        }
        guard !marks.isEmpty else { return nil }
        lyric += ns.substring(from: cursor)
        return words(lyric, marks)
    }

    private static func chordLine(_ line: String) -> [Mark]? {
        let names = line.split { $0.isWhitespace || $0 == "|" }
        guard !names.isEmpty, names.allSatisfy({ TabReader.isChord(String($0)) }) else { return nil }
        return names.map { Mark(chord: String($0), column: line.distance(from: line.startIndex, to: $0.startIndex)) }
    }

    private static func words(_ lyric: String, _ marks: [Mark]) -> Line {
        var line: Line = []
        var remaining = marks[...]
        for word in lyric.split(whereSeparator: { $0.isWhitespace }) {
            let start = lyric.distance(from: lyric.startIndex, to: word.startIndex)
            let end = start + word.count
            var parts: Word = []
            var cursor = word.startIndex
            var chord: String?
            while let next = remaining.first, next.column < end {
                let at = word.index(word.startIndex, offsetBy: max(0, next.column - start))
                if cursor < at || chord != nil { parts.append(Part(chord: chord, lyric: String(word[cursor..<at]))) }
                chord = next.chord
                cursor = at
                remaining = remaining.dropFirst()
            }
            parts.append(Part(chord: chord, lyric: String(word[cursor...])))
            line.append(parts)
        }
        line += remaining.map { [Part(chord: $0.chord, lyric: "")] }
        return line
    }

    private static func read(_ text: String) -> [Line] {
        let source = TabReader.clean(text).components(separatedBy: "\n")
        var result: [Line] = []
        var i = 0
        while i < source.count {
            let line = source[i]
            i += 1
            if let parsed = inlineLine(line) {
                result.append(parsed)
            } else if let marks = chordLine(line) {
                if i < source.count, !source[i].trimmingCharacters(in: .whitespaces).isEmpty,
                   chordLine(source[i]) == nil, inlineLine(source[i]) == nil, !TabReader.looksLikeTabLine(source[i]) {
                    result.append(words(source[i], marks))
                    i += 1
                } else {
                    result.append(words("", marks))
                }
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty, !TabReader.looksLikeTabLine(line) {
                result.append(words(line, []))
            }
        }
        return result
    }
}
