import Foundation

/// The conflict versions iCloud keeps when two devices saved the same file.
protocol SyncConflictSource: Sendable {
    /// Contents of every unresolved conflict version, or nil while one is not on this device yet.
    func versions(of url: URL) -> [Data]?
    /// Called once the versions' records are merged into the file.
    func resolve(_ url: URL)
}

struct FileVersionConflicts: SyncConflictSource {
    func versions(of url: URL) -> [Data]? {
        var contents: [Data] = []
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
            guard version.hasLocalContents, let data = try? Data(contentsOf: version.url) else { return nil }
            contents.append(data)
        }
        return contents
    }

    func resolve(_ url: URL) {
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}

/// A file found in the folder.
struct SyncEntry: Equatable, Sendable {
    /// Path relative to the folder root.
    var path: String
    var url: URL
    /// On this device and current; false while iCloud still has to download it.
    var isReady = true
    var isUploaded = true
    var modified: Date?
    var size = 0

    var name: String { (path as NSString).lastPathComponent }
    var fileExtension: String { (path as NSString).pathExtension.lowercased() }
}

/// What one read of the folder found.
struct SyncScan: Sendable {
    /// Every record in the folder, merged across files and conflict versions.
    var library = SyncLibrary()
    /// The decoded record files, by path, and their bytes as read.
    var files: [String: SyncFile] = [:]
    var raw: [String: Data] = [:]
    /// Files that exist but could not be read (still downloading, or damaged). Never overwritten.
    var blocked: Set<String> = []
    /// Files whose conflict versions were merged, and iCloud duplicates whose records were.
    var conflicted: [String] = []
    var duplicates: [String] = []
    var needsManifest = false
    var issues: [String] = []
    var pendingDownloads = 0
    var pendingUploads = 0
    /// PDFs by song tag, and everything in the inbox.
    var pdfs: [String: SyncEntry] = [:]
    var inbox: [SyncEntry] = []

    var isComplete: Bool { blocked.isEmpty }
}

enum SyncError: LocalizedError, Equatable {
    case newerSchema(Int)
    case unreadableManifest
    case waitingForDownload
    case unavailable(SyncUnavailable)

    var errorDescription: String? {
        switch self {
        case .newerSchema: "This library was written by a newer version of Reps. Update Reps on this device to sync."
        case .unreadableManifest: "The sync folder's reps-library.json could not be read."
        case .waitingForDownload: "Waiting for iCloud to download the library."
        case .unavailable(let reason): reason.message
        }
    }
}

/// A tab waiting in the inbox.
struct InboxTab: Sendable {
    var id: String
    var path: String
    var data: Data
    var key: String
}

/// Reads and writes the synced folder. It only knows a directory URL: the iCloud container, a
/// folder the user picked and a test's temp directory all look the same. Every call blocks on
/// coordinated file access, so run it off the main thread.
final class SyncFolder: @unchecked Sendable {
    static let maxInboxText = 2_000_000
    static let maxInboxPDF = 200_000_000
    static let maxInboxDepth = 4

    /// True when the folder lives in iCloud, so a written file still has to upload.
    var isUbiquitous: Bool { files.isUbiquitousItem(at: root) }

    let root: URL
    private let conflicts: SyncConflictSource
    private weak var presenter: NSFilePresenter?
    private let files = FileManager()
    /// Last decoded content of each file, with the bytes it came from. Touched only on the sync queue.
    private var decoded: [String: (data: Data, file: SyncFile)] = [:]

    init(root: URL, presenter: NSFilePresenter? = nil, conflicts: SyncConflictSource = FileVersionConflicts()) {
        self.root = root
        self.presenter = presenter
        self.conflicts = conflicts
    }

    // MARK: Read

