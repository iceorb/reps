import CoreTransferable
import PDFKit
import SwiftUI
import UIKit

/// A PDF tab full screen: the page as it is, fitted to the width, with pinch and double-tap
/// zoom, a page stepper and a thumbnail rail on wide layouts. Rotating and inverting change only
/// how the page is shown; the file is never written. Tap the page to hide the controls.
struct TabDocumentViewer: View {
    let url: URL
    let title: String

    @State private var model = TabDocumentModel()
    @Environment(\.dismiss) private var dismiss

    let initialPageIndex: Int

    init(url: URL, title: String, initialPageIndex: Int = 0) {
        self.initialPageIndex = initialPageIndex
        self.url = url
        self.title = title
    }

    var body: some View {
        TabDocumentContent(model: model, url: url, title: title, close: { dismiss() })
            .measuresLayoutClass()
            .background(Theme.stage.ignoresSafeArea())
            .smartPracticeCorner()
            .statusBarHidden(!model.showsChrome)
            .persistentSystemOverlays(model.showsChrome ? .automatic : .hidden)
            .onAppear {
                model.load(url, initialPageIndex: initialPageIndex)
                model.keepAwake(true)
            }
            .onDisappear { model.keepAwake(false) }
            .onChange(of: url) { _, new in model.load(new, initialPageIndex: initialPageIndex) }
    }
}

