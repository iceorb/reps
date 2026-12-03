import Foundation

/// A record as sync sees it: its value, or the time it was deleted (a tombstone).
enum SyncRecord<Value: Equatable & Sendable>: Equatable, Sendable {
    case live(Value)
    case deleted(Date)

    var value: Value? {
        if case .live(let value) = self { return value }
        return nil
    }
}

/// A shared setting and when it was last changed.
struct Stamped<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var value: Value
    var updatedAt: Date
}

/// The prefs that follow the user across devices: the daily goal and per-song metronome tempos.
/// The selected song and the running timer stay on the device.
struct SyncedSettings: Codable, Equatable, Sendable {
    var dailyGoalMinutes: Stamped<Int>?
    var tempos: [String: Stamped<Int>] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dailyGoalMinutes = try c.decodeIfPresent(Stamped<Int>.self, forKey: .dailyGoalMinutes)
        tempos = try c.decodeIfPresent([String: Stamped<Int>].self, forKey: .tempos) ?? [:]
    }

    var isEmpty: Bool { dailyGoalMinutes == nil && tempos.isEmpty }
}

/// The whole library as one mergeable value, keyed by record id.
struct SyncLibrary: Equatable, Sendable {
    var songs: [String: SyncRecord<Song>] = [:]
    var sessions: [String: SyncRecord<PracticeSession>] = [:]
    var settings = SyncedSettings()

    var isEmpty: Bool { songs.isEmpty && sessions.isEmpty && settings.isEmpty }
}

/// Sync bookkeeping the store keeps beside the library (`sync-state.json`): what was deleted
/// and when the shared prefs last changed. Recorded whether or not sync is on.
struct SyncLocalState: Codable, Equatable, Sendable {
    var deletedSongs: [String: Date] = [:]
    var deletedSessions: [String: Date] = [:]
    var goalUpdatedAt: Date?
    var tempoUpdatedAt: [String: Date] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deletedSongs = (try? c.decode([String: Date].self, forKey: .deletedSongs)) ?? [:]
        deletedSessions = (try? c.decode([String: Date].self, forKey: .deletedSessions)) ?? [:]
        goalUpdatedAt = try? c.decodeIfPresent(Date.self, forKey: .goalUpdatedAt)
        tempoUpdatedAt = (try? c.decode([String: Date].self, forKey: .tempoUpdatedAt)) ?? [:]
    }
}
