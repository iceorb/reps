import SwiftUI
import UniformTypeIdentifiers

/// The iCloud sync card on the Profile tab: the switch, what sync is doing, and where it syncs to.
struct SyncSettingsSection: View {
    @Environment(SyncEngine.self) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choosingFolder = false
    @State private var folderError: String?
    /// Set by "Sync now", so only a sync the user asked for answers with a haptic.
    @State private var awaitingResult = false

    var body: some View {
        Card {
            SectionHeader(title: "iCloud sync", icon: .loop) {
                if sync.status == .syncing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.muted)
                        .transition(.opacity)
                        .accessibilityLabel("Syncing")
                }
            }
            Toggle(isOn: Binding(get: { sync.isEnabled }, set: toggle)) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Sync with iCloud Drive").repsText(.bodyStrong).foregroundStyle(Theme.ink)
                    Text("Merges practice sessions, songs and song notes across devices using the same iCloud Drive folder.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.muted)

            if sync.isEnabled {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(statusText)
                        .repsText(.callout)
                        .foregroundStyle(statusIsProblem ? Theme.danger : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .accessibilityAddTraits(.updatesFrequently)
                    ForEach(details, id: \.self) { line in
                        Text(line)
                            .repsText(.caption)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .transition(.opacity.combined(with: .offset(y: -Theme.Spacing.xs)))

                VStack(spacing: Theme.Spacing.s + 2) {
                    row("Sync now", .loop) {
                        awaitingResult = true
                        sync.syncNow()
                    }
                    .disabled(sync.status == .syncing)
                    row(sync.folderName == nil ? "Choose a folder instead…" : "Choose another folder…", .file) { choosingFolder = true }
                    if sync.folderName != nil {
                        row("Use the Reps folder in iCloud Drive", .harddrive) { sync.useICloudFolder() }
                    }
                }
                .transition(.opacity.combined(with: .offset(y: -Theme.Spacing.xs)))
            }
            if let folderError {
                Text(folderError)
                    .repsText(.callout)
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.reflow, value: sync.isEnabled)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.reflow, value: sync.status)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { outcome in
            guard case .success(let url) = outcome else { return }
            do {
                try sync.chooseFolder(url)
                folderError = nil
                Haptics.shared.toggle()
            } catch {
                folderError = "That folder could not be used. Choose another."
                Haptics.shared.error()
            }
        }
        .onChange(of: sync.status) { _, status in
            guard awaitingResult else { return }
            switch status {
            case .upToDate:
                awaitingResult = false
                if sync.issues.isEmpty { Haptics.shared.sessionLogged() } else { Haptics.shared.warning() }
            case .error, .unavailable:
                awaitingResult = false
                Haptics.shared.error()
            case .off: awaitingResult = false
            case .syncing: break
            }
        }
    }

    private func toggle(_ isOn: Bool) {
        Haptics.shared.toggle()
        folderError = nil
        sync.setEnabled(isOn)
    }

    // MARK: Status

    private var statusIsProblem: Bool {
        switch sync.status {
        case .unavailable, .error: true
        case .upToDate: !sync.issues.isEmpty
        case .off, .syncing: false
        }
    }

    private var statusText: String {
        switch sync.status {
        case .off: "Off"
        case .unavailable(let reason): reason.message
        case .syncing: sync.pendingDownloads > 0 ? "Waiting for iCloud…" : "Syncing…"
        case .upToDate where !sync.issues.isEmpty: "Some files need attention"
        case .upToDate: sync.pendingUploads + sync.pendingDownloads > 0 ? "Waiting for iCloud to finish transferring files." : "Up to date"
        case .error(let message): message
        }
    }

    private var details: [String] {
        var lines: [String] = []
        let moving = [count(sync.pendingUploads, "uploading"), count(sync.pendingDownloads, "downloading")].compactMap { $0 }
        if !moving.isEmpty { lines.append(moving.joined(separator: " · ")) }
        if let date = sync.lastSynced {
            lines.append("Last synced \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
        }
        lines.append(sync.folderName.map { "Folder: \($0)" } ?? "Folder: Reps, in iCloud Drive")
        if !sync.issues.isEmpty {
            lines.append(sync.issues.count == 1 ? sync.issues[0] : "\(sync.issues.count) files in the folder could not be read and were left as they are.")
        }
        return lines
    }

    private func count(_ value: Int, _ verb: String) -> String? {
        value > 0 ? "\(value) \(value == 1 ? "file" : "files") \(verb)" : nil
    }

    private func row(_ title: String, _ icon: RepsIcon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m - 1) {
                RepsIconView(icon).foregroundStyle(Theme.inkBright)
                Text(title)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch)
        }
        .buttonStyle(.repsPlain)
    }
}
