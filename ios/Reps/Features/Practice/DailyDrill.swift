import SwiftUI

struct DrillAttempt: Codable, Hashable, Sendable {
    var level: Int
    var section: String?
    var steady: Bool?
    /// Prior days of the same timer, when a drill crosses local midnight.
    var priorDaySeconds: Int?
}

struct DailyDrill: Decodable {
    let title, unit, pattern, first, fix, recall, apply, check: String
    let sourcePage, bookletPage: Int
    static let songID = "first-position"
    static let seconds = 360
    static let books = [songID: load("daily-drills"), "moving-voices": load("moving-voices-lessons")]
    static func isCourse(_ id: String) -> Bool { books[id] != nil }
    static var levels: [Self] { books[songID] ?? [] }

    private static func load(_ resource: String) -> [Self] {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }

    static func phase(at seconds: Int) -> Int {
        switch seconds {
        case ..<60: 0
        case ..<180: 1
        case ..<240: 2
        default: 3
        }
    }

    static let phases = ["Find the notes", "Work on the movement", "Try from memory", "Play the phrase"]

    struct Progress {
        let passed: Set<Int>
        let latest: PracticeSession?

        init(sessions: [PracticeSession], level: Int, courseID: String = DailyDrill.songID) {
            let levels = DailyDrill.books[courseID] ?? []
            let complete = sessions.filter {
                $0.songId == courseID && $0.seconds + ($0.drill?.priorDaySeconds ?? 0) >= seconds && levels.indices.contains($0.drill?.level ?? -1)
            }
            passed = Set(complete.compactMap { $0.drill?.steady == true ? $0.drill?.level : nil })
            latest = complete.filter { $0.drill?.level == level }.max { ($0.endedAt, $0.id) < ($1.endedAt, $1.id) }
        }
    }
}

struct DailyDrillCard: View {
    let song: Song
    var openTab: (Int) -> Void
    @State private var showsBooklet = false
    @Environment(LibraryStore.self) private var store
    @Environment(SessionClock.self) private var clock

    private func select(_ lesson: DailyDrill) {
        guard let offset = song.sections.firstIndex(where: { $0.name == lesson.title }) else { return }
        _ = store.updateSong(song.id) { $0.lastSection = offset }
    }

    var body: some View {
        let levels = DailyDrill.books[song.id] ?? []
        let selected = song.sections[safe: song.currentSectionIndex]?.name
        let active = clock.timer?.songId == song.id ? clock.timer?.drill?.level : nil
        if let index = active ?? levels.firstIndex(where: { $0.title == selected }), let lesson = levels[safe: index] {
            let progress = DailyDrill.Progress(sessions: store.sessions, level: index, courseID: song.id)
            Card {
                HStack {
                    Text(lesson.unit).repsText(.eyebrow).foregroundStyle(Theme.muted)
                    Spacer()
                    Text("Lesson \(index + 1) of \(levels.count)").repsText(.caption).foregroundStyle(Theme.muted)
                }
                Text(lesson.title).repsText(.title)
                Text(lesson.pattern).repsText(.bodyStrong)
                if let timer = clock.timer, active != nil {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let elapsed = Int(timer.elapsed(at: tick.date))
                        let phase = DailyDrill.phase(at: elapsed)
                        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                            ProgressView(value: min(1, max(0, Double(elapsed) / Double(DailyDrill.seconds))))
                            Text(DailyDrill.phases[phase] + " · " + PracticeStats.clockText(Int(ceil(timer.remainingTime(at: tick.date)))))
                                .repsText(.bodyStrong).monospacedDigit()
                            Text([lesson.first, lesson.fix, lesson.recall, lesson.apply][phase]).repsText(.callout)
                        }
                    }
                    FlowLayout(spacing: Theme.Spacing.s) {
                        Button(clock.isRunning ? "Pause lesson" : "Resume lesson") {
                            if clock.isRunning { clock.pause() } else { clock.resume() }
                        }.buttonStyle(.repsPrimary)
                        Button("Finish early") { clock.finish() }.buttonStyle(.repsPlain)
                    }
                } else if let entry = progress.latest, entry.drill?.steady == nil {
                    Text(lesson.check).repsText(.callout)
                    FlowLayout(spacing: Theme.Spacing.s) {
                        Button("Played it cleanly") { rate(entry, steady: true) }.buttonStyle(.repsPrimary)
                        Button("Keep practicing") { rate(entry, steady: false) }.buttonStyle(.repsPlain)
                    }
                } else {
                    Text(lesson.first).repsText(.callout)
                    if progress.latest?.drill?.steady == false {
                        Text("Repeat this lesson when you next pick up the guitar.").repsText(.caption)
                    }
                    Button(clock.timer == nil ? "Start 6-minute lesson" : "Practice timer in use") {
                        clock.start(kind: .countdown, songID: song.id, songTitle: song.title,
                                    drill: DrillAttempt(level: index, section: lesson.title))
                    }.buttonStyle(.repsPrimary).disabled(clock.timer != nil)
                    if progress.passed.contains(index), let next = levels.indices.first(where: { !progress.passed.contains($0) && song.sections.map(\.name).contains(levels[$0].title) }) {
                        Button("Next study · " + levels[next].title) { select(levels[next]) }.buttonStyle(.repsPlain)
                    }
                }
                FlowLayout(spacing: Theme.Spacing.s) {
                    Button("Open lesson tab") {
                        if let section = song.sections.firstIndex(where: { $0.name == lesson.title }) {
                            openTab(section)
                        }
                    }
                    .buttonStyle(.repsPlain)
                    if active == nil {
                        Menu("Choose lesson") {
                            ForEach(levels.indices, id: \.self) { i in
                                if song.sections.contains(where: { $0.name == levels[i].title }) {
                                    Button { select(levels[i]) } label: {
                                        if progress.passed.contains(i) { Label(levels[i].title, systemImage: "checkmark") }
                                        else { Text(levels[i].title) }
                                    }
                                }
                            }
                        }.buttonStyle(.repsPlain)
                    }
                }
                Text("\(progress.passed.count) of \(levels.count) complete").repsText(.caption).foregroundStyle(Theme.muted)
                if let url = StarterCatalog.referencePDF(for: song) {
                    Button("Read Carcassi · p. \(lesson.sourcePage)") { showsBooklet = true }
                        .font(.footnote).buttonStyle(.borderless)
                        .fullScreenCover(isPresented: $showsBooklet) {
                            TabDocumentViewer(url: url, title: "Carcassi · Guitar method", initialPageIndex: lesson.bookletPage - 1)
                        }
                }
            }
        }
    }

    private func rate(_ session: PracticeSession, steady: Bool) {
        guard var entry = store.sessions.first(where: { $0.id == session.id }) else { return }
        entry.drill?.steady = steady
        entry.updatedAt = Date()
        store.recordSession(entry)
    }
}
