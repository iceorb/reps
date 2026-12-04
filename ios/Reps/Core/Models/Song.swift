import Foundation

/// A named part of a song; `text` is raw TXT / ASCII tab, parsed on demand by `TabReader`.
struct TabSection: Codable, Hashable, Sendable {
    var name: String
    var text: String
    var recordingCue: SectionRecordingCue?
}

/// PencilKit stroke data and the size of the staff body when its first mark was made.
struct StaffDrawing: Codable, Hashable, Sendable {
    var data: Data
    var width: Double
    var height: Double
}

enum SongKind: String, Codable, Sendable {
    case text
    case pdf
}

/// A library song. Coding keys match the web app's IndexedDB records and backup files.
struct Song: Codable, Identifiable, Hashable, Sendable {
    static let defaultTuning = "Standard"
    static let defaultBPM = 90
    static let defaultMeter = "4/4"
    static let bpmRange = 30...300
    static let capoRange = 0...18
    static let meters = ["2/4", "3/4", "4/4", "6/8", "9/8", "12/8"]
    /// Songs pinned until the user sets `pinned` explicitly (web `pinned()` fallback).
    static let defaultPinnedIDs: Set<String> = ["ive-seen-it-olivia-dean"]

    var id: String
    var title: String
    var artist: String?
    var kind: SongKind
    var sections: [TabSection]
    var tuning: String
    var capo: Int
    var bpm: Int
    var meter: String
    var notes: String?
    var annotations: [SongAnnotation]?
    var staffInk: [String: StaffDrawing]?
    var difficulty: String?
    var playingStyle: String?
    var pinned: Bool?
    var libraryOrder: Double
    var lastSection: Int?
    var fileName: String?
    /// A PDF's text layer or on-device recognition, pages separated by a form feed. For search
    /// only; the PDF itself is the tab.
    var recognizedText: String?
    var catalogVersion: Int?
    var arrangementRevision: Int?
    var createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, sections, tuning, capo, bpm, meter, notes, annotations, staffInk, difficulty, playingStyle, pinned, libraryOrder
        case lastSection, fileName, recognizedText, catalogVersion, arrangementRevision, createdAt, updatedAt
        case kind = "type"
    }

    init(id: String, title: String, artist: String? = nil, kind: SongKind = .text, sections: [TabSection],
         tuning: String = Song.defaultTuning, capo: Int = 0, bpm: Int = Song.defaultBPM, meter: String = Song.defaultMeter,
         notes: String? = nil, pinned: Bool? = nil, libraryOrder: Double = 0, lastSection: Int? = nil,
         fileName: String? = nil, recognizedText: String? = nil, catalogVersion: Int? = nil, arrangementRevision: Int? = nil,
         createdAt: Date? = nil, updatedAt: Date? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.kind = kind; self.sections = sections
        self.tuning = tuning; self.capo = capo; self.bpm = bpm; self.meter = meter; self.notes = notes
        self.pinned = pinned; self.libraryOrder = libraryOrder; self.lastSection = lastSection
        self.fileName = fileName; self.recognizedText = recognizedText
        self.catalogVersion = catalogVersion; self.arrangementRevision = arrangementRevision
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        kind = try c.decode(SongKind.self, forKey: .kind)
        sections = try c.decode([TabSection].self, forKey: .sections)
        tuning = (try? c.decodeIfPresent(String.self, forKey: .tuning)) ?? Song.defaultTuning
        capo = c.decodeLenientInt(forKey: .capo) ?? 0
        bpm = c.decodeLenientInt(forKey: .bpm) ?? Song.defaultBPM
        meter = (try? c.decodeIfPresent(String.self, forKey: .meter)) ?? Song.defaultMeter
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        annotations = (try? c.decode([DecodedAnnotation].self, forKey: .annotations))?.compactMap(\.value)
        staffInk = try? c.decodeIfPresent([String: StaffDrawing].self, forKey: .staffInk)
        difficulty = try? c.decodeIfPresent(String.self, forKey: .difficulty)
        playingStyle = try? c.decodeIfPresent(String.self, forKey: .playingStyle)
        pinned = try? c.decodeIfPresent(Bool.self, forKey: .pinned)
        libraryOrder = c.decodeLenientDouble(forKey: .libraryOrder) ?? Date().timeIntervalSince1970 * 1000
        lastSection = c.decodeLenientInt(forKey: .lastSection)
        fileName = try? c.decodeIfPresent(String.self, forKey: .fileName)
        recognizedText = try? c.decodeIfPresent(String.self, forKey: .recognizedText)
        catalogVersion = c.decodeLenientInt(forKey: .catalogVersion)
        arrangementRevision = c.decodeLenientInt(forKey: .arrangementRevision)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    /// Section titles survive reordering. The occurrence distinguishes repeated section names.
    func inkKey(section: Int, firstBar: Int) -> String {
        let name = sections[section].name
        let occurrence = sections.prefix(section).filter { $0.name == name }.count
        return "\(occurrence)/\(firstBar)/\(name)"
    }

    mutating func setStaffInk(_ drawing: StaffDrawing?, for key: String) {
        if let drawing {
            if staffInk == nil { staffInk = [:] }
            staffInk?[key] = drawing
        } else {
            staffInk?.removeValue(forKey: key)
            if staffInk?.isEmpty == true { staffInk = nil }
        }
    }

    var isPinned: Bool { pinned ?? Song.defaultPinnedIDs.contains(id) }
    /// Key into `Artwork.catalog` and the `cover-<key>` asset.
    var artworkKey: String { id }
    var artwork: Artwork? { Artwork.catalog[artworkKey] }
    /// The known recording on Spotify, or a Spotify search for the title and artist.
    var spotifyURL: URL? { DailyDrill.isCourse(id) ? nil : artwork?.url ?? Artwork.spotifySearch(title: title, artist: artist) }
    var artistLine: String { (artist?.isEmpty == false ? artist : nil) ?? "Personal tab" }
    var currentSectionIndex: Int { max(0, min(sections.count - 1, lastSection ?? 0)) }
    var isStandardTuning: Bool { Fingerings.isStandardTuning(tuning) }

    /// The song with sync metadata stripped, used to compare content (web `isUntouchedStarter`).
    var content: Song {
        var copy = self
        copy.libraryOrder = 0
        copy.updatedAt = nil
        return copy
    }
}

/// The pseudo-song practice is logged against when nothing is on the stand (web `freePractice`).
enum FreePractice {
    static let id = "general-practice"
    static let title = "Free practice"
    static let bpm = 90
    static let meter = "4/4"
    static let customExercisePrefix = "exercise:"
}
