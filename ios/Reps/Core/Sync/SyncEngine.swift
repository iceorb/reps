import Foundation
import UIKit

/// Keeps the library in step with a folder in iCloud Drive. Devices without a saved preference use iCloud.
/// An explicit opt-out or a previously chosen folder is preserved.
///
/// A pass runs at launch, when the app comes forward, a moment after a local change, and when
/// the folder changes. Launch never waits for it.
@MainActor
@Observable
final class SyncEngine {
    enum Status: Equatable {
        case off
        /// On, but there is nowhere to sync to.
        case unavailable(SyncUnavailable)
        case syncing
        case upToDate
        case error(String)
    }

    private(set) var status: Status = .off
    private(set) var lastSynced: Date?
    /// Files still on their way to or from iCloud.
    private(set) var pendingUploads = 0
    private(set) var pendingDownloads = 0
    /// Files in the folder that could not be read and were left alone.
    private(set) var issues: [String] = []
    /// The picked folder's name; nil when syncing to the app's own iCloud Drive folder.
    private(set) var folderName: String?
    private(set) var isEnabled = false

    var historyStatusText: String {
        let destination = folderName ?? "iCloud Drive"
        switch status {
        case .off: return "Saved on this device"
        case .unavailable, .error: return "Sync needs attention"
        case .syncing: return "Syncing with \(destination)"
        case .upToDate:
            if !issues.isEmpty { return "Some files need attention" }
            return pendingDownloads + pendingUploads == 0 ? "Synced to \(destination)" : "Transferring with \(destination)"
        }
    }

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fixedLocation: SyncLocation?
    @ObservationIgnored private var mount: SyncMount?
    @ObservationIgnored private var sync: LibrarySync?
    @ObservationIgnored private var folderWatcher: FolderWatcher?
    @ObservationIgnored private var cloudWatcher: CloudWatcher?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var scheduledAt: ContinuousClock.Instant?
    @ObservationIgnored private var isPassing = false
    @ObservationIgnored private var wantsPass = false
    /// Passes woken by the folder itself run without flipping the status to "syncing".
    @ObservationIgnored private var showsActivity = true
    @ObservationIgnored private var hasLocalChanges = false
    @ObservationIgnored private var waits = 0
    /// Bumped whenever the location changes, so a pass for the old one cannot report.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    private enum Key {
        static let enabled = "reps.sync.enabled"
        static let bookmark = "reps.sync.folderBookmark"
        static let folderName = "reps.sync.folderName"
        static let lastSynced = "reps.sync.lastSynced"
    }

    private enum Delay {
        static let localChange = 2.0
        static let remoteChange = 1.0
        static let foreground = 0.3
        static let stale = 1.0
        static let failure = 30.0
        static func download(_ waits: Int) -> Double { min(60, 3 * Double(max(1, waits))) }
    }

    /// `location` pins the folder (tests, debug launches); otherwise it is the iCloud container
    /// or the folder the user picked.
    init(store: LibraryStore, defaults: UserDefaults = .standard, location: SyncLocation? = nil) {
        self.store = store
        self.defaults = defaults
        var location = location
        var enabled = defaults.object(forKey: Key.enabled) as? Bool ?? true
        #if DEBUG
        // `simctl launch <device> com.iceorb.reps -RepsSyncFolder <path>` syncs with a plain directory.
        if location == nil, let path = defaults.string(forKey: "RepsSyncFolder") {
            location = FixedFolder(url: URL(fileURLWithPath: path, isDirectory: true))
            enabled = true
        }
        #endif
        fixedLocation = location
        isEnabled = enabled
        folderName = defaults.string(forKey: Key.folderName)
        lastSynced = defaults.object(forKey: Key.lastSynced) as? Date
    }

    /// Call once at launch. Returns at once; the first pass runs in the background.
    func start() {
        store.onSyncableChange = { [weak self] in self?.localChanged() }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameForward() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wentBack() }
        })
        observers.append(center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconnect() }
        })
        if isEnabled { connect() }
    }

    // MARK: Controls

    /// Turning sync on merges this device's library with the folder. Turning it off leaves both as they are.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Key.enabled)
        if enabled { connect() } else { disconnect() }
    }

    func syncNow() {
        guard isEnabled else { return }
        if sync == nil { connect() } else { schedule(after: 0) }
    }

    /// Syncs with a folder picked in Files instead of the app's iCloud folder.
    func chooseFolder(_ url: URL) throws {
        defaults.set(try BookmarkedFolder.bookmark(for: url), forKey: Key.bookmark)
        defaults.set(url.lastPathComponent, forKey: Key.folderName)
        folderName = url.lastPathComponent
        if isEnabled { reconnect() } else { setEnabled(true) }
    }

    /// Goes back to the app's own iCloud Drive folder.
    func useICloudFolder() {
        defaults.removeObject(forKey: Key.bookmark)
        defaults.removeObject(forKey: Key.folderName)
        folderName = nil
        if isEnabled { reconnect() }
    }

    // MARK: Connection

    private var location: SyncLocation {
        if let fixedLocation { return fixedLocation }
        if let bookmark = defaults.data(forKey: Key.bookmark) { return BookmarkedFolder(bookmark: bookmark) }
        return ICloudContainer()
    }

    private func reconnect() {
        guard isEnabled else { return }
        disconnect()
        connect()
    }

    private func connect() {
        generation += 1
        let generation = generation
        let location = location
        status = .syncing
        Task { [weak self] in
            let opened: Result<SyncMount, Error>
            do { opened = .success(try await SyncQueue.run { try location.open() }) } catch { opened = .failure(error) }
            guard let self else { return }
            do {
                let mount = try opened.get()
                guard generation == self.generation, isEnabled else { return mount.close() }
                if let renewed = mount.renewedBookmark { defaults.set(renewed, forKey: Key.bookmark) }
                let watcher = FolderWatcher(url: mount.root) { [weak self] in
                    Task { @MainActor in self?.schedule(after: Delay.remoteChange, quietly: true) }
                }
                self.mount = mount
                sync = LibrarySync(store: store, folder: SyncFolder(root: mount.root, presenter: watcher))
                folderWatcher = watcher
                watcher.start()
                if mount.isContainer {
                    let cloud = CloudWatcher { [weak self] in self?.schedule(after: Delay.remoteChange, quietly: true) }
                    cloudWatcher = cloud
                    cloud.start()
                }
                schedule(after: 0)
            } catch {
                guard generation == self.generation else { return }
                fail(error)
            }
        }
    }

    private func disconnect() {
        generation += 1
        scheduled?.cancel()
        scheduled = nil
        scheduledAt = nil
        endBackgroundTask()
        folderWatcher?.stop()
        folderWatcher = nil
        cloudWatcher?.stop()
        cloudWatcher = nil
        sync?.stop()
        sync = nil
        mount?.close()
        mount = nil
        wantsPass = false
        pendingUploads = 0
        pendingDownloads = 0
        issues = []
        status = isEnabled ? .syncing : .off
    }

    // MARK: Triggers

    private func localChanged() {
        hasLocalChanges = true
        if sync != nil { schedule(after: Delay.localChange) }
    }

    private func cameForward() {
        guard isEnabled else { return }
        endBackgroundTask()
        folderWatcher?.start()
        if sync == nil { connect() } else { schedule(after: Delay.foreground) }
    }

    /// Pushes the last edits out before the app is suspended.
    private func wentBack() {
        folderWatcher?.stop()
        guard sync != nil, hasLocalChanges || isPassing else { return }
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
        }
        schedule(after: 0)
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Keep the earliest wake-up so edits and iCloud notifications cannot postpone a pass indefinitely.
    private func schedule(after delay: Double, quietly: Bool = false) {
        guard sync != nil else { return }
        if !quietly { showsActivity = true }
        let deadline = ContinuousClock.now.advanced(by: .seconds(delay))
        if let scheduledAt, scheduledAt <= deadline { return }
        scheduledAt = deadline
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self else { return }
            scheduledAt = nil
            scheduled = nil
            await pass()
        }
    }

    private func pass() async {
        guard let sync else { return }
        guard !isPassing else {
            wantsPass = true
            return
        }
        isPassing = true
        defer {
            isPassing = false
            endBackgroundTask()
        }
        let generation = generation
        repeat {
            wantsPass = false
            hasLocalChanges = false
            if showsActivity || status != .upToDate { status = .syncing }
            showsActivity = false
            do {
                let report = try await sync.pass()
                guard generation == self.generation else { break }
                finish(report)
            } catch {
                guard generation == self.generation else { break }
                fail(error)
            }
        } while wantsPass || (backgroundTask != .invalid && hasLocalChanges)
        // The location changed mid-pass; whatever asked for a pass meanwhile gets one on the new folder.
        if generation != self.generation, wantsPass { schedule(after: 0) }
    }

    private func finish(_ report: SyncReport) {
        pendingUploads = report.pendingUploads
        pendingDownloads = report.pendingDownloads
        issues = report.issues
        if let failure = report.failures.first {
            status = .error(failure)
            schedule(after: Delay.failure)
            return
        }
        let now = Date()
        lastSynced = now
        defaults.set(now, forKey: Key.lastSynced)
        status = .upToDate
        if report.isStale {
            schedule(after: Delay.stale, quietly: true)
        } else if report.pendingDownloads > 0 || report.pendingUploads > 0 {
            waits += 1
            schedule(after: Delay.download(waits), quietly: true)
        } else {
            waits = 0
        }
    }

    private func fail(_ error: Error) {
        switch error as? SyncError {
        case .unavailable(let reason):
            status = .unavailable(reason)
        case .waitingForDownload:
            pendingDownloads = max(1, pendingDownloads)
            waits += 1
            schedule(after: Delay.download(waits))
        default:
            status = .error((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            if (error as? SyncError) == nil { schedule(after: Delay.failure) }
        }
    }
}