private struct TabDocumentContent: View {
    @Bindable var model: TabDocumentModel
    let url: URL
    let title: String
    var close: () -> Void

    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.windowControlsInset) private var windowControls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = IngestMetrics.Viewer

    private var showsRail: Bool { layoutClass == .wide && model.pageCount > 1 && model.showsChrome }

    var body: some View {
        ZStack {
            if model.failed {
                unreadable
            } else {
                HStack(spacing: 0) {
                    if showsRail {
                        PDFThumbnailRail(pdfView: model.pdfView)
                            .frame(width: M.thumbnailRail)
                            .background(Theme.panel)
                            .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: Theme.Stroke.hairline) }
                            .transition(.move(edge: .leading).combined(with: .opacity))
                            .accessibilityLabel("Pages")
                    }
                    PDFPageSurface(model: model, invertsPage: model.invertsPage)
                        .ignoresSafeArea(edges: showsRail ? [.bottom, .trailing, .top] : .all)
                        .accessibilityLabel("\(title), page \(model.pageIndex + 1) of \(max(1, model.pageCount))")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if model.showsChrome || model.failed {
                topBar.transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if model.showsChrome, model.pageCount > 1 {
                pageBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: model.showsChrome)
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: showsRail)
    }

    private var unreadable: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text("This PDF couldn't be opened.").repsText(.bodyStrong).foregroundStyle(Theme.ink)
            Text("It may have been removed from this device.").repsText(.callout).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Spacing.xxl)
    }

    // MARK: Floating controls — the only glass on this screen.

    private var topBar: some View {
        GlassEffectContainer(spacing: M.barGap) {
            HStack(spacing: M.barGap) {
                Button(action: close) {
                    RepsIconView(.close)
                        .foregroundStyle(Theme.inkBright)
                        .frame(width: M.barHeight, height: M.barHeight)
                        .contentShape(Circle())
                }
                .buttonStyle(.repsBare)
                .glassEffect(TabDocumentGlass.control, in: Circle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                // Over the thumbnail rail when there is one, so the title starts with the page.
                .frame(width: showsRail ? M.thumbnailRail + Theme.Spacing.s : nil)

                Text(title)
                    .repsText(.label)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(height: M.barHeight)
                    .glassEffect(TabDocumentGlass.label, in: Capsule())
                    .accessibilityAddTraits(.isHeader)
                    .layoutPriority(-1)

                Spacer(minLength: 0)

                if !model.failed {
                    HStack(spacing: 0) {
                        barButton(.moon, label: "Invert page for dark rooms", isOn: model.invertsPage) { model.toggleInvert() }
                        barButton(.rotate, label: "Rotate page view") { model.rotate() }
                        ShareLink(item: TabDocumentExport(url: url, title: title), preview: SharePreview(title)) {
                            RepsIconView(.upload)
                                .foregroundStyle(Theme.inkBright)
                                .frame(width: Theme.Size.minTouch, height: M.barHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.repsBare)
                        .accessibilityLabel("Share or export PDF")
                    }
                    .padding(.horizontal, Theme.Spacing.xs)
                    .glassEffect(TabDocumentGlass.control, in: Capsule())
                }
            }
        }
        .padding(.leading, max(showsRail ? 0 : layoutClass.gutter, windowControls.width))
        .padding(.trailing, layoutClass.gutter)
        .padding(.top, Theme.Spacing.s)
    }

    private func barButton(_ icon: IngestIcon, label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IngestIconView(icon)
                .foregroundStyle(Theme.inkBright)
                .frame(width: Theme.Size.iconButton, height: Theme.Size.iconButton)
                .background(isOn ? Theme.borderStrong : .clear, in: Circle())
                .frame(width: Theme.Size.minTouch, height: M.barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var pageBar: some View {
        GlassEffectContainer(spacing: M.barGap) {
            HStack(spacing: 0) {
                pageArrow(-1, label: "Previous page")
                Menu {
                    Picker("Go to page", selection: Binding(get: { model.pageIndex }, set: { model.go(to: $0) })) {
                        ForEach(0..<model.pageCount, id: \.self) { Text("Page \($0 + 1)").tag($0) }
                    }
                } label: {
                    Text(String(format: "%02d / %02d", model.pageIndex + 1, model.pageCount))
                        .repsText(.label)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(model.pageIndex)))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: model.pageIndex)
                        .fixedSize()
                        .frame(minWidth: Theme.Size.minTouch, minHeight: M.barHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Go to page")
                .accessibilityValue("\(model.pageIndex + 1) of \(model.pageCount)")
                pageArrow(1, label: "Next page")
            }
            .padding(.horizontal, Theme.Spacing.xs)
            .glassEffect(TabDocumentGlass.control, in: Capsule())
        }
        .padding(.bottom, Theme.Spacing.m)
    }

    private func pageArrow(_ delta: Int, label: String) -> some View {
        Button { model.go(to: model.pageIndex + delta) } label: {
            RepsIconView(.chevron)
                .rotationEffect(.degrees(delta < 0 ? 90 : -90))
                .foregroundStyle(Theme.inkBright)
                .frame(width: Theme.Size.minTouch, height: M.barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .select))
        .disabled(!(0..<model.pageCount).contains(model.pageIndex + delta))
        .accessibilityLabel(label)
    }
}

/// Glass for the floating controls, tinted dark so light icons stay readable over white paper.
private enum TabDocumentGlass {
    static let label = Glass.regular.tint(Theme.stage.opacity(0.62))
    static let control = label.interactive()
}

// MARK: - Model

/// Owns the PDF view for one viewer so the SwiftUI controls can drive it.
@MainActor
@Observable
final class TabDocumentModel {
    @ObservationIgnored let pdfView = FittingPDFView()
    private(set) var pageIndex = 0
    private(set) var pageCount = 0
    private(set) var failed = false
    var showsChrome = true

    @ObservationIgnored private var loaded: URL?
    @ObservationIgnored private var baseRotations: [Int] = []
    @ObservationIgnored private var quarterTurns = 0
    /// Shows the page light-on-dark. A view setting, remembered per file like the rotation.
    private(set) var invertsPage = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Per-file view settings: `[file name: ["turns": Int, "invert": Bool]]`.
    private static let settingsKey = "reps.viewer.pageSettings"

    init() {
        pdfView.onSingleTap = { [weak self] in self?.showsChrome.toggle() }
        observers.append(NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncPage() }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func load(_ url: URL, initialPageIndex: Int = 0) {
        guard loaded != url else { return }
        loaded = url
        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            failed = true
            pageCount = 0
            return
        }
        failed = false
        baseRotations = (0..<document.pageCount).map { document.page(at: $0)?.rotation ?? 0 }
        let saved = UserDefaults.standard.dictionary(forKey: Self.settingsKey)?[url.lastPathComponent] as? [String: Any]
        quarterTurns = saved?["turns"] as? Int ?? 0
        invertsPage = saved?["invert"] as? Bool ?? false
        applyRotation(to: document)
        pdfView.restingInsets = UIEdgeInsets(top: IngestMetrics.Viewer.barHeight + Theme.Spacing.l, left: 0,
                                             bottom: document.pageCount > 1 ? IngestMetrics.Viewer.barHeight + Theme.Spacing.xxl : 0, right: 0)
        pdfView.show(document, initialPageIndex: initialPageIndex)
        pageCount = document.pageCount
        syncPage()
        #if DEBUG
        IngestDebug.prepare(self)
        #endif
    }

    func go(to index: Int) {
        guard let page = pdfView.document?.page(at: index) else { return }
        pdfView.go(to: page)
        pdfView.settleBelowControls()
        syncPage()
    }

    /// Turns every page a quarter turn clockwise, on screen only; remembered per file.
    func rotate() {
        guard let document = pdfView.document else { return }
        let current = pdfView.currentPage
        quarterTurns = (quarterTurns + 1) % 4
        saveSettings()
        applyRotation(to: document)
        pdfView.relayout()
        if let current { pdfView.go(to: current) }
    }

    func toggleInvert() {
        invertsPage.toggle()
        saveSettings()
    }

    private func saveSettings() {
        guard let name = loaded?.lastPathComponent else { return }
        var all = UserDefaults.standard.dictionary(forKey: Self.settingsKey) ?? [:]
        all[name] = quarterTurns == 0 && !invertsPage ? nil : ["turns": quarterTurns, "invert": invertsPage]
        UserDefaults.standard.set(all, forKey: Self.settingsKey)
    }

    private func applyRotation(to document: PDFDocument) {
        for index in 0..<document.pageCount {
            document.page(at: index)?.rotation = (baseRotations[index] + quarterTurns * 90) % 360
        }
    }

    private func syncPage() {
        guard let document = pdfView.document, let page = pdfView.currentPage else { return }
        let index = document.index(for: page)
        guard index != NSNotFound else { return }
        if index != pageIndex { pageIndex = index }
    }

    /// Keeps the screen on while a tab is being read.
    func keepAwake(_ on: Bool) {
        KeepAwake.set(on, for: ObjectIdentifier(self))
    }
}

// MARK: - PDF surface

/// A `PDFView` that stays fitted to its width as the window changes size (rotation, an iPad
/// split divider) until the user zooms, and comes back to the fit on a double tap.
final class FittingPDFView: PDFView {
    var onSingleTap: (() -> Void)?
    /// True while the page fills the width; a pinch or double tap away from the fit clears it.
    private(set) var isFitted = true
    private var fittedWidth: CGFloat = 0
    private var isRefitting = false
    /// False until the reader scrolls, zooms or jumps to a page. Until then a refit (the cover
    /// zooming open from a small card, a rotation) puts the first page back at the top.
    private var readerHasMoved = false
    private var offsetObservation: NSKeyValueObservation?
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
    private lazy var singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
    private let tapArbiter = TapArbiter()

    private typealias M = IngestMetrics.Viewer

    override init(frame: CGRect) {
        super.init(frame: frame)
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        displaysPageBreaks = true
        pageBreakMargins = UIEdgeInsets(top: M.pageGap, left: 0, bottom: M.pageGap, right: 0)
        pageShadowsEnabled = false
        autoScales = false
        backgroundColor = UIColor(Theme.stage)
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = tapArbiter
        singleTap.delegate = tapArbiter
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(doubleTap)
        addGestureRecognizer(singleTap)
        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Room kept clear above the first page and below the last, so neither rests under the floating controls.
    var restingInsets = UIEdgeInsets.zero

    private var openingPage = 0

    func show(_ document: PDFDocument, initialPageIndex: Int = 0) {
        openingPage = initialPageIndex
        self.document = document
        isFitted = true
        readerHasMoved = false
        if let scroll = scrollView(in: self) {
            scroll.contentInset = restingInsets
            // The default only adds the status bar's height when the page is taller than the
            // view; a page that fits (portrait iPad) would rest under the controls.
            scroll.contentInsetAdjustmentBehavior = .always
            offsetObservation = scroll.observe(\.contentOffset) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.restBelowControls(scroll) }
            }
        }
        relayout()
        quietBuiltInDoubleTaps(in: self)
    }

    /// PDFKit places the first page at the very top of the view whenever it lays out or
    /// refits, ignoring the inset. When it does that (not the reader's finger), the page is
    /// moved down to rest below the floating controls.
    private func restBelowControls(_ scroll: UIScrollView) {
        let top = -scroll.adjustedContentInset.top
        let offset = scroll.contentOffset.y
        if scroll.isDragging || scroll.isDecelerating || scroll.isZooming { readerHasMoved = true }
        guard isFitted, offset > top + 0.5, offset < Self.nearTop,
              !scroll.isDragging, !scroll.isDecelerating, !scroll.isZooming, !scroll.isZoomBouncing else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: false)
    }

    private static let nearTop: CGFloat = 40

    /// After a jump to a page, lowers it so its top edge is not under the floating controls.
    func settleBelowControls() {
        readerHasMoved = true
        guard isFitted, let scroll = scrollView(in: self) else { return }
        let top = -scroll.adjustedContentInset.top
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(top, scroll.contentOffset.y - restingInsets.top)), animated: false)
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        for subview in view.subviews {
            if let scroll = subview as? UIScrollView { return scroll }
            if let nested = scrollView(in: subview) { return nested }
        }
        return nil
    }

    /// Lays the pages out again (after a rotation) and refits if the page was fitted.
    func relayout() {
        layoutDocumentView()
        fittedWidth = 0
        setNeedsLayout()
        layoutIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard document != nil, bounds.width > 0, bounds.width != fittedWidth else { return }
        fittedWidth = bounds.width
        refit()
    }

    private func refit() {
        let fit = scaleFactorForSizeToFit
        guard fit > 0 else { return }
        isRefitting = true
        minScaleFactor = fit * M.minZoom
        maxScaleFactor = fit * M.maxZoom
        if isFitted { scaleFactor = fit }
        isRefitting = false
        restAtOpeningPageIfUnread()
        // PDFKit moves the page again in its own layout pass and once more when a rotation ends.
        DispatchQueue.main.async { [weak self] in self?.restAtOpeningPageIfUnread() }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rotationSettle) { [weak self] in self?.restAtOpeningPageIfUnread() }
    }

    private static let rotationSettle: TimeInterval = 0.45

    /// Until the reader has moved the page, it rests with its top edge just below the controls.
    private func restAtOpeningPageIfUnread() {
        guard isFitted, !readerHasMoved, let scroll = scrollView(in: self), !scroll.isDragging, !scroll.isZooming else { return }
        let top = -scroll.adjustedContentInset.top
        if openingPage > 0, let target = document?.page(at: openingPage) {
            if currentPage !== target { go(to: target) }
            return
        }
        if abs(scroll.contentOffset.y - top) > 0.5 {
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: false)
        }
    }

    @objc private func scaleChanged() {
        guard !isRefitting else { return }
        let fit = scaleFactorForSizeToFit
        isFitted = fit > 0 && abs(scaleFactor - fit) / fit < 0.02
    }

    /// PDFKit's own double-tap zoom would fight this one.
    private func quietBuiltInDoubleTaps(in view: UIView, depth: Int = 0) {
        for recognizer in view.gestureRecognizers ?? [] {
            if let tap = recognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2, tap !== doubleTap { tap.isEnabled = false }
        }
        guard depth < 4 else { return }
        view.subviews.forEach { quietBuiltInDoubleTaps(in: $0, depth: depth + 1) }
    }

    @objc private func handleSingleTap() { onSingleTap?() }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        zoom(toFit: !isFitted, around: recognizer.location(in: self), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// Zooms in around a point of the view, or back out to the width.
    func zoom(toFit: Bool, around location: CGPoint, factor: CGFloat = IngestMetrics.Viewer.doubleTapZoom, animated: Bool) {
        let fit = scaleFactorForSizeToFit
        guard fit > 0 else { return }
        let page = self.page(for: location, nearest: true)
        let anchor = page.map { convert(location, to: $0) }
        let change = {
            self.isRefitting = true
            self.scaleFactor = toFit ? fit : fit * factor
            self.isRefitting = false
            self.isFitted = toFit
            guard !toFit, let page, let anchor else { return }
            let size = CGSize(width: self.bounds.width / self.scaleFactor, height: self.bounds.height / self.scaleFactor)
            self.go(to: CGRect(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2, width: size.width, height: size.height), on: page)
        }
        if animated { UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: change) } else { change() }
    }

    /// Lets the taps run beside PDFKit's own scrolling, selection and link gestures.
    private final class TapArbiter: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other is UITapGestureRecognizer)
        }
    }
}

