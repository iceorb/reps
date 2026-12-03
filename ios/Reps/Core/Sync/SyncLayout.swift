import CryptoKit
import Foundation

/// The synced folder on disk. One small file per record, so two devices editing different
/// things never write the same file:
///
///     reps-library.json        format and schema version
///     Songs/<id>.json          one song, or its tombstone once deleted
///     Sessions/<yyyy-MM>.json  a month of practice sessions (UTC) and the sessions deleted that month
///     Settings/settings.json   daily goal and per-song tempos, each with its own timestamp
///     PDFs/<name> (<tag>).pdf  the user's PDFs under readable names
///     Tabs/                    inbox: .txt, .tab and .pdf files dropped here become songs
enum SyncLayout {
    /// Bump when a file changes shape. A folder with a higher number is never written to.
    static let schema = 1
    static let format = "reps-library"
    static let manifest = "reps-library.json"
    static let songs = "Songs"
    static let sessions = "Sessions"
    static let settingsDirectory = "Settings"
    static let settings = settingsDirectory + "/settings.json"
    static let pdfs = "PDFs"
    static let inbox = "Tabs"
    static let directories = [songs, sessions, settingsDirectory, pdfs, inbox]
    /// The directories that hold record files.
    static let recordDirectories = [songs, sessions, settingsDirectory]

    // MARK: Names

    static func songPath(id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return "\(songs)/\(id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id).json"
    }

    static func monthPath(_ month: String) -> String { "\(sessions)/\(month).json" }

