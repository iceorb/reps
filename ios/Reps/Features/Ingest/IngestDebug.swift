import SwiftUI
import UIKit

extension View {
    /// DEBUG builds: presents the ingest demos named by `-RepsIngestDemo`. Does nothing in release.
    func ingestDebugHost() -> some View {
        #if DEBUG
        modifier(IngestDebugHost())
        #else
        self
        #endif
    }
}

#if DEBUG
/// Launch arguments for screenshot runs, since the simulator cannot be tapped from a script:
/// `-RepsIngestDemo viewer|viewer-scan|sources|sources-wide|result-image|result-pdf|result-text|result-bad`
/// `-RepsIngestSources recognising|error|all|paste` (state of the source buttons)
/// `-RepsIngestViewerPage <n>` `-RepsIngestViewerZoom <x>` `-RepsIngestViewerChrome 0` `-RepsIngestViewerRotate 1` `-RepsIngestViewerInvert 1`.
enum IngestDebug {
    private static var defaults: UserDefaults { .standard }
    static var demo: String? { defaults.string(forKey: "RepsIngestDemo") }
    static var sourcesState: String? { defaults.string(forKey: "RepsIngestSources") }

    /// Applies the viewer arguments once its document is on screen.
    @MainActor
    static func prepare(_ model: TabDocumentModel) {
        guard demo?.hasPrefix("viewer") == true else { return }
        if defaults.object(forKey: "RepsIngestViewerChrome") != nil { model.showsChrome = defaults.bool(forKey: "RepsIngestViewerChrome") }
        if defaults.bool(forKey: "RepsIngestViewerInvert") != model.invertsPage { model.toggleInvert() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if defaults.bool(forKey: "RepsIngestViewerRotate") { model.rotate() }
            let page = defaults.integer(forKey: "RepsIngestViewerPage")
            if page > 0 { model.go(to: page - 1) }
            let zoom = defaults.double(forKey: "RepsIngestViewerZoom")
            if zoom > 0 {
                let view = model.pdfView
                view.zoom(toFit: false, around: CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.3), factor: zoom, animated: false)
            }
        }
    }

    // MARK: Sample documents, made at run time

    /// The five starter tabs as a text PDF, one song per page.
    static func starterPDF() -> URL {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for song in StarterCatalog.seeds() {
                context.beginPage()
                draw(song, in: page.insetBy(dx: 54, dy: 54), ink: .black, scale: 1)
            }
        }
        return write(data, name: "Starter tabs.pdf")
    }

    /// A phone-screenshot-like picture of a starter tab: dark like the app, or light like paper.
    static func screenshot(of song: Song, dark: Bool) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let size = CGSize(width: 390, height: 700)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            (dark ? UIColor(Theme.tabPaper) : UIColor.white).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            draw(song, in: CGRect(origin: .zero, size: size).insetBy(dx: 16, dy: 28), ink: dark ? UIColor(Theme.ink) : .black, scale: 1.15)
        }.cgImage
    }

    private static func draw(_ song: Song, in rect: CGRect, ink: UIColor, scale: CGFloat) {
        var y = rect.minY
        func line(_ text: String, _ font: UIFont, gap: CGFloat = 4) {
            (text as NSString).draw(at: CGPoint(x: rect.minX, y: y), withAttributes: [.font: font, .foregroundColor: ink])
            y += font.lineHeight + gap
        }
        line(song.title, .boldSystemFont(ofSize: 24 * scale))
        line(song.artistLine, .systemFont(ofSize: 15 * scale), gap: 8)
        line("Capo \(song.capo)", .systemFont(ofSize: 12 * scale))
        line("Tuning: E A D G B E", .systemFont(ofSize: 12 * scale))
        line("\(song.bpm) bpm", .systemFont(ofSize: 12 * scale), gap: 14)
        for section in song.sections {
            line("[\(section.name)]", .boldSystemFont(ofSize: 12 * scale))
            for row in section.text.components(separatedBy: "\n") {
                line(row, .monospacedSystemFont(ofSize: 10 * scale, weight: .regular), gap: 1)
            }
            y += 10
        }
    }

    static func write(_ data: Data, name: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IngestDebug", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try? data.write(to: url, options: .atomic)
        return url
    }

    /// Runs a sample through the real pipeline: two pictures, a text PDF, a text file, or a file that must be refused.
    static func sample(_ kind: String) async throws -> IngestedDocument {
        let seeds = StarterCatalog.seeds()
        switch kind {
        case "result-pdf":
            return try await Ingest.document(from: starterPDF())
        case "result-text":
            return try await Ingest.document(fromFile: Data("Scarborough Fair - Simon & Garfunkel\r\nCapo 7, 96 bpm\r\n\r\n[Intro]\r\ne|-----0-------0-----|\r\nB|---1---1---1---1---|\r\nG|-2-------2---------|\r\n".utf8),
                                             fileName: "tab (3).txt")
        case "result-bad":
            return try await Ingest.document(fromFile: Data([0x50, 0x4B, 0x03, 0x04, 0x00, 0x01]), fileName: "tabs.zip")
        default:
            let images = [screenshot(of: seeds[4], dark: true), screenshot(of: seeds[0], dark: false)].compactMap { $0 }
            return try await Ingest.document(fromPages: images.map { IngestPageImage(image: $0, isPhoto: false) },
                                             fileName: "IMG_2041.png", placeholder: "Photo")
        }
    }
}