/// The PDF view with the dark-room treatment laid over it: a difference blend against white
/// inverts whatever is underneath without touching the document.
private struct PDFPageSurface: UIViewRepresentable {
    let model: TabDocumentModel
    var invertsPage: Bool

    func makeUIView(context: Context) -> PageSurfaceView { PageSurfaceView(pdfView: model.pdfView) }

    func updateUIView(_ view: PageSurfaceView, context: Context) {
        view.setInverted(invertsPage, animated: context.transaction.animation != nil)
    }
}

final class PageSurfaceView: UIView {
    private let pdfView: FittingPDFView
    private let invert = UIView()
    private let shade = UIView()
    private var isInverted = false

    init(pdfView: FittingPDFView) {
        self.pdfView = pdfView
        super.init(frame: .zero)
        backgroundColor = UIColor(Theme.stage)
        invert.backgroundColor = .white
        invert.layer.compositingFilter = "differenceBlendMode"
        shade.backgroundColor = .black
        for view in [pdfView, invert, shade] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.frame = bounds
            addSubview(view)
        }
        for overlay in [invert, shade] {
            overlay.isUserInteractionEnabled = false
            overlay.alpha = 0
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setInverted(_ inverted: Bool, animated: Bool) {
        guard inverted != isInverted else { return }
        isInverted = inverted
        let change = {
            // Under the inverting layer a white backdrop reads as the stage's black.
            self.pdfView.backgroundColor = inverted ? .white : UIColor(Theme.stage)
            self.invert.alpha = inverted ? 1 : 0
            self.shade.alpha = inverted ? IngestMetrics.Viewer.dimOpacity : 0
        }
        if animated { UIView.animate(withDuration: 0.2, animations: change) } else { change() }
    }
}

/// Page thumbnails that follow, and drive, the PDF view.
private struct PDFThumbnailRail: UIViewRepresentable {
    let pdfView: PDFView

    func makeUIView(context: Context) -> PDFThumbnailView {
        let view = PDFThumbnailView()
        view.layoutMode = .vertical
        view.thumbnailSize = IngestMetrics.Viewer.thumbnailSize
        view.backgroundColor = UIColor(Theme.panel)
        view.contentInset = UIEdgeInsets(top: Theme.Spacing.m, left: 0, bottom: Theme.Spacing.m, right: 0)
        view.pdfView = pdfView
        return view
    }

    func updateUIView(_ view: PDFThumbnailView, context: Context) {
        if view.pdfView !== pdfView { view.pdfView = pdfView }
    }
}

// MARK: - Export

/// The PDF under a readable file name ("Song title.pdf") for the share sheet; the library
/// keeps its own copy under an id.
struct TabDocumentExport: Transferable {
    let url: URL
    let title: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { export in
            let safe = export.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TabExport-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent(safe.isEmpty ? "Tab" : String(safe.prefix(80))).appendingPathExtension("pdf")
            try FileManager.default.copyItem(at: export.url, to: copy)
            return SentTransferredFile(copy)
        }
    }
}
