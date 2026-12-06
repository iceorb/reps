import Foundation
import Testing
import UIKit
@testable import Reps

struct TabImportCleanupTests {
    @Test func cleansWhatAFixedPitchFaceCannotShow() {
        let cleaned = TabReader.clean("\u{FEFF}e|--0--|\u{00A0}\r\n\tB|--1--|\u{200B}  \n\n\n\n\nG|--0--|")
        #expect(cleaned == "e|--0--|\n        B|--1--|\n\n\nG|--0--|")
        // A tab after text lands on the next eight-column stop, so chords stay over their words.
        #expect(TabReader.clean("Em\tG") == "Em      G")
    }

    @Test func aCopiedPageKeepsItsMusicAndDropsItsFurniture() {
        let page = """
        Wonderwall Chords by Oasis
        1,234,567 views, added to favorites 45,678 times
        Difficulty: beginner
        Tuning: E A D G B E
        Capo: 2nd fret
        Author someuser [pro] 250. 3 contributors total, last edit on Jan 12, 2024

        [Intro]
        Em7  G  Dsus4  A7sus4

        [Verse 1]
        Em7           G
        Today is gonna be the day
        """
        let read = TabReader.importSections(page)
        #expect(read.sections.map(\.name) == ["Intro", "Verse 1"])
        #expect(read.notes == "Tuning: E A D G B E\nCapo: 2nd fret")
    }

    @Test func musicAboveTheFirstHeadingStaysASection() {
        let read = TabReader.importSections("Em  G  D\n\n[Chorus]\nC  D  Em")
        #expect(read.sections.map(\.name) == ["Tab", "Chorus"])
        #expect(read.notes.isEmpty)
        // With no headings at all the text is one section, untouched.
        #expect(TabReader.importSections("Just some words\nand more").sections.map(\.name) == ["Tab"])
    }

    @Test func readsHeadingsAsPeopleWriteThem() {
        let text = "Verse 1 (palm mute)\nEm  G\n\nChorus x2\nC  D\n\nBridge - quiet\nAm\n\nPre-Chorus:\nF\n\n[Solo - guitar 1]\nG"
        #expect(TabReader.parseSections(text).map(\.name) == ["Verse 1 (palm mute)", "Chorus x2", "Bridge - quiet", "Pre-Chorus", "Solo - guitar 1"])
        // A lyric that happens to start with a section word is not a heading.
        #expect(TabReader.parseSections("Bridge over troubled water\nEm").map(\.name) == ["Tab"])
    }

    @Test func wideSystemsBreakAtBarLines() {
        let system = """
          Am          C           G
        e|--0--------|--3--------|--3--------|
        B|--1--------|--1--------|--0--------|
        G|--2--------|--0--------|--0--------|
        D|--2--------|--2--------|--0--------|
        A|--0--------|--3--------|--2--------|
        E|-----------|-----------|--3--------|
        """
        // Wide enough: untouched.
        #expect(TabReader.wrap(system, columns: 60) == system)
        let wrapped = TabReader.wrap(system, columns: 28).components(separatedBy: "\n")
        #expect(wrapped == [
            "  Am          C",
            "e|--0--------|--3--------|",
            "B|--1--------|--1--------|",
            "G|--2--------|--0--------|",
            "D|--2--------|--2--------|",
            "A|--0--------|--3--------|",
            "E|-----------|-----------|",
            "",
            "  G",
            "e|--3--------|",
            "B|--0--------|",
            "G|--0--------|",
            "D|--0--------|",
            "A|--2--------|",
            "E|--3--------|",
        ])
        // One measure per line when nothing more fits; a measure wider than the sheet stays whole.
        #expect(TabReader.wrap(system, columns: 8).components(separatedBy: "\n").filter { $0.hasPrefix("e|") }.count == 3)
        // Rows that do not share bar positions, and ordinary text, are left alone.
        let ragged = "e|--0--|--1--|\nB|--0-|---1--|\nG|--0--|--1--|\nD|--0--|--1--|\nA|--0--|--1--|\nE|--0--|--1--|\nlyrics that run on well past the width of the sheet"
        #expect(TabReader.wrap(ragged, columns: 10) == ragged)
    }

    @Test func tabShrinksToFitBeforeItScrolls() {
        let base: CGFloat = 13
        #expect(VerbatimTab.fittedSize(columns: 30, width: 330, base: base) == base)
        let fitted = VerbatimTab.fittedSize(columns: 50, width: 330, base: base)
        #expect(fitted < base && fitted > VerbatimTab.minimumSize)
        let advance = ("0" as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: fitted, weight: .regular)]).width
        #expect(advance * 50 <= 330)
        #expect(VerbatimTab.fittedSize(columns: 200, width: 330, base: base) == VerbatimTab.minimumSize)
        #expect(VerbatimTab.fittedSize(columns: 0, width: 330, base: base) == base)
    }
}

@MainActor
struct TabImportStoreTests {
    @Test func importingTextCleansItAndFillsNotes() {
        let store = LibraryStore(directory: nil, seeds: [])
        let song = store.importText(title: "Song", artist: nil, text: "Song by Band\nCapo: 2nd fret\n\nVerse 1\n\tEm\tG\nwords\u{00A0}here")
        #expect(song.sections.map(\.name) == ["Verse 1"])
        #expect(song.sections.first?.text == "        Em      G\nwords here")
        #expect(song.notes == "Capo: 2nd fret")
    }

    @Test func namesATabSitePrintout() {
        let naming = IngestText.split(heading: "OFFICIAL IVE SEEN IT CHORDS & TABS by Olivia Dean @ Ultimate-Guitar.Com")
        #expect(naming.title == "Ive Seen It")
        #expect(naming.artist == "Olivia Dean")
        #expect(IngestText.split(heading: "Wonderwall Chords by Oasis").title == "Wonderwall")
        #expect(IngestText.split(heading: "Stand by Me").title == "Stand by Me")
    }
}

@MainActor
struct LibraryInteractionTests {
    @Test func shelfSearchHandlesPastedAndUnaccentedQueriesAndPrioritizesTitleMatches() {
        var scanned = Song(id: "scan", title: "Lesson one", sections: [])
        scanned.recognizedText = "A study of allongés"
        let titled = Song(id: "title", title: "Allongés", sections: [])
        let unrelated = Song(id: "other", title: "Chord changes", sections: [])
        #expect(ShelfSort.library.matching([scanned, unrelated, titled], query: "  allonges\n").map(\.id) == ["title", "scan"])
    }

    @Test func aCancelledSuccessCannotReplaceTheNextImport() async throws {
        let model = IngestSourcesModel()
        let first = AsyncStream<Void>.makeStream()
        let second = AsyncStream<Void>.makeStream()
        let began = AsyncStream<Void>.makeStream()
        var received: [String] = []
        let result = try Ingest.document(fromText: "One")
        let firstRun = model.run({ _ in received.append("cancelled") }) { _ in
            began.continuation.yield(())
            // A file provider may finish after its requesting sheet has gone away.
            _ = await Task { for await _ in first.stream { break } }.value
            return result
        }
        for await _ in began.stream { break }
        let oldTask = try #require(firstRun)
        model.cancel()
        let secondRun = model.run({ _ in received.append("new") }) { _ in
            for await _ in second.stream { break }
            return result
        }
        let newTask = try #require(secondRun)
        first.continuation.yield(())
        await oldTask.value
        #expect(received.isEmpty)
        #expect(model.isBusy)
        second.continuation.yield(())
        await newTask.value
        #expect(received == ["new"])
    }
}
