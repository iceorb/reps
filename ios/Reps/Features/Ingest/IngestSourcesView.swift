import PhotosUI
import SwiftUI
import UIKit

extension Error {
    var isUserCancelled: Bool {
        self is CancellationError || ((self as NSError).domain == NSCocoaErrorDomain && (self as NSError).code == NSUserCancelledError)
    }
}

/// The ways to bring your own tab in: scan paper, pick photos or screenshots, pick a file, or
/// paste. Each hands back one `IngestedDocument`; the original is kept as it is and text
/// recognition only names it and makes it searchable. A 2×2 grid in compact width, one row when wider.
struct IngestSourcesView: View {
    var onDocument: (IngestedDocument) -> Void

    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = IngestSourcesModel()
    @State private var scanning = false
    @State private var choosingPhotos = false
    @State private var choosingFiles = false
    @State private var photos: [PhotosPickerItem] = []

    init(onDocument: @escaping (IngestedDocument) -> Void) {
        self.onDocument = onDocument
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ZStack {
                if let progress = model.visibleProgress {
                    IngestReadingPanel(progress: progress, startedAt: model.startedAt, skip: model.stopReading)
                        .transition(.opacity)
                } else {
                    grid.transition(.opacity)
                }
            }
            .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: model.visibleProgress != nil)
            FormError(message: model.error)
        }
        .animation(Theme.Motion.fade, value: model.error)
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: sources)
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner(onScan: { images in
                scanning = false
                model.run(onDocument) { options in
                    try await Ingest.document(fromPages: Ingest.pages(fromScans: images), fileName: nil, placeholder: "Scan", options: options)
                }
            }, onCancel: { scanning = false }, onFailure: {
                scanning = false
                model.fail("The camera couldn't scan that. Try again.")
            })
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, maxSelectionCount: Ingest.maxPages,
                      selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current)
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: Ingest.importTypes, allowsMultipleSelection: true) { outcome in
            switch outcome {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                model.run(onDocument) { options in try await Ingest.document(from: urls, options: options) }
            case .failure(let error):
                if !error.isUserCancelled { model.fail(error.localizedDescription) }
            }
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            model.run(onDocument) { options in
                var files: [Data] = []
                for item in items {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw IngestError.badImage }
                    files.append(data)
                }
                return try await Ingest.document(fromImageFiles: files, fileName: nil, placeholder: "Photo", options: options)
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshPasteboard() } }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in model.refreshPasteboard() }
        .onAppear {
            model.refreshPasteboard()
            #if DEBUG
            model.applyDemo(IngestDebug.sourcesState)
            #endif
        }
        .onDisappear { model.cancel() }
    }

    // MARK: Buttons

    private var sources: [IngestSource] {
        IngestSource.allCases.filter { source in
            switch source {
            case .scan: model.canScan
            case .paste: model.canPaste
            case .photos, .files: true
            }
        }
    }

    /// Four sources sit 2×2 in compact width; anything else is one row.
    private var grid: some View {
        let items = sources
        let columns = typeSize.isAccessibilitySize ? 1 : layoutClass.isCompact ? min(2, items.count) : items.count
        let rows = stride(from: 0, to: items.count, by: max(1, columns)).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return VStack(spacing: Theme.Spacing.s) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: Theme.Spacing.s) {
                    ForEach(row) { source in
                        IngestSourceButton(source: source) { open(source) }
                    }
                }
            }
        }
        .disabled(model.isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bring a tab in")
    }

    private func open(_ source: IngestSource) {
        model.error = nil
        switch source {
        case .scan: scanning = true
        case .photos: choosingPhotos = true
        case .files: choosingFiles = true
        case .paste: model.run(onDocument) { options in try await Ingest.documentFromPasteboard(options: options) }
        }
    }
}

enum IngestSource: String, CaseIterable, Identifiable, Sendable {
    case scan, photos, files, paste

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scan: "Scan"
        case .photos: "Photos"
        case .files: "Files"
        case .paste: "Paste"
        }
    }

    var detail: String {
        switch self {
        case .scan: "Paper, with the camera"
        case .photos: "Pictures and screenshots"
        case .files: "PDF, picture or text"
        case .paste: "From the clipboard"
        }
    }

    var icon: IngestIcon {
        switch self {
        case .scan: .scan
        case .photos: .photos
        case .files: .files
        case .paste: .paste
        }
    }
}