    /// Reads every record file that is on this device and asks iCloud for the ones that are not.
    func scan() throws -> SyncScan {
        var scan = SyncScan()
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try checkManifest(&scan)
        for directory in SyncLayout.directories {
            try files.createDirectory(at: root.appendingPathComponent(directory, isDirectory: true), withIntermediateDirectories: true)
        }
        let names = (try? files.contentsOfDirectory(atPath: root.path)) ?? []
        for directory in SyncLayout.recordDirectories {
            for actual in [directory] + names.filter({ SyncLayout.isDuplicate($0, of: directory) }).sorted() {
                for entry in list(actual) where entry.fileExtension == "json" { read(entry, in: directory, into: &scan) }
            }
        }
        for actual in [SyncLayout.pdfs] + names.filter({ SyncLayout.isDuplicate($0, of: SyncLayout.pdfs) }).sorted() {
            for entry in list(actual) {
                if !entry.isUploaded { scan.pendingUploads += 1 }
                if let tag = SyncLayout.pdfTag(inFileName: entry.name), scan.pdfs[tag] == nil { scan.pdfs[tag] = entry }
            }
        }
        scan.inbox = list(SyncLayout.inbox, recursive: true)
        return scan
    }

    private func checkManifest(_ scan: inout SyncScan) throws {
        guard let entry = list("").first(where: { $0.path == SyncLayout.manifest }) else {
            scan.needsManifest = true
            return
        }
        guard entry.isReady else {
            download(entry)
            throw SyncError.waitingForDownload
        }
        guard let data = try? contents(of: entry.url), let manifest = try? SyncCodec.decode(SyncManifest.self, from: data),
              manifest.format == SyncLayout.format else { throw SyncError.unreadableManifest }
        if manifest.schema > SyncLayout.schema { throw SyncError.newerSchema(manifest.schema) }
    }

    /// `directory` is the record directory the file belongs to, which differs from where it sits
    /// when iCloud duplicated the folder itself (`Songs 2`).
    private func read(_ entry: SyncEntry, in directory: String, into scan: inout SyncScan) {
        let path = "\(directory)/\(entry.name)"
        if !entry.isUploaded { scan.pendingUploads += 1 }
        guard entry.isReady else {
            download(entry)
            scan.blocked.insert(entry.path)
            scan.pendingDownloads += 1
            return
        }
        guard let data = try? contents(of: entry.url), let file = decode(data, at: path, cachedAs: entry.path) else {
            scan.blocked.insert(entry.path)
            scan.issues.append("\(entry.path) could not be read and was left as it is.")
            return
        }
        SyncLayout.absorb(file, into: &scan.library)
        scan.files[entry.path] = file
        scan.raw[entry.path] = data
        if entry.path != path || SyncLayout.isDuplicate(path, of: file.canonicalPath) { scan.duplicates.append(entry.path) }

        guard let versions = conflicts.versions(of: entry.url) else {
            scan.pendingDownloads += 1
            return
        }
        guard !versions.isEmpty else { return }
        // A version that will not decode is kept unresolved rather than thrown away.
        let merged = versions.allSatisfy { SyncLayout.read($0, at: path, into: &scan.library) != nil }
        if merged { scan.conflicted.append(entry.path) } else { scan.issues.append("A conflicting copy of \(entry.path) could not be read.") }
    }

    /// Decoding is most of a pass, and most files are the same bytes as last time.
    private func decode(_ data: Data, at path: String, cachedAs key: String) -> SyncFile? {
        if let known = decoded[key], known.data == data { return known.file }
        let file = SyncLayout.decode(data, at: path)
        decoded[key] = file.map { (data, $0) }
        return file
    }

    // MARK: Write

