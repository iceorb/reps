#if DEBUG
import SwiftUI
import UIKit

/// Launch arguments for screenshot runs, since the simulator cannot be tapped from a script:
/// `-RepsPracticeSong <id>` `-RepsPracticeSection <n>` `-RepsPracticeDemo long|ascii|bends|pdf|none`
/// `-RepsPracticePlay 1` `-RepsPracticeLoop 1` `-RepsPracticeSpeed 0.5` `-RepsPracticeFocus 1` `-RepsPracticeFocusAfter <s>`
/// `-RepsPracticeOptions 1` `-RepsPracticeStrum <chord>` `-RepsPracticeScroll banner|viewer|viewerEnd|notes`.
enum PracticeDebug {
    private static var defaults: UserDefaults { .standard }
    private static var didRun = false

    /// Seconds after launch at which focus mode opens; `-RepsPracticeFocus 1` opens it at once.
    static var focusDelay: Double? {
        if defaults.object(forKey: "RepsPracticeFocusAfter") != nil { return defaults.double(forKey: "RepsPracticeFocusAfter") }
        return defaults.bool(forKey: "RepsPracticeFocus") ? 0 : nil
    }

    @MainActor
    static func run(store: LibraryStore, router: AppRouter, playback: PracticePlayback,
                    showOptions: @escaping () -> Void, scroll: @escaping (String) -> Void) {
        guard !didRun else { return }
        didRun = true
        ChordStrummer.shared.warmUp()
        if let demo = defaults.string(forKey: "RepsPracticeDemo") {
            if demo == "none" {
                router.selectedSongID = nil
            } else if let song = demoSong(demo, store: store) {
                router.selectedSongID = song.id
            }
        }
        if let id = defaults.string(forKey: "RepsPracticeSong"), store.song(id: id) != nil { router.selectedSongID = id }
        if defaults.object(forKey: "RepsPracticeSection") != nil, let id = router.selectedSongID {
            store.updateSong(id) { $0.lastSection = defaults.integer(forKey: "RepsPracticeSection") }
        }
        if let target = defaults.string(forKey: "RepsPracticeScroll") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { scroll(target) }
        }
        if defaults.bool(forKey: "RepsPracticeOptions") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showOptions() }
        }
        if let chord = defaults.string(forKey: "RepsPracticeStrum"), let diagram = Fingerings.diagram(chord) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                print("PracticeDebug strum \(chord):", ChordStrummer.shared.strum(diagram, capo: 0))
            }
        }
        if defaults.bool(forKey: "RepsPracticePlay") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                if defaults.bool(forKey: "RepsPracticeLoop") { playback.setLooping(true) }
                let speed = defaults.double(forKey: "RepsPracticeSpeed")
                if speed > 0 { playback.setSpeed(speed) }
                playback.play()
                print("PracticeDebug play:", playback.isPlaying, playback.unavailable ?? "playable")
            }
        }
    }

    @MainActor
    private static func demoSong(_ kind: String, store: LibraryStore) -> Song? {
        let title = "Practice demo (\(kind))"
        if let existing = store.songs.first(where: { $0.title == title }) { return existing }
        switch kind {
        case "long":
            return store.importText(title: title, artist: "Demo", text: longTab)
        case "ascii":
            return store.importText(title: title, artist: nil, text: unalignedTab)
        case "bends":
            return store.importText(title: title, artist: nil, text: bendsTab)
        case "pdf":
            return store.importPDF(title: title, artist: "Demo", data: demoPDF(), fileName: "demo.pdf")
        default:
            return nil
        }
    }

    private static func bar(_ seed: Int, pulses: Int) -> [String] {
        var lines = Array(repeating: Array(repeating: Character("-"), count: pulses * 3 + 2), count: 6)
        for pulse in 0..<pulses {
            let string = (pulse * 2 + seed) % 6
            let fret = (pulse * 3 + seed * 5) % 13
            for (offset, digit) in String(fret).enumerated() { lines[string][1 + pulse * 3 + offset] = digit }
        }
        return lines.map { String($0) }
    }

    private static func system(bars: Int, pulses: Int, seed: Int, chords: [String]) -> String {
        let parts = (0..<bars).map { bar(seed + $0, pulses: pulses) }
        let names = ["e", "B", "G", "D", "A", "E"]
        let width = pulses * 3 + 3
        let labels = "  " + chords.map { (" " + $0).padding(toLength: width, withPad: " ", startingAt: 0) }.joined()
        let rows = names.indices.map { index in names[index] + "|" + parts.map { $0[index] }.joined(separator: "|") + "|" }
        return ([labels] + rows).joined(separator: "\n")
    }

    private static var longTab: String {
        var text = "[Intro]\n"
        text += system(bars: 4, pulses: 8, seed: 1, chords: ["Am", "C", "G", "Em"]) + "\n\nLet ring, repeat x2\n\n"
        text += system(bars: 4, pulses: 8, seed: 3, chords: ["F", "C", "G7", "Am"]) + "\n\n"
        text += "[Verse]\n"
        for seed in 0..<6 {
            text += system(bars: 2, pulses: 8, seed: seed * 2, chords: ["Dm", "A7"]) + "\n\n"
        }
        text += "[Chorus]\n" + system(bars: 6, pulses: 8, seed: 7, chords: ["C", "G", "Am", "F", "C", "G"]) + "\n"
        text += "\n[Bridge]\n[Outro]\n" + system(bars: 2, pulses: 4, seed: 2, chords: ["Em", "Am"])
        return text
    }

    private static let unalignedTab = """
    [Riff]
    e|--0--3--|--2--|
    B|--1--0--|--3-|
    G|--0--0--|--2--|
    D|--2--0--|--0--|
    A|--3--2--|-----|
    E|-----3--|-----|

    Play twice, then the chorus.
    """

    private static let bendsTab = """
    [Solo]
      Am
    e|--5h7--8b10--|--5p3--0--|
    B|--5-----8----|--5-------|
    G|--5-----7----|--5-------|
    D|-------------|----------|
    A|-------------|----------|
    E|-------------|----------|
    """

    private static func demoPDF() -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for page in 1...2 {
                context.beginPage()
                let title = "Demo PDF tab — page \(page)" as NSString
                title.draw(at: CGPoint(x: 48, y: 48), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
                let body = (0..<6).map { _ in "e|--0--3--2--0--|--3--2--0-----|" }.joined(separator: "\n") as NSString
                for row in 0..<5 {
                    body.draw(at: CGPoint(x: 48, y: 110 + CGFloat(row) * 130),
                              withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)])
                }
            }
        }
    }
}
#endif
