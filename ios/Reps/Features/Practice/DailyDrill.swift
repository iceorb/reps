import SwiftUI

struct DrillAttempt: Codable, Hashable, Sendable {
    var level: Int
    var section: String?
    var steady: Bool?
}

struct DailyDrill: Decodable {
    let title, pattern, first, fix, recall, apply, check: String
    static let seconds = 240
    static let levels: [Self] = {
        guard let url = Bundle.main.url(forResource: "daily-drills", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }()

    static func phase(at seconds: Int) -> Int {
        switch seconds {
        case ..<30: 0
        case ..<120: 1
        case ..<180: 2
        default: 3
        }
    }

    static let phases = ["Try it", "Fix one spot", "Play from memory", "Use it in a song"]

    /// A day can earn one check. An unfinished timer keeps its journal minutes without advancing.
    struct Progress {
        let level: Int
        let cleanDays: Int
        let today: PracticeSession?
        let canChooseStart: Bool

        init(sessions: [PracticeSession], now: Date) {
            let day = LocalDay(now)
            let completed = sessions.filter {
                guard let attempt = $0.drill else { return false }
                return levels.indices.contains(attempt.level) && $0.seconds >= seconds && LocalDay($0.endedAt) <= day
            }.sorted { ($0.endedAt, $0.id) < ($1.endedAt, $1.id) }
            canChooseStart = completed.isEmpty
            var next = completed.first?.drill?.level ?? 0, clean = 0
            var lastDay: LocalDay?, current: PracticeSession?
            for session in completed {
                let date = LocalDay(session.endedAt)
                guard date != lastDay, let attempt = session.drill else { continue }
                lastDay = date
                if date == day { current = session }
                guard attempt.level == next else { continue }
                clean = attempt.steady == true ? clean + 1 : 0
                if clean == 2 { next = min(next + 1, levels.count - 1); clean = 0 }
            }
            level = next; cleanDays = clean; today = current
        }
    }
}

struct DailyDrillCard: View {
    let song: Song?
    @State private var startingLevel = 0
    @Environment(LibraryStore.self) private var store
    @Environment(SessionClock.self) private var clock

    var body: some View {
        if !DailyDrill.levels.isEmpty {
            TimelineView(.periodic(from: .now, by: 60)) { time in
                let progress = DailyDrill.Progress(sessions: store.sessions, now: time.date)
                let active = clock.timer?.drill
                let index = active?.level ?? progress.today?.drill?.level ?? (progress.canChooseStart ? startingLevel : progress.level)
                if let lesson = DailyDrill.levels[safe: index] {
                    Card {
                        HStack {
                            Text("Daily drill").repsText(.eyebrow).foregroundStyle(Theme.muted)
                            Spacer()
                            Text("4 min · Skill \(index + 1)/\(DailyDrill.levels.count)").repsText(.caption).foregroundStyle(Theme.muted)
                        }
                        Text(lesson.title).repsText(.title).foregroundStyle(Theme.inkBright)
                        Text(lesson.pattern).repsText(.bodyStrong).foregroundStyle(Theme.ink)
                        if let timer = clock.timer, let attempt = active {
                            TimelineView(.periodic(from: .now, by: 1)) { tick in
                                let elapsed = Int(timer.elapsed(at: tick.date))
                                let phase = DailyDrill.phase(at: elapsed)
                                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                                    ProgressView(value: min(1, max(0, Double(elapsed) / Double(DailyDrill.seconds))))
                                    Text(DailyDrill.phases[phase] + " · " + PracticeStats.clockText(Int(ceil(timer.remainingTime(at: tick.date)))))
                                        .repsText(.bodyStrong).monospacedDigit()
                                    Text([lesson.first, lesson.fix, lesson.recall, lesson.apply][phase]).repsText(.callout)
                                    if phase == 3 { Text([timer.songTitle, attempt.section].compactMap { $0 }.joined(separator: " · ")).repsText(.caption) }
                                }
                            }
                            Button(clock.isRunning ? "Pause drill" : "Resume drill") {
                                if clock.isRunning { clock.pause() } else { clock.resume() }
                            }.buttonStyle(.repsPlain)
                        } else if let session = progress.today {
                            if let steady = session.drill?.steady {
                                Text(steady ? "Logged for today. " + nextStep(progress, after: index) : "Logged for today. Repeat this skill next time.")
                                    .repsText(.callout)
                            } else {
                                Text(lesson.check).repsText(.callout)
                                FlowLayout(spacing: Theme.Spacing.s) {
                                    Button("Two clean tries") { rate(session, steady: true) }.buttonStyle(.repsPrimary)
                                    Button("Needs work") { rate(session, steady: false) }.buttonStyle(.repsPlain)
                                }
                            }
                        } else {
                            Text(lesson.first).repsText(.callout)
                            if progress.canChooseStart && clock.timer == nil {
                                Menu("Choose starting skill") {
                                    ForEach(DailyDrill.levels.indices, id: \.self) { i in
                                        Button(DailyDrill.levels[i].title) { startingLevel = i }
                                    }
                                }.repsText(.caption).foregroundStyle(Theme.inkBright)
                            }
                            Text(progress.cleanDays > 0 ? "1 of 2 clean days. Try it from memory first."
                                 : index == DailyDrill.levels.count - 1 ? "After two clean days, choose a new passage."
                                 : "Two clean days unlock the next skill.")
                                .repsText(.caption).foregroundStyle(Theme.muted)
                            Button(clock.timer == nil ? "Start 4-minute drill" : "Practice timer in use") {
                                clock.start(kind: .countdown, songID: song?.id ?? FreePractice.id,
                                            songTitle: song?.title ?? FreePractice.title,
                                            drill: DrillAttempt(level: index, section: song.flatMap { $0.sections[safe: $0.currentSectionIndex]?.name }))
                            }.buttonStyle(.repsPrimary).disabled(clock.timer != nil)
                        }
                    }
                }
            }
        }
    }

    private func nextStep(_ progress: DailyDrill.Progress, after index: Int) -> String {
        if progress.level != index { return "Next time, " + DailyDrill.levels[progress.level].title.lowercased() + "." }
        if progress.cleanDays == 0 { return "Choose another pair of bars next time." }
        return "1 of 2 clean days. Try it from memory next time."
    }

    private func rate(_ session: PracticeSession, steady: Bool) {
        guard var entry = store.sessions.first(where: { $0.id == session.id }) else { return }
        entry.drill?.steady = steady
        entry.updatedAt = Date()
        store.recordSession(entry)
    }
}
