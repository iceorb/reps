import PDFKit
import PencilKit
import SwiftUI

enum LessonTool: String, CaseIterable {
    case pan, pen, highlight, erase

    var label: String {
        switch self { case .pan: "Move page"; case .pen: "Pen"; case .highlight: "Highlighter"; case .erase: "Eraser" }
    }
    var icon: String {
        switch self { case .pan: "hand.draw"; case .pen: "pencil.tip"; case .highlight: "highlighter"; case .erase: "eraser" }
    }
}

enum LessonPenColor: String, CaseIterable {
    case blue, graphite, red

    var ink: UIColor {
        switch self { case .blue: .systemBlue; case .graphite: .black; case .red: .systemRed }
    }
}

/// PencilKit strokes stay in page coordinates. Disk writes finish at each change, including
/// undo and redo. A second window cannot overwrite a newer revision of the same page.
@MainActor
@Observable
final class LessonPageInk {
    let url: URL
    private(set) var drawing: PKDrawing
    private var undoStack = [PKDrawing]()
    private var redoStack = [PKDrawing]()
    private var saved: Data?
    private var dirty = false
    var issue: String?
    @ObservationIgnored var capturePendingStroke: (() -> Void)?

    init(url: URL) throws {
        self.url = url
        let bytes = try Self.read(url)
        saved = bytes
        drawing = try bytes.map(PKDrawing.init(data:)) ?? PKDrawing()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func change(_ new: PKDrawing) {
        guard new != drawing else { return }
        undoStack.append(drawing)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
        apply(new)
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(drawing)
        apply(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(drawing)
        apply(next)
    }

    private func apply(_ new: PKDrawing) {
        drawing = new
        dirty = true
        do { try flush() } catch { issue = error.localizedDescription }
    }

    func flush() throws {
        guard dirty else { return }
        guard try Self.read(url) == saved else { throw LessonError.conflictingInk }
        let bytes = drawing.dataRepresentation()
        try bytes.write(to: url, options: .atomic)
        saved = bytes
        dirty = false
        issue = nil
    }

    private static func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }
}

struct LessonReader: View {
    let note: LessonHandout
    let archive: LessonArchive
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var document: PDFDocument?
    @State private var page = 0
    @State private var ink: LessonPageInk?
    @State private var tool = LessonTool.pen
    @State private var color = LessonPenColor.blue
    @State private var problem: String?
    @State private var loadFailure: String?
    @State private var showsPageList = false
    @State private var saveFailure = false
    @State private var sessions = [Int: LessonPageInk]()

