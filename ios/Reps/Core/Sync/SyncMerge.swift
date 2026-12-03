import Foundation

/// How two copies of the library become one. Every function is pure, and picks the larger of
/// its arguments in one fixed order (timestamp, then delete over edit, then content), so merging
/// is the same in any order, any number of times, on every device.
enum SyncMerge {
    static func song(_ a: SyncRecord<Song>, _ b: SyncRecord<Song>) -> SyncRecord<Song> {
        // Across devices "untouched" means "never edited": the starter catalog differs by app version.
        record(a, b, stamp: \.updatedAt, rank: { $0.arrangementRevision ?? 0 }) {
            LibraryMerge.songReplaces($0, $1, isUntouched: { $0.updatedAt == nil })
        }
    }

    static func session(_ a: SyncRecord<PracticeSession>, _ b: SyncRecord<PracticeSession>) -> SyncRecord<PracticeSession> {
        record(a, b, stamp: \.updatedAt, rank: { _ in 0 }) { LibraryMerge.sessionReplaces($0, $1) }
    }

    /// Per setting, the later change wins.
    static func settings(_ a: SyncedSettings, _ b: SyncedSettings) -> SyncedSettings {
        var merged = SyncedSettings()
        merged.dailyGoalMinutes = stamped(a.dailyGoalMinutes, b.dailyGoalMinutes)
        merged.tempos = a.tempos.merging(b.tempos) { stamped($0, $1) ?? $0 }
        return merged
    }

    static func library(_ a: SyncLibrary, _ b: SyncLibrary) -> SyncLibrary {
        SyncLibrary(songs: a.songs.merging(b.songs, uniquingKeysWith: song),
                    sessions: a.sessions.merging(b.sessions, uniquingKeysWith: session),
                    settings: settings(a.settings, b.settings))
    }

    /// The records of `merged` that `base` does not already hold in the same state.
    static func changes(from base: SyncLibrary, to merged: SyncLibrary) -> SyncLibrary {
        var changes = SyncLibrary()
        changes.songs = merged.songs.filter { base.songs[$0.key] != $0.value }
        changes.sessions = merged.sessions.filter { base.sessions[$0.key] != $0.value }
        if merged.settings.dailyGoalMinutes != base.settings.dailyGoalMinutes {
            changes.settings.dailyGoalMinutes = merged.settings.dailyGoalMinutes
        }
        changes.settings.tempos = merged.settings.tempos.filter { base.settings.tempos[$0.key] != $0.value }
        return changes
    }

    /// A delete beats an edit made at or before it; a later edit brings the record back.
    private static func record<Value: Encodable & Equatable>(
        _ a: SyncRecord<Value>, _ b: SyncRecord<Value>, stamp: (Value) -> Date?, rank: (Value) -> Int,
        replaces: (Value, Value) -> Bool
    ) -> SyncRecord<Value> {
        switch (a, b) {
        case let (.deleted(x), .deleted(y)):
            return .deleted(max(x, y))
        case let (.live(value), .deleted(date)), let (.deleted(date), .live(value)):
            if let edited = stamp(value), edited > date { return .live(value) }
            return .deleted(date)
        case let (.live(x), .live(y)):
            if x == y || replaces(x, y) { return a }
            if replaces(y, x) { return b }
            let (xStamp, yStamp) = (stamp(x) ?? .distantPast, stamp(y) ?? .distantPast)
            if xStamp != yStamp { return xStamp > yStamp ? a : b }
            if rank(x) != rank(y) { return rank(x) > rank(y) ? a : b }
            return SyncCodec.bytes(y).lexicographicallyPrecedes(SyncCodec.bytes(x)) ? a : b
        }
    }

    private static func stamped(_ a: Stamped<Int>?, _ b: Stamped<Int>?) -> Stamped<Int>? {
        guard let a else { return b }
        guard let b else { return a }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt ? a : b }
        return a.value >= b.value ? a : b
    }
}
