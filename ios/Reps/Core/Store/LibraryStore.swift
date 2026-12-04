import Foundation

/// Songs, sessions and device prefs, persisted as JSON in Application Support/Reps
/// (PDF tabs as files beside them). One instance is shared by every window.
@MainActor
@Observable
final class LibraryStore {
    nonisolated static let defaultDirectory: URL? = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Reps", isDirectory: true)

    /// Library order, as the shelf shows it.
    private(set) var songs: [Song] = []
    /// Most recent first.
    private(set) var sessions: [PracticeSession] = []
    var prefs = DevicePrefs() {
        didSet {
            guard prefs != oldValue else { return }
            write(prefs, to: "prefs.json")
            if !isApplyingSync { stampSharedPrefs(since: oldValue) }
        }
    }
    /// Set when a write fails; screens show it as a toast and clear it.
    var saveError: String?
    private(set) var goalCelebration: Date?
    /// Bumped when sync brings in or removes a PDF, so views reading `pdfURL(for:)` refresh.
    private(set) var pdfRevision = 0

    /// Deletions and shared-pref timestamps, kept so sync can tell a delete from a record it has not seen.
    @ObservationIgnored private(set) var syncState = SyncLocalState()
    /// Called after any change sync carries: songs, sessions, the daily goal, tempos.
    @ObservationIgnored var onSyncableChange: (() -> Void)?
    @ObservationIgnored private var isApplyingSync = false

    @ObservationIgnored private let directory: URL?

    /// `directory: nil` keeps everything in memory (previews and tests).
    init(directory: URL? = LibraryStore.defaultDirectory, seeds: [Song] = StarterCatalog.seeds()) {
        self.directory = directory
        if let directory {
            try? FileManager.default.createDirectory(at: directory.appendingPathComponent("PDFs"), withIntermediateDirectories: true)
            songs = read([Song].self, from: "songs.json") ?? []
            sessions = read([PracticeSession].self, from: "sessions.json") ?? []
            syncState = read(SyncLocalState.self, from: Self.syncStateFile) ?? SyncLocalState()
            // `prefs.didSet` runs even here; loading saved prefs is not a change to stamp.
            isApplyingSync = true
            prefs = read(DevicePrefs.self, from: "prefs.json") ?? DevicePrefs()
            isApplyingSync = false
        }
        install(seeds)
        sortAll()
    }

    // MARK: Songs

    func song(id: String?) -> Song? { id.flatMap { id in songs.first { $0.id == id } } }

    /// Saves a whole song, stamping `updatedAt` past any previous edit (web `saveSong`).
    @discardableResult
    func saveSong(_ song: Song, now: Date = Date()) -> Song {
        var saved = song
        let previous = songs.first { $0.id == song.id }
        let deletedAt = syncState.deletedSongs.removeValue(forKey: song.id)
        let seen = [previous?.updatedAt, deletedAt].compactMap { $0 }.max()
        saved.updatedAt = max(now, seen.map(RepsJSON.nextStamp) ?? now)
        if previous == nil, saved.libraryOrder == 0 { saved.libraryOrder = now.timeIntervalSince1970 * 1000 }
        if let index = songs.firstIndex(where: { $0.id == song.id }) { songs[index] = saved } else { songs.append(saved) }
        sortAll()
        persistSongs()
        if deletedAt != nil { persistSyncState() }
        onSyncableChange?()
        return saved
    }

    /// Edits one song in place, e.g. `store.updateSong(id) { $0.notes = text }`.
    @discardableResult
    func updateSong(_ id: String, _ change: (inout Song) -> Void) -> Song? {
        guard var song = song(id: id) else { return nil }
        change(&song)
        return saveSong(song)
    }

    func togglePin(_ id: String) {
        updateSong(id) { $0.pinned = !$0.isPinned }
    }

    /// Adds a pasted or uploaded text tab, split into sections.
    @discardableResult
    func importText(title: String, artist: String?, text: String, fileName: String? = nil) -> Song {
        let read = TabReader.importSections(text)
        return saveSong(Song(id: UUID().uuidString.lowercased(), title: title, artist: artist, kind: .text,
                             sections: read.sections, notes: read.notes.isEmpty ? nil : read.notes, fileName: fileName, createdAt: Date()))
    }