    var body: some View {
        VStack(spacing: 0) {
            let header = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
            header {
                HStack(spacing: Theme.Spacing.s) {
                    Button { close() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .buttonStyle(.repsBare).accessibilityLabel("Back to lesson notes").keyboardShortcut(.cancelAction)
                    Text(note.title).repsText(.bodyStrong).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .truncationMode(.middle).accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if note.pages > 1 {
                    HStack(spacing: 0) {
                        Button { if checkSave() { open(page - 1) } } label: { Image(systemName: "chevron.up").frame(width: 44, height: 44) }
                            .buttonStyle(.borderless).disabled(page == 0).accessibilityLabel("Previous page")
                        Button { showsPageList = true } label: {
                            Text("\(page + 1) / \(note.pages)").font(.callout.monospacedDigit())
                                .lineLimit(1).fixedSize().frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.repsBare).accessibilityLabel("Page \(page + 1) of \(note.pages)")
                        .accessibilityHint("Choose a page")
                        Button { if checkSave() { open(page + 1) } } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }
                            .buttonStyle(.borderless).disabled(page == note.pages - 1).accessibilityLabel("Next page")
                    }
                    .disabled(document == nil)
                }
            }
            .padding(.horizontal, Theme.Spacing.s)
            Divider()
            if let ink, let pdfPage = document?.page(at: page) {
                LessonCanvas(page: pdfPage, ink: ink, tool: tool, color: color)
                    .id(page)
                    .onChange(of: ink.issue) { _, message in
                        if let message { problem = message; saveFailure = true }
                    }
            } else {
                Spacer()
                if let loadFailure {
                    VStack(spacing: Theme.Spacing.s) {
                        Text("Page unavailable").repsText(.title)
                        Text(loadFailure).repsText(.callout).foregroundStyle(Theme.muted)
                        Button("Try again") { loadDocument() }.buttonStyle(.repsPlain)
                    }
                    .multilineTextAlignment(.center).padding(Theme.Spacing.l)
                } else { ProgressView() }
                Spacer()
            }
            HStack(spacing: 0) {
                ForEach(LessonTool.allCases, id: \.self) { choice in
                    Button { tool = choice } label: {
                        Image(systemName: choice.icon).frame(width: 40, height: 44)
                            .background(tool == choice ? Theme.track : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.chip))
                    }
                    .accessibilityLabel(choice.label)
                    .accessibilityAddTraits(tool == choice ? .isSelected : [])
                }
                Menu {
                    ForEach(LessonPenColor.allCases, id: \.self) { choice in
                        Button { color = choice; tool = .pen } label: {
                            if color == choice { Label(choice.rawValue.capitalized, systemImage: "checkmark") }
                            else { Text(choice.rawValue.capitalized) }
                        }
                    }
                } label: {
                    Circle().fill(Color(uiColor: color.ink)).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Theme.muted, lineWidth: 1))
                        .frame(width: 40, height: 44)
                }
                .accessibilityLabel("Pen color, \(color.rawValue)")
                Divider().frame(height: 22).padding(.horizontal, 4)
                Button { ink?.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 44) }
                    .disabled(ink?.canUndo != true).accessibilityLabel("Undo")
                Button { ink?.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 40, height: 44) }
                    .disabled(ink?.canRedo != true).accessibilityLabel("Redo")
            }
            .buttonStyle(.borderless)
            .disabled(ink == nil)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.stage.ignoresSafeArea()).foregroundStyle(Theme.ink)
        .smartPracticeCorner()
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task { loadDocument() }
        .onChange(of: phase) { _, value in
            if value != .active { checkSave() }
        }
        .sheet(isPresented: $showsPageList) {
            NavigationStack {
                List(0..<note.pages, id: \.self) { index in
                    Button {
                        if checkSave() { open(index); showsPageList = false }
                    } label: {
                        HStack {
                            Text("Page \(index + 1)")
                            Spacer()
                            if index == page { Image(systemName: "checkmark") }
                        }
                    }
                }
                .navigationTitle("Pages")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showsPageList = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Lesson notes", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
            if saveFailure {
                Button("Close without saving", role: .destructive) { dismiss() }
            }
        } message: { Text(problem ?? "") }
    }

    private func loadDocument() {
        document = PDFDocument(url: archive.pdf(note))
        guard document != nil else {
            loadFailure = "Re-import the original PDF or photo to restore this handout."
            return
        }
        open(page)
    }

    private func open(_ index: Int) {
        do {
            guard document?.page(at: index) != nil else { throw LessonError.missingPage }
            let target: LessonPageInk
            if let existing = sessions[index] { target = existing }
            else { target = try LessonPageInk(url: archive.ink(note, page: index)); sessions[index] = target }
            ink = target
            page = index
            loadFailure = nil
        } catch {
            if ink == nil { loadFailure = error.localizedDescription }
            else { problem = error.localizedDescription }
        }
    }

    @discardableResult
    private func checkSave() -> Bool {
        do { ink?.capturePendingStroke?(); try ink?.flush(); saveFailure = false; return true }
        catch { problem = error.localizedDescription; saveFailure = true; return false }
    }

    private func close() { if checkSave() { dismiss() } }
}

/// Both the page and its ink live in the same unscaled sheet. An outer scroll view handles
/// pinch and two-finger pan while drawing; the hand tool also permits a single-finger pan.
private struct LessonCanvas: UIViewRepresentable {
    let page: PDFPage
    let ink: LessonPageInk
    let tool: LessonTool
    let color: LessonPenColor

