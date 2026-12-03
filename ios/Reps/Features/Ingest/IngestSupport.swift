import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Sizes for the ingest sources and the document viewer.
enum IngestMetrics {
    static let tileHeight: CGFloat = 92
    static let tileIconDisc: CGFloat = 40
    static let readingStrip: CGFloat = Theme.Size.patternStrip
    /// How long a job may run before the reading panel replaces the buttons, so quick jobs do not flash.
    static let readingPanelDelay: Duration = .milliseconds(300)

    enum Viewer {
        static let barHeight: CGFloat = 48
        static let barGap: CGFloat = 8
        static let thumbnailRail: CGFloat = 104
        static let thumbnailSize = CGSize(width: 64, height: 84)
        static let pageGap: CGFloat = 10
        /// Zoom range as multiples of fit-to-width.
        static let minZoom: CGFloat = 0.5
        static let maxZoom: CGFloat = 8
        static let doubleTapZoom: CGFloat = 2.5
        /// Black laid over an inverted page, so a white-on-black page is not at full brightness.
        static let dimOpacity: CGFloat = 0.14
    }
}

/// Line icons for ingest, drawn like `RepsIcon` (24-unit grid, 1.65 stroke, round caps).
enum IngestIcon: String, CaseIterable, Sendable {
    case scan, photos, files, paste, rotate, moon

    private var strokes: String {
        switch self {
        case .scan: "M4 8V5.5A1.5 1.5 0 0 1 5.5 4H8m8 0h2.5A1.5 1.5 0 0 1 20 5.5V8m0 8v2.5a1.5 1.5 0 0 1-1.5 1.5H16m-8 0H5.5A1.5 1.5 0 0 1 4 18.5V16M8 9.5h8m-8 3h8m-8 3h5"
        case .photos: "M5 5h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM3.5 16.5l4.8-4.8 3.9 3.9 2.6-2.6 5.7 5.2"
        case .files: "M3 7.5A1.5 1.5 0 0 1 4.5 6H9l2 2.5h8.5A1.5 1.5 0 0 1 21 10v7.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z"
        case .paste: "M9 5H7a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2M9 3.5h6v3H9zM8.5 11.5h7m-7 3.5h7m-7 3.5h4"
        case .rotate: "M20 12a8 8 0 1 1-2.6-5.9M20 4v5h-5"
        case .moon: "M20 14.2A8.3 8.3 0 1 1 9.8 4a6.6 6.6 0 0 0 10.2 10.2z"
        }
    }

    private var dot: CGRect? { self == .photos ? CGRect(x: 14.1, y: 8.1, width: 2.8, height: 2.8) : nil }

    fileprivate var path: Path {
        var path = SVGPath.path(strokes)
        if let dot { path.addEllipse(in: dot) }
        return path
    }
}

struct IngestIconView: View {
    let icon: IngestIcon
    var size: CGFloat = Theme.Size.icon
    @ScaledMetric private var scale: CGFloat = 1

    init(_ icon: IngestIcon, size: CGFloat = Theme.Size.icon) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Canvas { context, canvasSize in
            let factor = min(canvasSize.width, canvasSize.height) / 24
            context.stroke(icon.path.applying(CGAffineTransform(scaleX: factor, y: factor)), with: .foreground,
                           style: StrokeStyle(lineWidth: RepsIcon.strokeWidth * factor, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size * scale, height: size * scale)
        .accessibilityHidden(true)
    }
}

/// Lets a running ingest be told to stop reading from the main thread.
final class IngestStopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
    }
}

extension Ingest {
    /// Whatever is on the clipboard: a PDF, pictures or text. The contents are read here, on the
    /// main thread inside the tap, because that is when iOS asks the user to allow the paste;
    /// the clipboard's item providers, loaded later, are refused without asking.
    @MainActor
    static func documentFromPasteboard(options: IngestOptions = .standard) async throws -> IngestedDocument {
        let board = UIPasteboard.general
        let placeholder = "Pasted tab"
        if board.contains(pasteboardTypes: [UTType.pdf.identifier]) {
            guard let data = board.data(forPasteboardType: UTType.pdf.identifier) else { throw IngestError.nothingToPaste }
            return try await document(fromFile: data, fileName: nil, placeholder: placeholder, options: options)
        }
        if board.hasImages {
            // PNG keeps a screenshot exact; a turned photo goes as JPEG, which carries its orientation.
            let files = (board.images ?? []).compactMap { $0.imageOrientation == .up ? $0.pngData() : $0.jpegData(compressionQuality: 0.92) }
            guard !files.isEmpty else { throw IngestError.nothingToPaste }
            return try await document(fromImageFiles: files, fileName: nil, placeholder: placeholder, options: options)
        }
        guard board.hasStrings, let text = board.string else { throw IngestError.nothingToPaste }
        return try document(fromText: text, placeholder: placeholder)
    }

    /// Whether the clipboard holds something `documentFromPasteboard` can use. Looks only at
    /// what kinds of thing are there, never at the contents, so iOS shows no paste notice.
    @MainActor
    static var pasteboardHasTab: Bool {
        let board = UIPasteboard.general
        return board.hasStrings || board.hasImages || board.contains(pasteboardTypes: ["com.adobe.pdf"])
    }

    /// Pages from the document camera, upright and within the size cap.
    static func pages(fromScans images: [UIImage]) -> [IngestPageImage] {
        images.compactMap { image in
            let upright: CGImage?
            if image.imageOrientation == .up {
                upright = image.cgImage
            } else {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
                upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
            }
            return upright.map { IngestPageImage(image: IngestPages.capped($0), isPhoto: true) }
        }
    }
}
