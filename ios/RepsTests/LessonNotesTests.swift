import PDFKit
import PencilKit
import Testing
@testable import Reps

@MainActor
struct LessonNotesTests {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func sharedFolderPreservesOriginalsAndInkAcrossUpdatesAndRelaunch() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let teacher = root.appending(path: "Teacher")
        let local = root.appending(path: "Library")
        try FileManager.default.createDirectory(at: teacher, withIntermediateDirectories: true)
        let source = pdf(["Week one", "Changing between G and C"])
        let file = teacher.appending(path: "Changes.pdf")
        try source.write(to: file)
        try Data("skip".utf8).write(to: teacher.appending(path: "readme.txt"))
        let archive = LessonArchive(root: local)
        try await archive.link(teacher)
        #expect(try await archive.refresh().isEmpty)
        // One teacher upload can fail without blocking other files; replacing it retries.
        let broken = teacher.appending(path: "Broken.pdf")
        try Data("still uploading".utf8).write(to: broken)
        #expect(try await archive.refresh() == ["Broken.pdf"])
        try FileManager.default.removeItem(at: broken)
        let (notes, name) = try await archive.contents()
        let note = try #require(notes.first)
        #expect(name == "Teacher" && note.pages == 2 && note.fromFolder)
        #expect(try Data(contentsOf: archive.original(note)) == source)
        let pageURL = archive.ink(note, page: 1)
        let page = try LessonPageInk(url: pageURL)
        let staleWindow = try LessonPageInk(url: pageURL)
        page.change(stroke(x: 20))
        staleWindow.change(stroke(x: 90))
        #expect(staleWindow.issue == LessonError.conflictingInk.localizedDescription)
        let ink = try LessonPageInk(url: pageURL)
        #expect(ink.drawing.strokes.first?.path.first?.location.x == 20)
        #expect(!FileManager.default.fileExists(atPath: archive.ink(note, page: 0).path))
        page.undo()
        #expect(try LessonPageInk(url: pageURL).drawing.strokes.isEmpty)
        page.redo()
        #expect(try LessonPageInk(url: pageURL).drawing.strokes.count == 1)

