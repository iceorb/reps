import Foundation

enum SessionSource: String, Codable, Sendable {
    case timer
    case smart
    case manual
}

/// One practice log entry. Sessions count toward the local date they end on.
struct PracticeSession: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var songId: String
    var songTitle: String
    var startedAt: Date
    var endedAt: Date
    var seconds: Int
    var updatedAt: Date?
    var source: SessionSource?
    var drill: DrillAttempt?

    init(id: String = UUID().uuidString.lowercased(), songId: String, songTitle: String, startedAt: Date, endedAt: Date,
         seconds: Int, updatedAt: Date? = nil, source: SessionSource? = nil, drill: DrillAttempt? = nil) {
        self.id = id; self.songId = songId; self.songTitle = songTitle; self.startedAt = startedAt
        self.endedAt = endedAt; self.seconds = seconds; self.updatedAt = updatedAt; self.source = source; self.drill = drill
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        songId = try c.decode(String.self, forKey: .songId)
        songTitle = try c.decode(String.self, forKey: .songTitle)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endedAt = try c.decode(Date.self, forKey: .endedAt)
        guard let value = c.decodeLenientDouble(forKey: .seconds) else {
            throw DecodingError.dataCorruptedError(forKey: .seconds, in: c, debugDescription: "seconds")
        }
        seconds = Int(value.rounded())
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        drill = try? c.decodeIfPresent(DrillAttempt.self, forKey: .drill)
        source = try? c.decodeIfPresent(SessionSource.self, forKey: .source)
    }

    var isManual: Bool { source == .manual }
}

/// Per-device preferences (web localStorage: `fr.daily-goal`, practice-tools settings).
struct DevicePrefs: Codable, Equatable, Sendable {
    static let goalRange = 1...480
    static let timerMinutesRange = 1...240
    static let practiceReminderMinuteRange = 0...1439

    var lastGoalCelebrationDay: String?
    var dailyGoalMinutes: Int = 30
    /// Metronome tempo the user last set per song id.
    var tempos: [String: Int] = [:]
    var selectedSongID: String?
    var installedCatalogVersion: Int = 0
    /// The daily practice reminder; this device only, never synced.
    var practiceReminderEnabled = false
    /// When the reminder fires, in minutes after midnight (7:00 pm).
    var practiceReminderMinute = 19 * 60

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DevicePrefs()
        lastGoalCelebrationDay = try? c.decode(String.self, forKey: .lastGoalCelebrationDay)
        dailyGoalMinutes = (try? c.decode(Int.self, forKey: .dailyGoalMinutes)) ?? defaults.dailyGoalMinutes
        tempos = (try? c.decode([String: Int].self, forKey: .tempos)) ?? [:]
        selectedSongID = try? c.decodeIfPresent(String.self, forKey: .selectedSongID)
        installedCatalogVersion = (try? c.decode(Int.self, forKey: .installedCatalogVersion)) ?? 0
        practiceReminderEnabled = (try? c.decode(Bool.self, forKey: .practiceReminderEnabled)) ?? false
        let minute = (try? c.decode(Int.self, forKey: .practiceReminderMinute)) ?? defaults.practiceReminderMinute
        practiceReminderMinute = min(Self.practiceReminderMinuteRange.upperBound, max(Self.practiceReminderMinuteRange.lowerBound, minute))
    }

    func tempo(for song: Song) -> Int {
        let value = tempos[song.id] ?? song.bpm
        return min(Song.bpmRange.upperBound, max(Song.bpmRange.lowerBound, value))
    }
}