    func makeUIView(context: Context) -> LessonCanvasView { LessonCanvasView(page: page, ink: ink) }
    func updateUIView(_ view: LessonCanvasView, context: Context) {
        view.configure(tool: tool, color: color, drawing: ink.drawing)
    }
}

@MainActor
final class LessonCanvasView: UIScrollView, UIScrollViewDelegate, PKCanvasViewDelegate {
    let sheet: UIImageView
    let input = PKCanvasView()
    let ink: LessonPageInk
    private var lastSize: CGSize = .zero
    private var mode: LessonTool?
    private var shade: LessonPenColor?
    private var displayedDrawing: PKDrawing

    init(page: PDFPage, ink: LessonPageInk) {
        self.ink = ink
        displayedDrawing = ink.drawing
        let source = page.bounds(for: .cropBox).standardized.size
        let rotated = abs(page.rotation % 180) == 90
        let width = max(1, rotated ? source.height : source.width)
        let height = max(1, rotated ? source.width : source.height)
        // PDFKit includes the teacher's existing PDF annotations in its page image.
        let factor = 1440 / max(width, height)
        let preview = page.thumbnail(of: CGSize(width: width * factor, height: height * factor), for: .cropBox)
        sheet = UIImageView(image: preview)
        super.init(frame: .zero)
        backgroundColor = UIColor(Theme.panel)
        delegate = self
        contentInsetAdjustmentBehavior = .never
        sheet.frame = CGRect(x: 0, y: 0, width: width, height: height)
        sheet.contentMode = .scaleToFill
        sheet.backgroundColor = .white
        sheet.isUserInteractionEnabled = true
        sheet.isAccessibilityElement = false
        input.frame = sheet.bounds
        input.isOpaque = false
        input.backgroundColor = .clear
        input.overrideUserInterfaceStyle = .light
        input.drawingPolicy = .anyInput
        input.contentInsetAdjustmentBehavior = .never
        input.isScrollEnabled = false
        input.delegate = self
        input.drawing = ink.drawing
        sheet.addSubview(input)
        addSubview(sheet)
        contentSize = sheet.bounds.size
        accessibilityLabel = "Lesson page"
        accessibilityValue = page.string
        accessibilityIdentifier = "lesson-paper"
        ink.capturePendingStroke = { [weak self] in self?.captureDrawing() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(tool: LessonTool, color: LessonPenColor, drawing: PKDrawing) {
        // Other view updates can arrive between PencilKit accepting a stroke and its delegate
        // callback. Only replace the canvas for an explicit model change such as Undo.
        if displayedDrawing != drawing { displayedDrawing = drawing; input.drawing = drawing }
        guard mode != tool || shade != color else { return }
        mode = tool
        shade = color
        input.isUserInteractionEnabled = tool != .pan
        panGestureRecognizer.minimumNumberOfTouches = tool == .pan ? 1 : 2
        switch tool {
        case .pan: break
        case .pen: input.tool = PKInkingTool(.pen, color: color.ink, width: 2.5)
        case .highlight: input.tool = PKInkingTool(.marker, color: .systemYellow, width: 15)
        case .erase: input.tool = PKEraserTool(.vector)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if size != lastSize {
            let relative = lastSize == .zero ? 1 : zoomScale / max(minimumZoomScale, 0.01)
            lastSize = size
            let fit = min((max(1, size.width - 12)) / sheet.bounds.width, (max(1, size.height - 12)) / sheet.bounds.height)
            maximumZoomScale = max(fit * 6, 4)
            minimumZoomScale = fit
            setZoomScale(min(maximumZoomScale, fit * max(relative, 1)), animated: false)
        }
        centerSheet()
    }

    private func centerSheet() {
        let left = max(0, (bounds.width - contentSize.width) / 2)
        let top = max(0, (bounds.height - contentSize.height) / 2)
        let inset = UIEdgeInsets(top: top, left: left, bottom: top, right: left)
        if contentInset != inset { contentInset = inset }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { sheet }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerSheet() }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { captureDrawing() }

    private func captureDrawing() {
        let drawing = input.drawing
        guard drawing != displayedDrawing else { return }
        displayedDrawing = drawing
        ink.change(drawing)
    }
}
