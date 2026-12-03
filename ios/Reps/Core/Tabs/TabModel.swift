import Foundation

/// A parsed tab section: aligned six-string systems interleaved with text the parser left raw.
struct TabScore: Hashable, Sendable {
    var blocks: [TabBlock]

    var systems: [TabSystem] {
        blocks.compactMap { if case .system(let system) = $0 { system } else { nil } }
    }
    var isEmpty: Bool { blocks.isEmpty }
    /// Distinct chord labels in reading order, as written.
    var chordNames: [String] {
        var seen = Set<String>()
        return systems.flatMap(\.chords).map(\.name).filter { seen.insert($0).inserted }
    }
    /// The six string lines of each system (high e first), the input `PlaybackScore.read` takes.
    var playbackSystems: [[String]] { systems.map(\.playbackLines) }
    /// True when raw text still holds tab-like lines, which the web treats as unplayable.
    var hasUnalignedTab: Bool {
        blocks.contains {
            guard case .text(let text) = $0 else { return false }
            return TabReader.looksLikeTabLine(text)
        }
    }
}

enum TabBlock: Hashable, Sendable {
    case system(TabSystem)
    case text(String)
}

/// Six strings sharing one column grid. Columns are UTF-16 offsets into the string body
/// (the text between the first and last bar line), so `width` is the grid size.
struct TabSystem: Hashable, Sendable {
    /// Original source lines, including the chord line if any.
    var source: String
    var width: Int
    /// Columns of inner bar lines within the body.
    var barColumns: [Int]
    var chords: [ChordLabel]
    /// Top to bottom as written (normally e B G D A E).
    var strings: [TabString]

    var playbackLines: [String] { Array(source.components(separatedBy: "\n").suffix(6)) }

    /// Horizontal position of a column centre, 0...1 (web `pos(index + 0.5)`).
    func fraction(ofColumn column: Double) -> Double {
        guard width > 0 else { return 0 }
        return max(0, min(Double(width), column)) / Double(width)
    }
    /// Bar line positions including both ends, 0...1.
    var barFractions: [Double] {
        [0] + barColumns.map { fraction(ofColumn: Double($0) + 0.5) } + [1]
    }
}

struct TabString: Hashable, Sendable {
    var name: String
    var notes: [TabNote]
}

/// A fret number or technique token ("3", "5h7", "x") at a column.
struct TabNote: Hashable, Sendable {
    var text: String
    var column: Int
    var isMuted: Bool { text == "x" || text == "X" }
    var fret: Int? { Int(text) }
}

struct ChordLabel: Hashable, Sendable {
    var name: String
    /// Column relative to the body; may be negative when written over the string name.
    var column: Int
}