    /// `2026-12`, in UTC so every device files a session under the same month.
    static func month(of date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    /// iCloud renames a file created on two devices at once to `name 2.json`, and a folder to `name 2`.
    static func isDuplicate(_ path: String, of canonical: String) -> Bool {
        let kind = (canonical as NSString).pathExtension
        let stem = (canonical as NSString).deletingPathExtension
        let ending = kind.isEmpty ? "" : "." + kind
        guard path != canonical, path.hasPrefix(stem + " "), path.hasSuffix(ending) else { return false }
        let number = path.dropFirst(stem.count + 1).dropLast(ending.count)
        return !number.isEmpty && number.allSatisfy(\.isNumber)
    }

    /// Ten hex characters that tie a PDF's file name to its song, whatever the rest of the name says.
    static func pdfTag(songID: String) -> String {
        SHA256.hash(data: Data(songID.utf8)).prefix(5).map { String(format: "%02x", $0) }.joined()
    }

    /// `Blackbird (3fa94c21d0).pdf`: the imported file's name, or the title, plus the song's tag.
    static func pdfName(for song: Song) -> String {
        let source = song.fileName.map { ($0 as NSString).deletingPathExtension } ?? song.title
        let illegal = CharacterSet(charactersIn: "/\\:?*\"<>|").union(.controlCharacters).union(.newlines)
        let words = source.components(separatedBy: illegal).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        let stem = String(words.drop(while: { $0 == "." }).prefix(80)).trimmingCharacters(in: .whitespaces)
        return "\(stem.isEmpty ? "Tab" : stem) (\(pdfTag(songID: song.id))).pdf"
    }

    /// The tag in a PDF file name, if it ends in one.
    static func pdfTag(inFileName name: String) -> String? {
        let stem = (name as NSString).deletingPathExtension
        guard (name as NSString).pathExtension.lowercased() == "pdf", stem.hasSuffix(")"), stem.count >= 12 else { return nil }
        let tail = stem.suffix(12)
        let tag = tail.dropFirst().dropLast()
        return tail.hasPrefix("(") && tag.allSatisfy(\.isHexDigit) ? String(tag).lowercased() : nil
    }

    /// The id of the song an inbox file becomes. Fixed by the file's path, so each device that
    /// sees the file creates the same record and a file is only ever imported once.
    static func inboxSongID(path: String) -> String {
        let key = path.precomposedStringWithCanonicalMapping.lowercased()
        return "inbox-" + SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// A file iCloud has not downloaded can be listed as `.name.icloud`.
    static func listedName(_ name: String) -> (name: String, isPlaceholder: Bool)? {
        if name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 { return (String(name.dropFirst().dropLast(7)), true) }
        return name.hasPrefix(".") ? nil : (name, false)
    }

    // MARK: Files

    /// Every record file the folder should hold for `library`, by path.
    static func files(for library: SyncLibrary) -> [String: SyncFile] {
        var files: [String: SyncFile] = [:]
        for (id, record) in library.songs { files[songPath(id: id)] = .song(SongFile(id: id, record: record)) }
        var months: [String: SessionMonthFile] = [:]
        for (id, record) in library.sessions {
            switch record {
            case .live(let session):
                months[month(of: session.endedAt), default: SessionMonthFile()].sessions.append(session)
            case .deleted(let date):
                months[month(of: date), default: SessionMonthFile()].deleted.append(.init(id: id, deletedAt: date))
            }
        }
        for (month, var file) in months {
            file.month = month
            files[monthPath(month)] = .month(file.sorted())
        }
        if !library.settings.isEmpty { files[settings] = .settings(library.settings) }
        return files
    }

    /// Decodes one record file; nil when the data is not a file of the kind its path says.
    static func decode(_ data: Data, at path: String) -> SyncFile? {
        if path.hasPrefix(songs + "/") {
            guard let file = try? SyncCodec.decode(SongFile.self, from: data), !file.id.isEmpty else { return nil }
            return .song(file)
        }
        if path.hasPrefix(sessions + "/") {
            return (try? SyncCodec.decode(SessionMonthFile.self, from: data)).map { .month($0.sorted()) }
        }
        return (try? SyncCodec.decode(SyncedSettings.self, from: data)).map { .settings($0) }
    }

    /// Merges a file's records into `library`, alongside what other files already gave.
    static func absorb(_ file: SyncFile, into library: inout SyncLibrary) {
        switch file {
        case .song(let file):
            for record in file.records { merge(record, id: file.id, into: &library.songs, with: SyncMerge.song) }
        case .month(let file):
            for session in file.sessions { merge(.live(session), id: session.id, into: &library.sessions, with: SyncMerge.session) }
            for entry in file.deleted { merge(.deleted(entry.deletedAt), id: entry.id, into: &library.sessions, with: SyncMerge.session) }
        case .settings(let file):
            library.settings = SyncMerge.settings(library.settings, file)
        }
    }

    @discardableResult
    static func read(_ data: Data, at path: String, into library: inout SyncLibrary) -> SyncFile? {
        guard let file = decode(data, at: path) else { return nil }
        absorb(file, into: &library)
        return file
    }

    private static func merge<Value>(_ record: SyncRecord<Value>, id: String, into records: inout [String: SyncRecord<Value>],
                                     with merge: (SyncRecord<Value>, SyncRecord<Value>) -> SyncRecord<Value>) {
        records[id] = records[id].map { merge($0, record) } ?? record
    }
}

/// The decoded content of a record file. Compared as values, not bytes, so a file another app
/// version wrote with different formatting is not rewritten back and forth.
enum SyncFile: Equatable, Sendable {
    case song(SongFile)
    case month(SessionMonthFile)
    case settings(SyncedSettings)

    func encoded() throws -> Data {
        switch self {
        case .song(let file): try SyncCodec.encode(file)
        case .month(let file): try SyncCodec.encode(file)
        case .settings(let file): try SyncCodec.encode(file)
        }
    }

    /// The path this content belongs at, when the file itself says.
    var canonicalPath: String {
        switch self {
        case .song(let file): SyncLayout.songPath(id: file.id)
        case .month(let file): SyncLayout.monthPath(file.month)
        case .settings: SyncLayout.settings
        }
    }
}

/// `Songs/<id>.json`: the song, or `deletedAt` once it has been deleted.
struct SongFile: Codable, Equatable, Sendable {
    var id: String
    var song: Song?
    var deletedAt: Date?

    init(id: String, record: SyncRecord<Song>) {
        self.id = id
        switch record {
        case .live(let song): self.song = song
        case .deleted(let date): deletedAt = date
        }
    }

    var records: [SyncRecord<Song>] {
        (song.map { [.live($0)] } ?? []) + (deletedAt.map { [.deleted($0)] } ?? [])
    }
}

/// `Sessions/<yyyy-MM>.json`.
struct SessionMonthFile: Codable, Equatable, Sendable {
    struct Deletion: Codable, Equatable, Sendable {
        var id: String
        var deletedAt: Date
    }

    var month = ""
    var sessions: [PracticeSession] = []
    var deleted: [Deletion] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = try c.decode(String.self, forKey: .month)
        sessions = try c.decode([PracticeSession].self, forKey: .sessions)
        deleted = try c.decodeIfPresent([Deletion].self, forKey: .deleted) ?? []
    }

    func sorted() -> SessionMonthFile {
        var copy = self
        copy.sessions.sort { ($0.endedAt, $0.id) < ($1.endedAt, $1.id) }
        copy.deleted.sort { $0.id < $1.id }
        return copy
    }
}

/// `reps-library.json`.
struct SyncManifest: Codable, Equatable, Sendable {
    var format = SyncLayout.format
    var schema = SyncLayout.schema
    var about = "Reps keeps this folder in sync between your devices. Drop .txt, .tab or .pdf files into Tabs to add them to your library."
}

enum SyncCodec {
    static func encode<T: Encodable>(_ value: T) throws -> Data { try RepsJSON.encoder(pretty: true).encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T { try RepsJSON.decoder().decode(type, from: data) }

    /// Compact bytes with sorted keys: the last, arbitrary but fixed, tie-break between two records.
    static func bytes<T: Encodable>(_ value: T) -> Data { (try? RepsJSON.encoder().encode(value)) ?? Data() }

    /// The value as another device reads it back from the folder. Stored dates keep milliseconds,
    /// so records are compared in that form.
    static func canonical<T: Codable>(_ value: T) -> T {
        (try? decode(T.self, from: bytes(value))) ?? value
    }

    static func canonical<Value: Codable & Equatable & Sendable>(_ record: SyncRecord<Value>) -> SyncRecord<Value> {
        switch record {
        case .live(let value): .live(canonical([value]).first ?? value)
        case .deleted(let date): .deleted(canonical([date]).first ?? date)
        }
    }

    /// `known` is an earlier library and its canonical form; records unchanged since are reused,
    /// which keeps a pass over a large, idle library cheap.
    static func canonical(_ library: SyncLibrary, reusing known: (raw: SyncLibrary, canonical: SyncLibrary)? = nil) -> SyncLibrary {
        SyncLibrary(songs: canonical(library.songs, reusing: known.map { ($0.raw.songs, $0.canonical.songs) }),
                    sessions: canonical(library.sessions, reusing: known.map { ($0.raw.sessions, $0.canonical.sessions) }),
                    settings: canonical(library.settings))
    }

    private static func canonical<Value: Codable & Equatable & Sendable>(
        _ records: [String: SyncRecord<Value>], reusing known: (raw: [String: SyncRecord<Value>], canonical: [String: SyncRecord<Value>])?
    ) -> [String: SyncRecord<Value>] {
        var result: [String: SyncRecord<Value>] = [:]
        var values: [String: Value] = [:], dates: [String: Date] = [:]
        for (id, record) in records {
            if let known, known.raw[id] == record, let same = known.canonical[id] {
                result[id] = same
                continue
            }
            switch record {
            case .live(let value): values[id] = value
            case .deleted(let date): dates[id] = date
            }
        }
        for (id, value) in canonical(values) { result[id] = .live(value) }
        for (id, date) in canonical(dates) { result[id] = .deleted(date) }
        return result
    }
}