    /// Adds a PDF tab; the file is copied into the library. `recognizedText` makes it searchable.
    @discardableResult
    func importPDF(title: String, artist: String?, data: Data, fileName: String?, recognizedText: String? = nil) -> Song? {
        let song = Song(id: UUID().uuidString.lowercased(), title: title, artist: artist, kind: .pdf, sections: [],
                        fileName: fileName, recognizedText: recognizedText, createdAt: Date())
        guard writePDF(data, for: song.id) else { return nil }
        return saveSong(song)
    }

    func deleteSong(id: String) {
        if let song = song(id: id) { syncState.deletedSongs[id] = deletionStamp(after: song.updatedAt) }
        songs.removeAll { $0.id == id }
        if let url = pdfURL(forSongID: id) { try? FileManager.default.removeItem(at: url) }
        persistSongs()
        persistSyncState()
        onSyncableChange?()
    }

    func pdfURL(for song: Song) -> URL? {
        _ = pdfRevision
        guard song.kind == .pdf, let url = pdfURL(forSongID: song.id), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    // MARK: Sessions

    /// Adds or replaces a session. Fires `goalReached` when it carries today over the daily goal.
    func recordSession(_ session: PracticeSession, now: Date = Date()) {
        let before = todaySeconds(now: now)
        var session = session
        let previous = sessions.first { $0.id == session.id }
        let deletedAt = syncState.deletedSessions.removeValue(forKey: session.id)
        // A changed or un-deleted session must sort after every version other devices may hold.
        if previous != session, let seen = [previous?.updatedAt, deletedAt].compactMap({ $0 }).max(),
           (session.updatedAt ?? .distantPast) <= seen {
            session.updatedAt = max(now, RepsJSON.nextStamp(after: seen))
        }
        sessions.removeAll { $0.id == session.id }
        sessions.append(session)
        sortAll()
        persistSessions()
        if deletedAt != nil { persistSyncState() }
        onSyncableChange?()
        celebrateGoal(from: before, to: todaySeconds(now: now), now: now)
    }

    func celebrateGoal(from before: Int, to after: Int, now: Date) {
        let goal = prefs.dailyGoalMinutes * 60
        let day = LocalDay(now).key
        guard before < goal, after >= goal, prefs.lastGoalCelebrationDay != day else { return }
        prefs.lastGoalCelebrationDay = day
        goalCelebration = now
        Haptics.shared.goalReached()
    }

    func deleteSession(id: String) {
        if let session = sessions.first(where: { $0.id == id }) {
            syncState.deletedSessions[id] = deletionStamp(after: session.updatedAt)
        }
        sessions.removeAll { $0.id == id }
        persistSessions()
        persistSyncState()
        onSyncableChange?()
    }

    func todaySeconds(now: Date = Date()) -> Int { PracticeStats.todaySeconds(sessions, now: now) }

    /// Today's progress toward the daily goal, 0...1.
    func goalProgress(now: Date = Date()) -> Double {
        min(1, Double(todaySeconds(now: now)) / Double(max(1, prefs.dailyGoalMinutes * 60)))
    }

    // MARK: Sync

    private static let syncStateFile = "sync-state.json"
    /// Stamp for a shared pref changed before stamps were kept; it loses to any dated change.
    private static let unstamped = Date(timeIntervalSince1970: 0)

    /// Where this library keeps its PDFs; nil for an in-memory store.
    var pdfDirectory: URL? { directory?.appendingPathComponent("PDFs", isDirectory: true) }

    /// A song's PDF inside a library `PDFs` directory.
    nonisolated static func pdfFile(forSongID id: String, in directory: URL) -> URL {
        let name = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        return directory.appendingPathComponent(name).appendingPathExtension("pdf")
    }

    /// The library as sync merges it: every song and session by id, live or deleted, and the shared prefs.
    func syncLibrary() -> SyncLibrary {
        var library = SyncLibrary()
        for (id, date) in syncState.deletedSongs { library.songs[id] = .deleted(date) }
        for song in songs.reversed() { library.songs[song.id] = .live(song) }
        for (id, date) in syncState.deletedSessions { library.sessions[id] = .deleted(date) }
        for session in sessions.reversed() { library.sessions[session.id] = .live(session) }
        if let date = syncState.goalUpdatedAt {
            library.settings.dailyGoalMinutes = Stamped(value: prefs.dailyGoalMinutes, updatedAt: date)
        } else if prefs.dailyGoalMinutes != DevicePrefs().dailyGoalMinutes {
            library.settings.dailyGoalMinutes = Stamped(value: prefs.dailyGoalMinutes, updatedAt: Self.unstamped)
        }
        for (id, bpm) in prefs.tempos {
            library.settings.tempos[id] = Stamped(value: bpm, updatedAt: syncState.tempoUpdatedAt[id] ?? Self.unstamped)
        }
        return library
    }

    /// Folds records from a sync pass into the library. Each is merged with the copy here now,
    /// so an edit made while the pass ran is kept. Returns how many records changed.
    @discardableResult
    func applySync(_ changes: SyncLibrary) -> Int {
        guard !changes.isEmpty else { return 0 }
        let current = syncLibrary()
        let incomingSongs = changes.songs.filter { record in
            guard let song = record.value.value else { return true }
            return !StarterCatalog.isRetiredOriginal(song)
        }
        let songEdits = Self.resolve(incomingSongs, over: current.songs, merge: SyncMerge.song)
        let sessionEdits = Self.resolve(changes.sessions, over: current.sessions, merge: SyncMerge.session)

        if !songEdits.isEmpty {
            let known = Set(songs.map(\.id))
            songs = songs.compactMap { song in
                switch songEdits[song.id] {
                case .live(let replacement): replacement
                case .deleted: nil
                case nil: song
                }
            } + songEdits.values.compactMap(\.value).filter { !known.contains($0.id) }
            for (id, edit) in songEdits {
                guard case .deleted(let date) = edit else { syncState.deletedSongs[id] = nil; continue }
                syncState.deletedSongs[id] = date
                if let url = pdfURL(forSongID: id) { try? FileManager.default.removeItem(at: url) }
            }
            persistSongs()
            pdfRevision += 1
        }
        if !sessionEdits.isEmpty {
            let known = Set(sessions.map(\.id))
            sessions = sessions.compactMap { session in
                switch sessionEdits[session.id] {
                case .live(let replacement): replacement
                case .deleted: nil
                case nil: session
                }
            } + sessionEdits.values.compactMap(\.value).filter { !known.contains($0.id) }
            for (id, edit) in sessionEdits {
                if case .deleted(let date) = edit { syncState.deletedSessions[id] = date } else { syncState.deletedSessions[id] = nil }
            }
            persistSessions()
        }
        sortAll()

        let mine = SyncCodec.canonical(current.settings)
        let settings = SyncMerge.settings(mine, changes.settings)
        if settings != mine {
            var next = prefs
            if let goal = settings.dailyGoalMinutes {
                next.dailyGoalMinutes = min(DevicePrefs.goalRange.upperBound, max(DevicePrefs.goalRange.lowerBound, goal.value))
                syncState.goalUpdatedAt = goal.updatedAt
            }
            for (id, tempo) in settings.tempos {
                next.tempos[id] = min(Song.bpmRange.upperBound, max(Song.bpmRange.lowerBound, tempo.value))
                syncState.tempoUpdatedAt[id] = tempo.updatedAt
            }
            isApplyingSync = true
            prefs = next
            isApplyingSync = false
        }
        let count = songEdits.count + sessionEdits.count + (settings != mine ? 1 : 0)
        if count > 0 { persistSyncState() }
        return count
    }

    /// The incoming records that change what is here, after merging each with the local copy.
    private static func resolve<Value: Codable & Equatable & Sendable>(
        _ incoming: [String: SyncRecord<Value>], over current: [String: SyncRecord<Value>],
        merge: (SyncRecord<Value>, SyncRecord<Value>) -> SyncRecord<Value>
    ) -> [String: SyncRecord<Value>] {
        var edits: [String: SyncRecord<Value>] = [:]
        for (id, record) in incoming {
            guard let mine = current[id].map(SyncCodec.canonical) else { edits[id] = record; continue }
            let result = merge(mine, record)
            if result != mine { edits[id] = result }
        }
        return edits
    }

    /// Adds a tab under a known id. The sync inbox derives the id from the file, so every device
    /// that sees the file adds the same record. Skipped when the id was already added or deleted.
    @discardableResult
    func importTab(id: String, title: String, artist: String? = nil, text: String?, pdf: Data?, fileName: String?) -> Song? {
        guard song(id: id) == nil, syncState.deletedSongs[id] == nil else { return nil }
        let song = Song(id: id, title: title, artist: artist, kind: pdf == nil ? .text : .pdf,
                        sections: text.map(TabReader.parseSections) ?? [], fileName: fileName, createdAt: Date())
        if let pdf, !writePDF(pdf, for: id) { return nil }
        return saveSong(song)
    }

    /// Call after sync copies PDFs into `pdfDirectory`.
    func pdfsDidChange() { pdfRevision += 1 }

    private func deletionStamp(after stamp: Date?, now: Date = Date()) -> Date {
        max(now, stamp.map(RepsJSON.nextStamp) ?? now)
    }

    private func stampSharedPrefs(since old: DevicePrefs, now: Date = Date()) {
        var changed = false
        if prefs.dailyGoalMinutes != old.dailyGoalMinutes {
            syncState.goalUpdatedAt = deletionStamp(after: syncState.goalUpdatedAt, now: now)
            changed = true
        }
        for (id, bpm) in prefs.tempos where old.tempos[id] != bpm {
            syncState.tempoUpdatedAt[id] = deletionStamp(after: syncState.tempoUpdatedAt[id], now: now)
            changed = true
        }
        guard changed else { return }
        persistSyncState()
        onSyncableChange?()
    }

    private func persistSyncState() { write(syncState, to: Self.syncStateFile) }

    // MARK: Seeding

    private func install(_ seeds: [Song]) {
        let previous = prefs.installedCatalogVersion
        var latest = previous
        let priorCount = songs.count
        songs.removeAll(where: StarterCatalog.isRetiredOriginal)
        var changed = songs.count != priorCount
        for (index, seed) in seeds.enumerated() {
            let version = seed.catalogVersion ?? 1
            latest = max(latest, version)
            if version <= previous {
                if seed.arrangementRevision != nil, let i = songs.firstIndex(where: { $0.id == seed.id }) {
                    let revised = StarterCatalog.reviseArrangement(songs[i])
                    if revised != songs[i] { songs[i] = revised; changed = true }
                }
                continue
            }
            guard !songs.contains(where: { $0.id == seed.id }) else { continue }
            var song = seed
            song.libraryOrder = Double(index)
            songs.append(song)
            changed = true
        }
        if changed { persistSongs() }
        if latest != previous {
            prefs.installedCatalogVersion = latest
            write(prefs, to: "prefs.json")
        }
    }

    // MARK: Files

    private func sortAll() {
        // Ties break on id so two synced devices list the same records in the same order.
        songs.sort { ($0.libraryOrder, $0.id) < ($1.libraryOrder, $1.id) }
        sessions.sort { ($0.endedAt, $0.id) > ($1.endedAt, $1.id) }
    }

    private func persistSongs() { write(songs, to: "songs.json") }
    private func persistSessions() { write(sessions, to: "sessions.json") }

    private func pdfURL(forSongID id: String) -> URL? {
        pdfDirectory.map { Self.pdfFile(forSongID: id, in: $0) }
    }

    private func writePDF(_ data: Data, for id: String) -> Bool {
        guard let url = pdfURL(forSongID: id) else { return directory == nil }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            saveError = "Could not save this PDF."
            return false
        }
    }

    private func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let url = directory?.appendingPathComponent(name), let data = try? Data(contentsOf: url) else { return nil }
        return try? RepsJSON.decoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to name: String) {
        guard let url = directory?.appendingPathComponent(name) else { return }
        do {
            try RepsJSON.encoder().encode(value).write(to: url, options: .atomic)
        } catch {
            saveError = "The library could not be saved."
        }
    }
}