    /// Writes each record file whose content differs from what `scan` read, then settles the
    /// conflicts and duplicates the scan merged. Returns the number of files changed and whether
    /// any file moved under the pass (another pass is needed).
    func write(_ library: SyncLibrary, over scan: SyncScan) -> (written: Int, stale: Bool, failures: [String]) {
        var written = 0, stale = false, failures: [String] = []
        var wanted = SyncLayout.files(for: library)
        // A month every session has left keeps an empty file; nothing in the folder is deleted for being empty.
        for (path, file) in scan.files where wanted[path] == nil {
            if case .month(let old) = file, path == file.canonicalPath {
                var empty = SessionMonthFile()
                empty.month = old.month
                wanted[path] = .month(empty)
            }
        }
        func put(_ data: Data?, at path: String, expecting: Data?) {
            guard let data else { return failures.append("\(path) could not be encoded.") }
            do {
                if try replace(root.appendingPathComponent(path), with: data, expecting: expecting) { written += 1 } else { stale = true }
            } catch {
                failures.append("\(path) could not be saved: \(error.localizedDescription)")
            }
        }
        if scan.needsManifest { put(try? SyncCodec.encode(SyncManifest()), at: SyncLayout.manifest, expecting: nil) }
        for (path, file) in wanted.sorted(by: { $0.key < $1.key }) where !scan.blocked.contains(path) && scan.files[path] != file {
            put(try? file.encoded(), at: path, expecting: scan.raw[path])
        }
        guard failures.isEmpty, !stale else { return (written, stale, failures) }

        for path in scan.conflicted { conflicts.resolve(root.appendingPathComponent(path)) }
        // Their records now live in the canonical files, so the duplicates iCloud made can go.
        if scan.isComplete {
            for path in scan.duplicates {
                let url = root.appendingPathComponent(path)
                try? remove(url)
                let folder = url.deletingLastPathComponent()
                if path.split(separator: "/").first.map({ !SyncLayout.recordDirectories.contains(String($0)) }) == true,
                   (try? files.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
                    try? remove(folder)
                }
            }
        }
        return (written, stale, failures)
    }

    // MARK: PDFs

    struct PDFOutcome: Sendable {
        var arrived = 0
        var uploaded = 0
        var pendingDownloads = 0
        var failures: [String] = []
    }

    /// Copies PDFs both ways: up when the folder has none for a song, down when this device has
    /// none, and removes the folder's copy of a deleted song.
    func syncPDFs(for library: SyncLibrary, scan: SyncScan, localDirectory: URL) -> PDFOutcome {
        var outcome = PDFOutcome()
        var inboxPDFs: [String: SyncEntry] = [:]
        for entry in scan.inbox where entry.fileExtension == "pdf" { inboxPDFs[SyncLayout.inboxSongID(path: entry.path)] = entry }
        let liveTags = Set(library.songs.compactMap { $0.value.value?.kind == .pdf ? SyncLayout.pdfTag(songID: $0.key) : nil })

        for (id, record) in library.songs {
            let tag = SyncLayout.pdfTag(songID: id)
            guard case .live(let song) = record else {
                if let stale = scan.pdfs[tag], !liveTags.contains(tag) { try? remove(stale.url) }
                continue
            }
            guard song.kind == .pdf else { continue }
            let local = LibraryStore.pdfFile(forSongID: id, in: localDirectory)
            let remote = scan.pdfs[tag] ?? inboxPDFs[id]
            do {
                if files.fileExists(atPath: local.path) {
                    if remote == nil, try upload(local, to: root.appendingPathComponent(SyncLayout.pdfs).appendingPathComponent(SyncLayout.pdfName(for: song))) {
                        outcome.uploaded += 1
                    }
                } else if let remote {
                    guard remote.isReady else {
                        download(remote)
                        outcome.pendingDownloads += 1
                        continue
                    }
                    let data = try contents(of: remote.url)
                    guard data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else { continue }
                    try files.createDirectory(at: localDirectory, withIntermediateDirectories: true)
                    try data.write(to: local, options: .atomic)
                    outcome.arrived += 1
                }
            } catch {
                outcome.failures.append("The PDF for \(song.title) could not be copied: \(error.localizedDescription)")
            }
        }
        return outcome
    }

    // MARK: Inbox

