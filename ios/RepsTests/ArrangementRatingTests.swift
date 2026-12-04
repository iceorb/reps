import Testing
@testable import Reps

struct ArrangementRatingTests {
    @Test func starterDefaultsAreCompleteAndKeepSongsUnedited() {
        let catalog = ArrangementRatings.catalog
        let starters = StarterCatalog.seeds()
        #expect(Set(catalog.songs.keys).subtracting(StarterCatalog.retiredIDs) == Set(starters.map(\.id)))
        for song in starters {
            #expect(catalog.difficulties.contains(song.arrangementRating.difficulty ?? ""))
            #expect(catalog.playingStyles.contains(song.arrangementRating.playingStyle ?? ""))
            #expect(song.difficulty == nil && song.playingStyle == nil)
        }
        #expect(catalog.songs["about-you-easy"]?.summary == "Late beginner · Fingerstyle solo")
        #expect(catalog.songs["about-you-johnmp"]?.summary == "Upper intermediate · Fingerstyle solo")
        #expect(catalog.songs["about-you-the-1975"]?.playingStyle == "Fingerstyle solo")
        #expect(catalog.songs["kilby-girl-the-backseat-lovers"]?.playingStyle == "Rhythm guitar")
    }

    @Test func userChoicesRoundTripAndResetIndependently() throws {
        let song = Song(id: "uploaded", title: "My arrangement", sections: [])
        #expect(song.arrangementRating.summary.isEmpty)
        var draft = SongDraft(song)
        draft.difficulty = "Beginner"
        draft.playingStyle = "Lead solo"
        let data = try RepsJSON.encoder().encode(draft.applied(to: song))
        let restored = try RepsJSON.decoder().decode(Song.self, from: data)
        #expect(restored.arrangementRating.summary == "Beginner · Lead solo")
        var edited = SongDraft(restored)
        edited.difficulty = nil
        #expect(edited.applied(to: restored).arrangementRating.summary == "Lead solo")
    }

    @Test func spokenRatingIncludesOnlyKnownFields() {
        let rating = ArrangementRating(difficulty: "Intermediate", playingStyle: "Fingerstyle solo")
        #expect(rating.level == 3)
        #expect(rating.accessibilityDescription == "Difficulty 3 of 5, Intermediate. Playing style, Fingerstyle solo")
        let style = ArrangementRating(difficulty: nil, playingStyle: "Lead solo")
        #expect(style.level == nil && style.accessibilityDescription == "Playing style, Lead solo")
    }
}
