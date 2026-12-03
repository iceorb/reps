import Foundation

/// Watches the app's iCloud container. `NSMetadataQuery` reports files other devices add or
/// change, and upload and download progress, while the app is open.
@MainActor
final class CloudWatcher {
    private let query = NSMetadataQuery()
    private var observers: [NSObjectProtocol] = []

    init(onChange: @escaping @MainActor () -> Void) {
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { _ in
                MainActor.assumeIsolated { onChange() }
            })
        }
    }

    func start() {
        if !query.isStarted { query.start() }
        query.enableUpdates()
    }

    func stop() {
        query.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}

/// Watches the synced directory as a file presenter. Writes made through a coordinator created
/// with this presenter do not call back, so the engine does not wake itself up.
final class FolderWatcher: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private let onChange: @Sendable () -> Void
    private var isWatching = false

    init(url: URL, onChange: @escaping @Sendable () -> Void) {
        presentedItemURL = url
        self.onChange = onChange
    }

    /// Presenters are dropped in the background, where a pending callback would stall other writers.
    func start() {
        guard !isWatching else { return }
        isWatching = true
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() {
        guard isWatching else { return }
        isWatching = false
        NSFileCoordinator.removeFilePresenter(self)
    }

    func presentedItemDidChange() { onChange() }
    func presentedSubitemDidChange(at url: URL) { onChange() }
    func presentedSubitemDidAppear(at url: URL) { onChange() }
    func presentedItemDidGain(_ version: NSFileVersion) { onChange() }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { onChange() }
}
