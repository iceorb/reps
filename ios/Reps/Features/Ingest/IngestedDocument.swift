import Foundation

/// A tab the user brought in, whatever it came from. Their file is the source of truth: text is
/// kept as written, a PDF byte for byte, and pictures become PDF pages of their own pixels.
struct IngestedDocument: Sendable {
    enum Content: Sendable {
        case text(String)
        case pdf(Data)
    }

    var content: Content
    /// From the page heading, else the file name, else a dated placeholder such as "Scan Dec 1".
    var suggestedTitle: String
    var suggestedArtist: String?
    var fileName: String?
    /// PDF text layer or on-device recognition, pages separated by a form feed. For search and
    /// copy only; it never replaces `content`.
    var recognizedText: String?
    var pageCount: Int
}

extension IngestedDocument {
    static let pageSeparator = "\u{0C}"

    /// Capo, tuning and tempo lines found in the document, to offer as chips. Never applied here.
    var hints: IngestHints {
        switch content {
        case .text(let text): IngestHints(text: text)
        case .pdf: IngestHints(text: recognizedText ?? "")
        }
    }

    /// `recognizedText` one page at a time.
    var recognizedPages: [String] {
        recognizedText?.components(separatedBy: Self.pageSeparator) ?? []
    }
}

/// Why a file, drop or paste could not be brought in, in plain words.
enum IngestError: LocalizedError, Equatable {
    case unsupported, empty, unreadable, damagedPDF, lockedPDF, appFormat, noText
    case nothingToPaste, mixedSelection, badImage, tooManyPages

    var errorDescription: String? {
        switch self {
        case .unsupported: "That file isn't a PDF, image or text file."
        case .empty: "That file is empty."
        case .unreadable: "That file couldn't be opened. Try it again."
        case .damagedPDF: "That PDF couldn't be read. It may be damaged."
        case .lockedPDF: "That PDF is locked with a password. Unlock it, then bring it in."
        case .appFormat: "That tab is in another app's own format. Export it as text or PDF first."
        case .noText: "That file has no tab text in it."
        case .nothingToPaste: "There's nothing on the clipboard to paste."
        case .mixedSelection: "Choose one tab, or several pictures of the same tab."
        case .badImage: "That picture couldn't be read."
        case .tooManyPages: "That's more than \(Ingest.maxPages) pages. Bring it in as a few smaller tabs."
        }
    }
}

/// Where a multi-step ingest has got to.
struct IngestProgress: Sendable, Equatable {
    /// 1-based page being read; 0 while the file is still being opened.
    var page: Int
    var pageCount: Int
    /// 0...1 across the whole job.
    var fraction: Double

    var label: String {
        guard page > 0 else { return "Opening" }
        return pageCount > 1 ? "Reading page \(page) of \(pageCount)" : "Reading the page"
    }
}

/// How an ingest reports progress and lets the user stop the reading early. Cancelling the
/// task abandons the document; `shouldStopReading` keeps it and returns what was read so far.
struct IngestOptions: Sendable {
    var recognizesText = true
    var progress: (@Sendable (IngestProgress) -> Void)?
    var shouldStopReading: (@Sendable () -> Bool)?

    static let standard = IngestOptions()
}
