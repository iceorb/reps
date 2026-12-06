import Foundation

/// Why sync has nowhere to go, in words for the settings screen.
enum SyncUnavailable: Equatable, Sendable {
    case notSignedIn
    case driveOff
    case entitlementMissing
    case folderMissing

    var message: String {
        switch self {
        case .notSignedIn: "This device is not signed in to iCloud, or iCloud Drive is off. Check Settings, or choose a folder."
        case .driveOff: "iCloud Drive is turned off for Reps. Turn it on in Settings under iCloud, or choose a folder."
        case .entitlementMissing: "This build of Reps was made without iCloud. Choose a folder to sync with instead."
        case .folderMissing: "The chosen folder can no longer be opened. Choose it again."
        }
    }
}

/// An opened sync location: the directory the library lives in, held open until closed.
struct SyncMount: Sendable {
    var root: URL
    /// True for the app's own iCloud container, which `NSMetadataQuery` can watch.
    var isContainer = false
    /// The security-scoped URL to release, for a picked folder.
    var scope: URL?
    /// A fresh bookmark when the stored one had gone stale.
    var renewedBookmark: Data?

    func close() { scope?.stopAccessingSecurityScopedResource() }
}

/// Somewhere the library can sync to. The engine only ever sees the directory it opens to.
protocol SyncLocation: Sendable {
    /// Resolves the directory. Can block on iCloud; call it off the main thread.
    func open() throws -> SyncMount
}

/// The app's iCloud container: `Documents`, which Files and Finder show as the "Reps" folder.
struct ICloudContainer: SyncLocation {
    func open() throws -> SyncMount {
        guard FileManager.default.ubiquityIdentityToken != nil else { throw SyncError.unavailable(.notSignedIn) }
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            // Use the actual container when iCloud grants access. Signed-binary inspection
            // is only a diagnostic if the system cannot resolve it.
            throw SyncError.unavailable(ICloudBuild.hasEntitlement == false ? .entitlementMissing : .driveOff)
        }
        return SyncMount(root: container.appendingPathComponent("Documents", isDirectory: true), isContainer: true)
    }
}

/// A folder the user picked in Files, kept as a security-scoped bookmark.
struct BookmarkedFolder: SyncLocation {
    static let folderName = "Reps"
    var bookmark: Data

    static func bookmark(for url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    func open() throws -> SyncMount {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            throw SyncError.unavailable(.folderMissing)
        }
        let scoped = url.startAccessingSecurityScopedResource()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw SyncError.unavailable(.folderMissing)
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return SyncMount(root: Self.libraryRoot(in: url, containing: names), scope: scoped ? url : nil,
                         renewedBookmark: stale ? try? Self.bookmark(for: url) : nil)
    }

    /// The picked folder itself when it already is a Reps library (or is named for one);
    /// otherwise a `Reps` folder inside it, so picking iCloud Drive's top level stays tidy.
    static func libraryRoot(in picked: URL, containing names: [String]) -> URL {
        let holdsLibrary = names.contains { SyncLayout.listedName($0)?.name == SyncLayout.manifest }
        if holdsLibrary || picked.lastPathComponent.caseInsensitiveCompare(folderName) == .orderedSame { return picked }
        return picked.appendingPathComponent(folderName, isDirectory: true)
    }
}

/// A plain directory: tests, and `-RepsSyncFolder <path>` in debug builds.
struct FixedFolder: SyncLocation {
    var url: URL
    func open() throws -> SyncMount { SyncMount(root: url) }
}

enum ICloudBuild {
    /// Whether this build was signed with the iCloud Documents entitlement; nil when it cannot be told.
    /// Signing writes the entitlements into the executable as text, on a device and in the simulator.
    static let hasEntitlement: Bool? = {
        guard let url = Bundle.main.executableURL, let binary = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        // Assembled at run time, so this file's own string is not what the search finds.
        let key = ["com.apple.developer", "ubiquity-container-identifiers"].joined(separator: ".")
        return binary.range(of: Data(key.utf8)) != nil
    }()
}
