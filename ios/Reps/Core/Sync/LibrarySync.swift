import Foundation

/// What one sync pass did.
struct SyncReport: Equatable, Sendable {
    /// Local records replaced, added or deleted by what other devices wrote.
    var applied = 0
    /// Record files and PDFs written to the folder.
    var written = 0
    var imported = 0
    var pdfsArrived = 0
    var pendingDownloads = 0
    var pendingUploads = 0
    /// A file changed under the pass; run another.
    var isStale = false
    /// Files left alone because they could not be read, and writes that failed.
    var issues: [String] = []
    var failures: [String] = []

    var changedNothing: Bool { applied == 0 && written == 0 && imported == 0 && pdfsArrived == 0 }
}

/// Blocking file work runs here, one job at a time, never on the main thread.
enum SyncQueue {
    private static let queue = DispatchQueue(label: "com.iceorb.reps.sync")

    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }
}

/// Syncs one `LibraryStore` with one folder. A pass reads the folder, merges it with the
/// library, applies what changed here, then writes what the folder is missing. Running it
/// again with nothing new changes nothing.
@MainActor
final class LibrarySync {
    let store: LibraryStore
    let folder: SyncFolder
    /// Inbox files that would not import, so each is only tried once per launch.
    private var rejectedInbox: Set<String> = []
    /// The library as last read and its stored form, so unchanged records are not re-encoded each pass.
    private var known: (raw: SyncLibrary, canonical: SyncLibrary)?

    private var isStopped = false

    init(store: LibraryStore, folder: SyncFolder) {
        self.store = store
        self.folder = folder
    }

    /// Sync was turned off: a pass under way gives up before it changes the library or the folder again.
    func stop() { isStopped = true }

    private func checkStopped() throws {
        if isStopped { throw CancellationError() }
    }

    func pass() async throws -> SyncReport {
        let folder = folder
        var report = SyncReport()

        // Read the folder and work out what other devices changed.
        let local = store.syncLibrary()
        let known = known
        let (scan, changes, mine) = try await SyncQueue.run {
            let scan = try folder.scan()
            let mine = SyncCodec.canonical(local, reusing: known)
            return (scan, SyncMerge.changes(from: mine, to: SyncMerge.library(mine, scan.library)), mine)
        }
        try checkStopped()
        self.known = (local, mine)
        report.applied = store.applySync(changes)
        report.issues = scan.issues
        report.pendingDownloads = scan.pendingDownloads
        report.pendingUploads = scan.pendingUploads

        // Tabs dropped into the inbox become songs. Skipped while any record is still
        // downloading, since one of them may be the song (or the deletion) of an inbox file.
        if scan.isComplete {
            let songs = Set(store.syncLibrary().songs.keys)
            let rejected = rejectedInbox
            let inbox = try await SyncQueue.run { folder.inboxTabs(in: scan, known: songs, rejected: rejected) }
            try checkStopped()
            report.pendingDownloads += inbox.pending
            for tab in inbox.tabs {
                if importTab(tab) { report.imported += 1 } else { rejectedInbox.insert(tab.key) }
            }
        }

        // Write what the folder is missing. The library is read again so edits made while the
        // folder was being read go out in this pass.
        let current = store.syncLibrary()
        let pdfDirectory = store.pdfDirectory
        let reusable = self.known
        let (written, pdfs, stored) = try await SyncQueue.run {
            let stored = SyncCodec.canonical(current, reusing: reusable)
            let merged = SyncMerge.library(stored, scan.library)
            let written = folder.write(merged, over: scan)
            let pdfs = pdfDirectory.map { folder.syncPDFs(for: merged, scan: scan, localDirectory: $0) }
            return (written, pdfs, stored)
        }
        self.known = (current, stored)
        report.written = written.written + (pdfs?.uploaded ?? 0)
        report.isStale = written.stale
        report.failures = written.failures + (pdfs?.failures ?? [])
        report.pdfsArrived = pdfs?.arrived ?? 0
        report.pendingDownloads += pdfs?.pendingDownloads ?? 0
        if folder.isUbiquitous { report.pendingUploads += report.written }
        if report.pdfsArrived > 0 { store.pdfsDidChange() }
        return report
    }

    private func importTab(_ tab: InboxTab) -> Bool {
        let name = (tab.path as NSString).lastPathComponent
        guard let source = try? TabImport.load(data: tab.data, fileName: name) else { return false }
        let fileTitle = TabImport.title(fromFileName: name)
        let naming = IngestText.split(heading: fileTitle)
        let title = naming.title ?? fileTitle
        switch source {
        case .text(let text, _):
            return store.importTab(id: tab.id, title: title, artist: naming.artist, text: text, pdf: nil, fileName: name) != nil
        case .pdf(let data, _):
            return store.importTab(id: tab.id, title: title, artist: naming.artist, text: nil, pdf: data, fileName: name) != nil
        }
    }
}
