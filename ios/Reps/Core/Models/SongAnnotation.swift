import Foundation

/// Keep the other notes and songs readable if an older backup contains a malformed entry.
struct DecodedAnnotation: Decodable {
    let value: SongAnnotation?
    init(from decoder: Decoder) { value = try? SongAnnotation(from: decoder) }
}

/// Bar numbers start at one within the section. A nil bar attaches the note to the entire section.
struct SongAnnotation: Codable, Identifiable, Hashable, Sendable {
    var id = UUID().uuidString.lowercased()
    var sectionName: String
    var sectionIndex: Int
    var bar: Int?
    var text: String

    func resolvedSection(in song: Song) -> Int? {
        if song.kind == .pdf && song.sections.isEmpty { return sectionName == "PDF" ? 0 : nil }
        if song.sections[safe: sectionIndex]?.name == sectionName { return sectionIndex }
        // Keep the nearest identically named section when sections were inserted or reordered.
        let origin = max(0, sectionIndex)
        return song.sections.indices.filter { song.sections[$0].name == sectionName }
            .min { abs($0 - origin) < abs($1 - origin) }
    }

    var location: String { bar.map { sectionName + " · Bar " + String($0) } ?? sectionName }
}

extension Song {
    var annotationSections: [String] {
        kind == .pdf && sections.isEmpty ? ["PDF"] : sections.map(\.name)
    }

    mutating func upsertAnnotation(_ note: SongAnnotation) {
        var entries = annotations ?? []
        if let i = entries.firstIndex(where: { $0.id == note.id }) { entries[i] = note }
        else { entries.append(note) }
        annotations = entries
    }

    mutating func removeAnnotation(id: String) {
        annotations?.removeAll { $0.id == id }
        if annotations?.isEmpty == true { annotations = nil }
    }
}
