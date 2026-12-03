import PencilKit
import Testing
@testable import Reps

@MainActor
struct StaffInkTests {
    @Test func strokesStayWithTheStaffAfterResizeAndRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(directory: directory, seeds: [])
        var song = Song(id: "ink", title: "Study", sections: ["A", "B", "A"].map { TabSection(name: $0, text: "") })
        let key = song.inkKey(section: 0, firstBar: 1)
        #expect(key != song.inkKey(section: 0, firstBar: 3))
        #expect(key != song.inkKey(section: 2, firstBar: 1))
        song.notes = "Keep this"
        store.saveSong(song)

        let view = StaffInkSurface(frame: CGRect(x: 0, y: 0, width: 600, height: 120))
        view.configure(drawing: nil, tool: .pen)
        view.layoutIfNeeded()
        #expect(view.canvas.drawingPolicy == .pencilOnly)
        let points = [CGPoint(x: 150, y: 30), CGPoint(x: 160, y: 40)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 2, height: 2),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .orange), path: path)])
        view.save = { value in store.updateSong(song.id) { $0.setStaffInk(value, for: key) } }
        view.canvas.drawing = drawing
        view.canvasViewDrawingDidChange(view.canvas)

        let loaded = try #require(LibraryStore(directory: directory, seeds: []).song(id: song.id))
        let ink = try #require(loaded.staffInk?[key])
        let smaller = StaffInkSurface(frame: CGRect(x: 0, y: 0, width: 300, height: 90))
        smaller.configure(drawing: ink, tool: nil)
        smaller.layoutIfNeeded()
        #expect(!smaller.isUserInteractionEnabled)
        #expect(smaller.canvas.drawing.strokes.count == 1)
        let mark = smaller.canvas.drawing.strokes[0].path[0].location
        #expect(smaller.canvas.convert(mark, to: smaller) == CGPoint(x: 75, y: 22.5))

        smaller.configure(drawing: ink, tool: .eraser)
        #expect(smaller.canvas.tool is PKEraserTool)
        smaller.save = view.save
        smaller.canvas.drawing = PKDrawing()
        smaller.canvasViewDrawingDidChange(smaller.canvas)
        let erased = try #require(LibraryStore(directory: directory, seeds: []).song(id: song.id))
        #expect(erased.staffInk == nil && erased.notes == "Keep this")
    }
}