private struct IngestDebugHost: ViewModifier {
    @State private var viewerURL: URL?
    @State private var viewerTitle = ""
    @State private var showingSheet = false
    @State private var showingPage = false
    @State private var didRun = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: Binding(get: { viewerURL != nil }, set: { if !$0 { viewerURL = nil } })) {
                if let viewerURL { TabDocumentViewer(url: viewerURL, title: viewerTitle) }
            }
            .sheet(isPresented: $showingSheet) { IngestDebugSheet().measuresLayoutClass() }
            .fullScreenCover(isPresented: $showingPage) {
                IngestSourcesView { _ in }
                    .readableContent()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Theme.Spacing.xxxl)
                    .measuresLayoutClass()
                    .background(Theme.panel.ignoresSafeArea())
            }
            .task {
                guard !didRun, let demo = IngestDebug.demo else { return }
                didRun = true
                try? await Task.sleep(for: .milliseconds(500))
                // Screenshot runs start from the same view settings every time.
                UserDefaults.standard.removeObject(forKey: "reps.viewer.pageSettings")
                switch demo {
                case "viewer":
                    viewerTitle = "Starter tabs"
                    viewerURL = IngestDebug.starterPDF()
                case "viewer-scan":
                    guard let document = try? await IngestDebug.sample("result-image"), case .pdf(let data) = document.content else { return }
                    viewerTitle = document.suggestedTitle
                    viewerURL = IngestDebug.write(data, name: "Scan.pdf")
                case "sources-wide":
                    showingPage = true
                default:
                    showingSheet = true
                }
            }
    }
}

/// The source buttons in a sheet, with what came back from them underneath.
private struct IngestDebugSheet: View {
    @State private var document: IngestedDocument?
    @State private var failure: String?

    var body: some View {
        SheetScaffold(title: "Bring a tab", detents: [.large]) {
            IngestSourcesView { document = $0 }
            FormError(message: failure)
            if let document { IngestDebugResult(document: document) }
        }
        .task {
            guard let demo = IngestDebug.demo, demo.hasPrefix("result") else { return }
            do { document = try await IngestDebug.sample(demo) }
            catch { failure = error.localizedDescription }
        }
    }
}

private struct IngestDebugResult: View {
    let document: IngestedDocument

    private var contentLine: String {
        switch document.content {
        case .text(let text): "Text, \(text.components(separatedBy: "\n").count) lines, kept as written"
        case .pdf(let data): "PDF, \(document.pageCount) \(document.pageCount == 1 ? "page" : "pages"), \(data.count.formatted(.byteCount(style: .file)))"
        }
    }

    var body: some View {
        Card(fill: Theme.body) {
            row("Title", document.suggestedTitle)
            row("Artist", document.suggestedArtist ?? "none found")
            row("File", document.fileName ?? "none")
            row("Content", contentLine)
            if !document.hints.isEmpty {
                FieldLabel(title: "Hints, offered not applied")
                HStack(spacing: Theme.Spacing.xs + 2) {
                    ForEach(document.hints.suggestions) { Chip(title: $0.label) }
                }
            }
            if let text = document.recognizedText {
                FieldLabel(title: "Recognised text")
                Text(text.replacingOccurrences(of: IngestedDocument.pageSeparator, with: "\n— page —\n").prefix(420))
                    .font(Typography.tabMono)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            Text(label).repsText(.label).foregroundStyle(Theme.muted).frame(width: 64, alignment: .leading)
            Text(value).repsText(.body).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
        }
    }
}
#endif