        let next = LessonArchive(root: local)
        #expect(try await next.refresh().isEmpty)
        #expect(try await next.contents().0.map(\.id) == [note.id])
        try pdf(["Updated lesson with a different page count"]).write(to: file)
        #expect(try await next.refresh().isEmpty)
        let updated = try await next.contents().0
        #expect(updated.count == 2 && updated[0].pages == 1)
        #expect(try Data(contentsOf: archive.pdf(note)) == source)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: teacher.path)) == ["Changes.pdf", "readme.txt"])
        try await next.remove(updated[0])
        _ = try await next.refresh()
        #expect(try await next.contents().0.count == 1)
        try await next.unlink()
        #expect(try await next.contents().1 == nil)
        #expect(try LessonPageInk(url: next.ink(note, page: 1)).drawing.strokes.count == 1)
    }

    @Test func undownloadedAndRevokedFolderCanBeRetriedWithoutLosingCopies() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let teacher = root.appending(path: "Shared")
        let library = LessonArchive(root: root.appending(path: "Saved"))
        try FileManager.default.createDirectory(at: teacher, withIntermediateDirectories: true)
        let placeholder = teacher.appending(path: ".New.pdf.icloud")
        try Data().write(to: placeholder)
        try await library.link(teacher)
        #expect(try await library.refresh() == ["New.pdf"])
        let bytes = pdf(["New lesson"])
        try FileManager.default.removeItem(at: placeholder)
        try bytes.write(to: teacher.appending(path: "New.pdf"))
        #expect(try await library.refresh().isEmpty)
        let note = try #require(try await library.contents().0.first)
        try FileManager.default.removeItem(at: teacher)
        await #expect(throws: LessonError.self) { try await library.refresh() }
        #expect(try Data(contentsOf: library.original(note)) == bytes)
        let replacement = root.appending(path: "Shared again")
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: true)
        try bytes.write(to: replacement.appending(path: "Renamed.pdf"))
        try await library.link(replacement)
        #expect(try await library.refresh().isEmpty)
        #expect(try await library.contents().0.map(\.id) == [note.id])
    }

    @Test func imageImportsPreserveTheFileAndBecomeAnnotatablePages() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let raw = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).pngData { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        }
        let archive = LessonArchive(root: root)
        let note = try await archive.add(data: raw, name: "Lesson picture.png")
        #expect(note.isPhoto && note.title == "Lesson picture" && note.pages == 1)
        #expect(try Data(contentsOf: archive.original(note)) == raw)
        #expect(PDFDocument(url: archive.pdf(note))?.pageCount == 1)
        #expect(try await archive.add(data: raw, name: "Renamed.png").id == note.id)
        await #expect(throws: LessonError.self) { try await archive.add(data: Data("not an image".utf8), name: "invalid.jpg") }
        #expect(try await archive.contents().0.count == 1)
    }

    @Test func canvasUsesPageCoordinatesForPencilAndFingerAtEveryZoom() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let pageInk = try LessonPageInk(url: root.appending(path: "page.drawing"))
        let document = try #require(PDFDocument(data: pdf(["One"])))
        let page = try #require(document.page(at: 0))
        page.rotation = 90
        let view = LessonCanvasView(page: page, ink: pageInk)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 740)
        view.layoutIfNeeded()
        #expect(view.sheet.bounds.size == CGSize(width: 792, height: 612))
        #expect(view.input.bounds.size == view.sheet.bounds.size)
        view.configure(tool: .pen, color: .red, drawing: pageInk.drawing)
        #expect(view.input.drawingPolicy == .anyInput && view.panGestureRecognizer.minimumNumberOfTouches == 2)
        let mark = stroke(x: 42)
        view.input.drawing = mark
        // An unrelated view update before PencilKit delivers its callback must keep the new stroke.
        view.configure(tool: .pen, color: .red, drawing: pageInk.drawing)
        view.canvasViewDrawingDidChange(view.input)
        #expect(pageInk.drawing.strokes.first?.path.first?.location.x == 42)
        view.setZoomScale(view.minimumZoomScale * 2, animated: false)
        view.frame.size = CGSize(width: 960, height: 600)
        view.layoutIfNeeded()
        #expect(view.input.bounds.size == CGSize(width: 792, height: 612))
        #expect(try LessonPageInk(url: pageInk.url).drawing.strokes.first?.path.first?.location.x == 42)
        view.configure(tool: .erase, color: .blue, drawing: pageInk.drawing)
        #expect(view.input.tool is PKEraserTool)
        view.configure(tool: .pan, color: .blue, drawing: pageInk.drawing)
        #expect(!view.input.isUserInteractionEnabled && view.panGestureRecognizer.minimumNumberOfTouches == 1)
    }

    @Test func damagedLibraryEntriesDoNotHideOtherHandoutsOrPreventRelinking() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = LessonArchive(root: root)
        let valid = try await archive.add(data: pdf(["Valid"]), name: "Good.pdf")
        let bad = try await archive.add(data: pdf(["Unreadable manifest"]), name: "Damaged.pdf")
        let damagedMetadata = archive.directory(bad).appending(path: "lesson.json")
        try Data("{".utf8).write(to: damagedMetadata)
        try Data("{".utf8).write(to: root.appending(path: "teacher.json"))
        let reopened = LessonArchive(root: root)
        #expect(try await reopened.contents().0.map(\.id) == [valid.id])
        #expect(try Data(contentsOf: damagedMetadata) == Data("{".utf8))
        let teacher = root.appending(path: "Teacher")
        try FileManager.default.createDirectory(at: teacher, withIntermediateDirectories: true)
        try await reopened.link(teacher)
        #expect(try await reopened.contents().1 == "Teacher")
        #expect(try await reopened.refresh().isEmpty)
    }

    @Test func importingMissingSourceRestoresTheAnnotatedCopy() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = LessonArchive(root: root)
        let bytes = pdf(["One lesson"])
        let note = try await archive.add(data: bytes, name: "Lesson.pdf")
        let page = try LessonPageInk(url: archive.ink(note, page: 0))
        page.change(stroke(x: 84))
        try FileManager.default.removeItem(at: archive.pdf(note))
        let restored = try await archive.add(data: bytes, name: "New copy.pdf")
        #expect(restored.id == note.id)
        #expect(PDFDocument(url: archive.pdf(restored))?.pageCount == 1)
        try Data(repeating: 0, count: bytes.count).write(to: archive.pdf(restored))
        #expect(try await archive.add(data: bytes, name: "Lesson.pdf").id == note.id)
        #expect(try Data(contentsOf: archive.pdf(restored)) == bytes)
        #expect(try LessonPageInk(url: archive.ink(restored, page: 0)).drawing.strokes.first?.path.first?.location.x == 84)
    }

    private func pdf(_ titles: [String]) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { renderer in
            for title in titles {
                renderer.beginPage()
                (title as NSString).draw(at: CGPoint(x: 30, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
    }

    private func stroke(x: CGFloat) -> PKDrawing {
        let points = [x, x + 20].enumerated().map { i, x in
            PKStrokePoint(location: CGPoint(x: x, y: 60), timeOffset: Double(i) * 0.1, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
    }
}
