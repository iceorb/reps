import Foundation

/// Ratings describe the playable arrangement. The shared catalog supplies defaults
/// for existing libraries without turning a suggested rating into a user edit.
struct ArrangementRating: Decodable {
    let difficulty: String?
    let playingStyle: String?
    var guitarTone: String?

    var summary: String {
        [difficulty, playingStyle].compactMap { $0 }.joined(separator: " · ")
    }

    var level: Int? {
        guard let difficulty else { return nil }
        return ArrangementRatings.catalog.difficulties.firstIndex(of: difficulty).map { $0 + 1 }
    }

    var accessibilityDescription: String {
        let difficultyLabel = difficulty.map { name in
            level.map { "Difficulty \($0) of \(ArrangementRatings.catalog.difficulties.count), \(name)" } ?? "Difficulty, \(name)"
        }
        return [difficultyLabel, playingStyle.map { "Playing style, " + $0 }].compactMap { $0 }.joined(separator: ". ")
    }
}

struct ArrangementRatings: Decodable {
    let difficulties: [String]
    let playingStyles: [String]
    let songs: [String: ArrangementRating]

    static let catalog: Self = {
        guard let url = Bundle.main.url(forResource: "arrangement-ratings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Self.self, from: data) else {
            return Self(difficulties: [], playingStyles: [], songs: [:])
        }
        return catalog
    }()
}

extension Song {
    var arrangementRating: ArrangementRating {
        let suggested = ArrangementRatings.catalog.songs[id]
        return ArrangementRating(difficulty: difficulty ?? suggested?.difficulty,
                                 playingStyle: playingStyle ?? suggested?.playingStyle)
    }
}
