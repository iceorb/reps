import Testing
@testable import Reps

struct ChordSheetTests {
    @Test func chordsStayWithWordsAndSyllables() throws {
        let score = TabReader.score("    Am   G\nOne word here\n[Em]sing a-[D]long")
        let sheet = try #require(ChordSheet(score: score))
        #expect(sheet.lines[0][1] == [.init(chord: "Am", lyric: "word")])
        #expect(sheet.lines[0][2] == [.init(chord: "G", lyric: "here")])
        #expect(sheet.lines[1][1] == [.init(chord: nil, lyric: "a-"), .init(chord: "D", lyric: "long")])
    }

    @Test func bundledSongsHaveReadableGuidesAndPreserveCustomSections() throws {
        let seeds = StarterCatalog.seeds()
        var olivia = try #require(seeds.first { $0.id == "ive-seen-it-olivia-dean" })
        for index in olivia.sections.indices {
            olivia.lastSection = index
            let guide = try #require(StarterCatalog.chordGuide(for: olivia))
            let sheet = try #require(ChordSheet(score: TabReader.score(olivia.sections[index].text), guide: guide))
            #expect(!sheet.chordNames.isEmpty)
            #expect(sheet.hasLyrics == (index > 0))
        }
        olivia.sections[olivia.currentSectionIndex].text = "My own arrangement"
        #expect(StarterCatalog.chordGuide(for: olivia) == nil)
        let jude = try #require(seeds.first { $0.id == "hey-jude-the-beatles" })
        let chart = try #require(ChordSheet(score: TabReader.score(jude.sections[0].text)))
        #expect(chart.hasLyrics && chart.lines.count == 4)
        #expect(chart.lines[0][1].first?.chord == "F")
    }
}
