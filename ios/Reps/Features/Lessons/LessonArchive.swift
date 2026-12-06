import CryptoKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

struct LessonHandout: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let fileName: String
    let added: Date
    let pages: Int
    let fingerprint: String
    let fromFolder: Bool
    let isPhoto: Bool
}

struct LessonFolder: Codable, Sendable {
    let name: String
    var bookmark: Data
    var files: [String: Stamp] = [:]

    struct Stamp: Codable, Equatable, Sendable {
        var date: Date?
        var size: Int?
    }
}

enum LessonError: LocalizedError {
    case unsupported, missingFolder, missingPage, conflictingInk

    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a PDF or a picture for your lesson notes."
        case .missingFolder: "The teacher folder could not be opened. Check Files or choose the folder again."
        case .missingPage: "This page could not be opened."
        case .conflictingInk: "This page was edited in another window. Reopen the lesson to see the saved ink."
        }
    }
}

/// Each handout is an atomic directory of its source, optional image conversion, metadata and ink.
/// A folder shared by a teacher is only read. A changed handout becomes a new copy so existing
/// ink never moves onto different music.
actor LessonArchive {
    nonisolated let root: URL
    private var loaded = false
    private var notes = [LessonHandout]()
    private var folder: LessonFolder?
    private var unreadableNotes = 0
    private var unreadableLink = false

    var loadWarning: String? {
        var warnings: [String] = []
        if unreadableNotes > 0 {
            warnings.append(unreadableNotes == 1 ? "One saved handout couldn’t be opened." : "\(unreadableNotes) saved handouts couldn’t be opened.")
        }
        if unreadableLink { warnings.append("Reconnect the teacher folder to receive new handouts.") }
        return warnings.isEmpty ? nil : warnings.joined(separator: " ")
    }

    init(root: URL = URL.applicationSupportDirectory.appending(path: "LessonNotes", directoryHint: .isDirectory)) {
        self.root = root
    }

    nonisolated func directory(_ note: LessonHandout) -> URL { root.appending(path: note.id.uuidString) }
    nonisolated func pdf(_ note: LessonHandout) -> URL { directory(note).appending(path: "pages.pdf") }
    nonisolated func original(_ note: LessonHandout) -> URL {
        note.isPhoto ? directory(note).appending(path: "source") : pdf(note)
    }
    nonisolated func ink(_ note: LessonHandout, page: Int) -> URL {
        directory(note).appending(path: "page-\(page).drawing")
    }

    func contents() throws -> ([LessonHandout], String?) {
        if !loaded {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let decoder = JSONDecoder()
            unreadableNotes = 0
            notes = try children.compactMap { child -> LessonHandout? in
                guard let id = UUID(uuidString: child.lastPathComponent) else { return nil }
                do {
                    let bytes = try Data(contentsOf: child.appending(path: "lesson.json"))
                    let note = try decoder.decode(LessonHandout.self, from: bytes)
                    guard note.id == id, note.pages > 0 else { unreadableNotes += 1; return nil }
                    return note
                } catch is DecodingError {
                    unreadableNotes += 1
                    return nil
                } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                    unreadableNotes += 1
                    return nil
                }
            }.sorted { $0.added > $1.added }
            let link = root.appending(path: "teacher.json")
            if FileManager.default.fileExists(atPath: link.path) {
                let bytes = try Data(contentsOf: link)
                do { folder = try decoder.decode(LessonFolder.self, from: bytes) }
                catch is DecodingError { unreadableLink = true }
            }
            loaded = true
        }
        return (notes, folder?.name)
    }

    @discardableResult
    func add(file url: URL) throws -> LessonHandout {
        try add(data: Self.read(url), name: url.lastPathComponent)
    }

    @discardableResult
    func add(data: Data, name: String, fromFolder: Bool = false) throws -> LessonHandout {
        _ = try contents()
        let signature = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let existing = notes.first { $0.fingerprint == signature }
        if let existing,
           (try? Data(contentsOf: original(existing), options: .mappedIfSafe)) == data,
           !existing.isPhoto || PDFDocument(url: pdf(existing))?.pageCount == existing.pages {
            return existing
        }
        let isPDF = data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
        let pdfData: Data
        if isPDF { pdfData = data }
        else if IngestPages.isImage(data) { pdfData = try IngestPages.pdf(from: IngestPages.images(from: data)) }
        else { throw LessonError.unsupported }
        guard let document = PDFDocument(data: pdfData) else { throw IngestError.damagedPDF }
        guard !document.isLocked || document.unlock(withPassword: "") else { throw IngestError.lockedPDF }
        guard document.pageCount > 0 else { throw IngestError.damagedPDF }

        if let existing {
            // Re-importing the same bytes restores a missing source under its original note ID.
            // The drawings depend on that ID and its page coordinates.
            try pdfData.write(to: pdf(existing), options: .atomic)
            if existing.isPhoto { try data.write(to: original(existing), options: .atomic) }
            return existing
        }

        let name = URL(fileURLWithPath: name).lastPathComponent
        let title = (name as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = LessonHandout(id: UUID(), title: title.isEmpty ? "Lesson" : title, fileName: name,
                                 added: Date(), pages: document.pageCount, fingerprint: signature,
                                 fromFolder: fromFolder, isPhoto: !isPDF)
        let staging = root.appending(path: ".import-\(note.id.uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        try pdfData.write(to: staging.appending(path: "pages.pdf"))
        if !isPDF { try data.write(to: staging.appending(path: "source")) }
        try JSONEncoder().encode(note).write(to: staging.appending(path: "lesson.json"))
        try fm.moveItem(at: staging, to: directory(note))
        notes.insert(note, at: 0)
        return note
    }

    func remove(_ note: LessonHandout) throws {
        _ = try contents()
        try FileManager.default.removeItem(at: directory(note))
        notes.removeAll { $0.id == note.id }
    }

    func link(_ url: URL) throws {
        _ = try contents()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil else { throw LessonError.missingFolder }
        let bookmark = try BookmarkedFolder.bookmark(for: url)
        let newFolder = LessonFolder(name: url.lastPathComponent, bookmark: bookmark)
        try persist(newFolder)
    }

    func unlink() throws {
        _ = try contents()
        if folder != nil { try FileManager.default.removeItem(at: root.appending(path: "teacher.json")) }
        folder = nil
    }

    private func persist(_ link: LessonFolder) throws {
        try JSONEncoder().encode(link).write(to: root.appending(path: "teacher.json"), options: .atomic)
        folder = link
        unreadableLink = false
    }

    /// Skip unchanged files, including handouts the student removed. Failed reads are retried.
    func refresh() throws -> [String] {
        _ = try contents()
        guard var link = folder else { return [] }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: link.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        else { throw LessonError.missingFolder }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentTypeKey, .contentModificationDateKey, .fileSizeKey, .isUbiquitousItemKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [])
        else { throw LessonError.missingFolder }
        if stale { link.bookmark = try BookmarkedFolder.bookmark(for: url) }
        var failed = [String]()
        for child in children.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            try Task.checkCancellation()
            guard let listed = SyncLayout.listedName(child.lastPathComponent) else { continue }
            let name = listed.name
            let source = listed.isPlaceholder ? url.appending(path: name) : child
            do {
                let values = try child.resourceValues(forKeys: keys)
                let kind = listed.isPlaceholder ? UTType(filenameExtension: source.pathExtension) : values.contentType ?? UTType(filenameExtension: source.pathExtension)
                guard listed.isPlaceholder || values.isRegularFile == true, values.isSymbolicLink != true,
                      let type = kind,
                      type.conforms(to: .pdf) || type.conforms(to: .image) else { continue }
                let stamp = LessonFolder.Stamp(date: values.contentModificationDate, size: values.fileSize)
                if !listed.isPlaceholder, stamp.date != nil, link.files[name] == stamp { continue }
                if listed.isPlaceholder || values.isUbiquitousItem == true {
                    try? FileManager.default.startDownloadingUbiquitousItem(at: source)
                }
                try add(data: Self.read(source), name: name, fromFolder: true)
                link.files[name] = stamp
            } catch { failed.append(name) }
        }
        try persist(link)
        return failed
    }

    private static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var result: Result<Data, Error>?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { source in
            result = Result { try Data(contentsOf: source) }
        }
        if let error { throw error }
        guard let result else { throw IngestError.unreadable }
        return try result.get()
    }
}