    /// Inbox files that are not songs yet. `known` says whether an id is already in the library
    /// (or was deleted from it); `rejected` holds the keys of files that failed to import.
    func inboxTabs(in scan: SyncScan, known: Set<String>, rejected: Set<String>) -> (tabs: [InboxTab], pending: Int) {
        var tabs: [InboxTab] = [], pending = 0
        for entry in scan.inbox where TabImport.extensions.contains(entry.fileExtension) {
            let id = SyncLayout.inboxSongID(path: entry.path)
            let key = "\(entry.path)|\(entry.size)|\(entry.modified?.timeIntervalSince1970 ?? 0)"
            guard !known.contains(id), !rejected.contains(key) else { continue }
            guard entry.isReady else {
                download(entry)
                pending += 1
                continue
            }
            guard entry.size > 0, entry.size <= (entry.fileExtension == "pdf" ? Self.maxInboxPDF : Self.maxInboxText),
                  let data = try? contents(of: entry.url) else { continue }
            tabs.append(InboxTab(id: id, path: entry.path, data: data, key: key))
        }
        return (tabs, pending)
    }

    // MARK: Files

    private func coordinator() -> NSFileCoordinator { NSFileCoordinator(filePresenter: presenter) }

    private func download(_ entry: SyncEntry) {
        try? files.startDownloadingUbiquitousItem(at: entry.url)
    }

    /// Files in a directory of the folder, by path. Listing never waits for a download.
    private func list(_ directory: String, recursive: Bool = false, depth: Int = 0) -> [SyncEntry] {
        let base = directory.isEmpty ? root : root.appendingPathComponent(directory, isDirectory: true)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey,
                                      .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsUploadedKey]
        var entries: [SyncEntry] = []
        var folders: [String] = []
        var failure: NSError?
        coordinator().coordinate(readingItemAt: base, options: [.withoutChanges, .immediatelyAvailableMetadataOnly], error: &failure) { base in
            for url in (try? files.contentsOfDirectory(at: base, includingPropertiesForKeys: keys, options: [])) ?? [] {
                guard let listed = SyncLayout.listedName(url.lastPathComponent) else { continue }
                let path = directory.isEmpty ? listed.name : "\(directory)/\(listed.name)"
                let values = try? url.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true, values?.isPackage != true, !listed.isPlaceholder {
                    folders.append(path)
                    continue
                }
                guard listed.isPlaceholder || values?.isRegularFile == true else { continue }
                let status = values?.ubiquitousItemDownloadingStatus
                entries.append(SyncEntry(
                    path: path, url: base.appendingPathComponent(listed.name),
                    isReady: !listed.isPlaceholder && (status == nil || status == .current),
                    isUploaded: values?.ubiquitousItemIsUploaded ?? true,
                    modified: values?.contentModificationDate, size: values?.fileSize ?? 0))
            }
        }
        if recursive, depth < Self.maxInboxDepth {
            for folder in folders { entries += list(folder, recursive: true, depth: depth + 1) }
        }
        return entries.sorted { $0.path < $1.path }
    }

    private func contents(of url: URL) throws -> Data {
        var outcome: Result<Data, Error>?
        var failure: NSError?
        coordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { url in
            outcome = Result { try Data(contentsOf: url) }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileReadUnknown) }
        return try outcome.get()
    }

    /// Replaces a file, unless it changed since the scan read it: then another device's write
    /// arrived mid-pass and the next pass merges it instead of overwriting it.
    private func replace(_ url: URL, with data: Data, expecting: Data?) throws -> Bool {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var outcome: Result<Bool, Error>?
        var failure: NSError?
        coordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { url in
            outcome = Result {
                guard (try? Data(contentsOf: url)) == expecting else { return false }
                try data.write(to: url, options: .atomic)
                return true
            }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileWriteUnknown) }
        return try outcome.get()
    }

    /// Copies a file into the folder if nothing is there yet.
    private func upload(_ source: URL, to url: URL) throws -> Bool {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var outcome: Result<Bool, Error>?
        var failure: NSError?
        coordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { url in
            outcome = Result {
                guard !files.fileExists(atPath: url.path) else { return false }
                try files.copyItem(at: source, to: url)
                return true
            }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileWriteUnknown) }
        return try outcome.get()
    }

    private func remove(_ url: URL) throws {
        var thrown: Error?
        var failure: NSError?
        coordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &failure) { url in
            do { try files.removeItem(at: url) } catch { thrown = error }
        }
        if let error = failure ?? thrown { throw error }
    }
}
