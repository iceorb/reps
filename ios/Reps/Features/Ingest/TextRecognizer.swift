import CoreGraphics
import Foundation
import Vision

/// One recognised piece of text. `box` is a fraction of the page with the origin at the top-left.
struct RecognizedLine: Sendable, Equatable {
    var text: String
    var box: CGRect
    var confidence: Float
}

/// The text found on one page, top to bottom.
struct RecognizedPage: Sendable, Equatable {
    var lines: [RecognizedLine] = []

    /// Lines that share a baseline are joined, so a tab row split into pieces reads as one row.
    var rows: [String] {
        var rows: [(midY: CGFloat, height: CGFloat, parts: [RecognizedLine])] = []
        for line in lines.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let last = rows.indices.last, abs(rows[last].midY - line.box.midY) < min(rows[last].height, line.box.height) * 0.5 {
                rows[last].parts.append(line)
            } else {
                rows.append((line.box.midY, line.box.height, [line]))
            }
        }
        return rows.map { $0.parts.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
    }

    var text: String { rows.joined(separator: "\n") }

    /// Mean confidence of the lines, 0 when the page has no text.
    var confidence: Double {
        lines.isEmpty ? 0 : Double(lines.map(\.confidence).reduce(0, +)) / Double(lines.count)
    }

    var headingLines: [IngestText.HeadingLine] {
        lines.sorted { $0.box.minY < $1.box.minY }
            .map { IngestText.HeadingLine(text: $0.text, size: Double($0.box.height), top: Double($0.box.minY), confidence: Double($0.confidence)) }
    }
}

/// On-device text recognition (Vision, accurate mode). Language correction is off because tab
/// rows, chord names and fret numbers are not words and must not be "fixed". Nothing leaves the
/// device. It only ever produces text beside the original; it never changes a document.
enum TextRecognizer {
    /// Reads one page off the calling thread. Cancelling the task cancels the request.
    static func recognize(_ image: CGImage, progress: (@Sendable (Double) -> Void)? = nil) async throws -> RecognizedPage {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0
        if let progress { request.progressHandler = { _, fraction, _ in progress(fraction) } }
        let box = RequestBox(request)
        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([box.request])
                try Task.checkCancellation()
                return page(from: box.request.results ?? [])
            }.value
        } onCancel: {
            box.request.cancel()
        }
    }

    /// Reads several pages in order, reporting 0...1 overall progress and the 1-based page under way.
    /// Stops early, keeping the pages read so far, when `shouldStop` returns true between pages.
    static func recognize(_ images: [CGImage], shouldStop: (@Sendable () -> Bool)? = nil,
                          progress: (@Sendable (_ page: Int, _ fraction: Double) -> Void)? = nil) async throws -> [RecognizedPage] {
        var pages: [RecognizedPage] = []
        let total = Double(max(1, images.count))
        for (index, image) in images.enumerated() {
            if shouldStop?() == true { break }
            progress?(index + 1, Double(index) / total)
            pages.append(try await recognize(image) { fraction in
                progress?(index + 1, (Double(index) + fraction) / total)
            })
        }
        return pages
    }

    private static func page(from observations: [VNRecognizedTextObservation]) -> RecognizedPage {
        let lines = observations.compactMap { observation -> RecognizedLine? in
            guard let best = observation.topCandidates(1).first, !best.string.isEmpty else { return nil }
            let box = observation.boundingBox
            // Vision's origin is bottom-left; pages read from the top.
            return RecognizedLine(text: foldLookalikes(best.string),
                                  box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
                                  confidence: best.confidence)
        }
        return RecognizedPage(lines: lines.sorted { ($0.box.midY, $0.box.minX) < ($1.box.midY, $1.box.minX) })
    }

    private static let lookalikes: [Character: Character] = [
        "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M", "О": "O", "Р": "P", "Т": "T", "Х": "X", "І": "I", "Ј": "J", "Ѕ": "S",
        "а": "a", "с": "c", "е": "e", "о": "o", "р": "p", "х": "x", "у": "y", "і": "i", "ј": "j", "ѕ": "s",
        "Α": "A", "Β": "B", "Ε": "E", "Ζ": "Z", "Η": "H", "Ι": "I", "Κ": "K", "Μ": "M", "Ν": "N", "Ο": "O", "Ρ": "P", "Τ": "T", "Υ": "Y", "Χ": "X", "ο": "o",
    ]

    /// With language correction off, Vision sometimes returns a Cyrillic or Greek letter that
    /// looks identical to the Latin one ("Сapo"). They are folded back unless the line really
    /// is in that script, so search and hints match.
    static func foldLookalikes(_ text: String) -> String {
        guard text.contains(where: { lookalikes[$0] != nil }) else { return text }
        let foreign = text.unicodeScalars.contains { scalar in
            (0x0370...0x052F).contains(scalar.value) && lookalikes[Character(scalar)] == nil && scalar.properties.isAlphabetic
        }
        return foreign ? text : String(text.map { lookalikes[$0] ?? $0 })
    }

    /// Carries the request into the detached task and the cancellation handler.
    private final class RequestBox: @unchecked Sendable {
        let request: VNRecognizeTextRequest
        init(_ request: VNRecognizeTextRequest) { self.request = request }
    }
}