/// One large source button: responds on touch-down like every other control in the app.
private struct IngestSourceButton: View {
    let source: IngestSource
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: action) {
            VStack(spacing: Theme.Spacing.xs + 2) {
                IngestIconView(source.icon, size: Theme.Size.icon + 3)
                    .foregroundStyle(Theme.inkBright)
                    .frame(width: IngestMetrics.tileIconDisc, height: IngestMetrics.tileIconDisc)
                    .background(Theme.panelRaised, in: Circle())
                Text(source.title).repsText(.bodyStrong).foregroundStyle(Theme.ink)
                Text(source.detail)
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: IngestMetrics.tileHeight)
            .background(Theme.body, in: shape)
            .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
            .contentShape(shape)
        }
        .buttonStyle(.repsBare)
        .accessibilityLabel(source.title)
        .accessibilityHint(source.detail)
    }
}

/// Shown while pages are being read: the practice pattern drifting, the page count and a way out.
struct IngestReadingPanel: View {
    let progress: IngestProgress
    var startedAt: Date
    var skip: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            FlowWave(isActive: true, seconds: { $0.timeIntervalSince(startedAt) })
                .frame(height: IngestMetrics.readingStrip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(progress.label)
                        .repsText(.bodyStrong)
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                    Text("On this device. Your tab stays exactly as it is.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Skip", action: skip)
                    .buttonStyle(.repsPlain)
                    .accessibilityHint("Imports the tab without reading its text")
            }
            ProgressTrack(value: progress.fraction)
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, minHeight: IngestMetrics.tileHeight, alignment: .leading)
        .background(Theme.body, in: shape)
        .overlay(shape.strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        .animation(.snappy(duration: 0.3), value: progress.page)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(progress.label)
        .accessibilityValue(Text(progress.fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// Runs one ingest at a time for `IngestSourcesView`: progress, stop-reading, errors and haptics.
@MainActor
@Observable
final class IngestSourcesModel {
    private(set) var progress: IngestProgress?
    /// Set once a job has run long enough to be worth showing.
    private(set) var showsProgress = false
    private(set) var startedAt = Date()
    var error: String?
    private(set) var canPaste = false
    private(set) var canScan = DocumentScanner.isAvailable

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var stopFlag = IngestStopFlag()

    var isBusy: Bool { progress != nil }
    var visibleProgress: IngestProgress? { showsProgress ? progress : nil }

    func refreshPasteboard() {
        let has = Ingest.pasteboardHasTab
        if has != canPaste { canPaste = has }
    }

    /// Runs `work` off the main thread and hands its document to `deliver`.
    @discardableResult
    func run(_ deliver: @escaping (IngestedDocument) -> Void,
             _ work: @escaping @Sendable (IngestOptions) async throws -> IngestedDocument) -> Task<Void, Never>? {
        guard task == nil else { return nil }
        let flag = IngestStopFlag()
        stopFlag = flag
        error = nil
        startedAt = Date()
        showsProgress = false
        progress = IngestProgress(page: 0, pageCount: 0, fraction: 0)
        var options = IngestOptions.standard
        options.shouldStopReading = { flag.isStopped }
        options.progress = { [weak self] update in
            DispatchQueue.main.async { if self?.stopFlag === flag, self?.progress != nil, !flag.isStopped { self?.progress = update } }
        }
        task = Task { [options] in
            let reveal = Task {
                try? await Task.sleep(for: IngestMetrics.readingPanelDelay)
                if !Task.isCancelled, self.stopFlag === flag, self.task != nil { showsProgress = true }
            }
            let result: Result<IngestedDocument, Error>
            do { result = .success(try await work(options)) } catch { result = .failure(error) }
            reveal.cancel()
            // Lets progress updates already queued for the main thread land before the panel goes.
            await Task.yield()
            guard stopFlag === flag else { return }
            progress = nil
            showsProgress = false
            task = nil
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let document):
                Haptics.shared.sessionLogged()
                deliver(document)
            case .failure(let problem):
                if problem is CancellationError || Task.isCancelled { return }
                fail((problem as? IngestError)?.errorDescription ?? IngestError.unreadable.errorDescription ?? "")
            }
        }
        return task
    }

    func fail(_ message: String) {
        error = message
        Haptics.shared.error()
    }

    /// Stops the reading; the tab is still imported, named from its file.
    func stopReading() {
        stopFlag.stop()
        Haptics.shared.tap()
    }

    func cancel() {
        stopFlag.stop()
        task?.cancel()
        task = nil
        progress = nil
        showsProgress = false
    }

    #if DEBUG
    /// Fixed states for screenshots (`-RepsIngestSources recognising|error|all`).
    func applyDemo(_ state: String?) {
        switch state {
        case "recognising":
            startedAt = Date().addingTimeInterval(-40)
            progress = IngestProgress(page: 2, pageCount: 5, fraction: 0.34)
            showsProgress = true
        case "error":
            error = IngestError.unsupported.errorDescription
        case "all":
            canScan = true
            canPaste = true
        case "paste":
            canPaste = true
        default:
            break
        }
    }
    #endif
}
