import PencilKit
import SwiftUI

enum TabInkTool { case pen, eraser }

/// Keep PencilKit coordinates fixed while the tab stretches horizontally and its strings scale
/// vertically. UIKit maps Pencil touches through the same transform used to display the ink.
final class StaffInkSurface: UIView, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    private var saved: StaffDrawing?
    private var displayedDrawing = PKDrawing()
    var save: ((StaffDrawing?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .pencilOnly
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = self
        addSubview(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(drawing: StaffDrawing?, tool: TabInkTool?) {
        if drawing != saved {
            saved = drawing
            setNeedsLayout()
            displayedDrawing = drawing.flatMap { try? PKDrawing(data: $0.data) } ?? PKDrawing()
            canvas.drawing = displayedDrawing
        }
        isUserInteractionEnabled = tool != nil
        if tool == .pen, inkTool != .pen {
            canvas.tool = PKInkingTool(.pen, color: UIColor(red: 1, green: 0.77, blue: 0.28, alpha: 1), width: 2.4)
        } else if tool == .eraser, inkTool != .eraser {
            canvas.tool = PKEraserTool(.vector)
        }
        inkTool = tool
    }

    private var inkTool: TabInkTool?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let paperSize = saved.map { CGSize(width: $0.width, height: $0.height) } ?? bounds.size
        guard paperSize.width > 0, paperSize.height > 0 else { return }
        canvas.bounds = CGRect(origin: .zero, size: paperSize)
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CGAffineTransform(scaleX: bounds.width / paperSize.width, y: bounds.height / paperSize.height)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        let drawing = canvasView.drawing
        guard drawing != displayedDrawing else { return }
        displayedDrawing = drawing
        let size = canvas.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        saved = drawing.strokes.isEmpty ? nil : StaffDrawing(data: drawing.dataRepresentation(), width: size.width, height: size.height)
        setNeedsLayout()
        save?(saved)
    }
}

struct StaffInk: UIViewRepresentable {
    let drawing: StaffDrawing?
    let tool: TabInkTool?
    let save: (StaffDrawing?) -> Void

    func makeUIView(context: Context) -> StaffInkSurface { StaffInkSurface() }

    func updateUIView(_ view: StaffInkSurface, context: Context) {
        view.save = save
        view.configure(drawing: drawing, tool: tool)
    }
}
