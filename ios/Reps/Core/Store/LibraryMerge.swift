import Foundation

/// Which copy of a record survives a merge. iCloud sync decides here.
enum LibraryMerge {
    /// An incoming song replaces the local one only with a newer timestamped edit, or when the
    /// local copy is untouched and the incoming one is not.
    static func songReplaces(_ incoming: Song, _ local: Song?, isUntouched: (Song) -> Bool) -> Bool {
        guard let local else { return true }
        if isUntouched(local) { return !isUntouched(incoming) }
        guard let localTime = local.updatedAt, let incomingTime = incoming.updatedAt else { return false }
        return incomingTime > localTime
    }

    /// An incoming session replaces the local one only with a newer `updatedAt`.
    static func sessionReplaces(_ incoming: PracticeSession, _ local: PracticeSession?) -> Bool {
        guard let local else { return true }
        return (incoming.updatedAt ?? .distantPast) > (local.updatedAt ?? .distantPast)
    }
}
