import Foundation
import UniformTypeIdentifiers

/// A tab ready to import: pasted or file text, or a PDF.
enum TabImportSource: Equatable {
    case text(String, fileName: String?)
    case pdf(Data, fileName: String?)

    var fileName: String? {
        switch self {
        case .text(_, let name), .pdf(_, let name): name
        }
    }
}

/// A tab in hand plus what is known about it, however it arrived.
struct ImportDraft: Equatable {
    var source: TabImportSource
    var suggestedTitle: String?
    var suggestedArtist: String?
    var pageCount: Int?
    /// Capo, tuning and tempo lines found in the tab, offered as chips; none is applied unasked.
    var hints: [IngestHints.Suggestion] = []
    /// What was read from a PDF or picture, kept beside the song so the shelf can search it.
    var recognizedText: String?

    /// A document from the ingest module, with its own title, artist and hint suggestions.
    init(_ document: IngestedDocument) {
        switch document.content {
        case .text(let text): source = .text(text, fileName: document.fileName)
        case .pdf(let data):
            source = .pdf(data, fileName: document.fileName)
            recognizedText = document.recognizedText
        }
        suggestedTitle = document.suggestedTitle.isEmpty ? nil : document.suggestedTitle
        suggestedArtist = document.suggestedArtist
        pageCount = document.pageCount
        hints = document.hints.suggestions
    }
}

/// Why an import cannot go ahead. Reading problems come from the ingest module, worded there.
enum TabImportError: LocalizedError, Equatable {
    case unsupported, emptyFile, notPDF
    case missingTitle, missingTab, saveFailed
    case other(String)

    var errorDescription: String? {
        switch self {
        case .other(let message): message
        case .unsupported: "Choose a TXT, TAB or PDF file."
        case .emptyFile: "This file is empty. Choose another tab."
        case .notPDF: "This file could not be read as a PDF."
        case .missingTitle: "Enter a song title."
        case .missingTab: "Choose a tab to import first."
        case .saveFailed: "The tab could not be saved. Try again."
        }
    }

    init(_ error: Error) {
        self = .other((error as? LocalizedError)?.errorDescription ?? IngestError.unreadable.errorDescription ?? "")
    }
}

enum TabImport {
    static let titleLimit = IngestText.titleLimit
    /// File kinds the sync inbox turns into songs.
    static let extensions = ["txt", "tab", "pdf"]

    /// Reads an inbox file's bytes; text is decoded by the ingest module's rules.
    static func load(data: Data, fileName: String) throws -> TabImportSource {
        let kind = (fileName as NSString).pathExtension.lowercased()
        guard extensions.contains(kind) else { throw TabImportError.unsupported }
        guard !data.isEmpty else { throw TabImportError.emptyFile }
        if kind == "pdf" {
            guard data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else { throw TabImportError.notPDF }
            return .pdf(data, fileName: fileName)
        }
        do { return .text(try IngestText.decode(data), fileName: fileName) }
        catch { throw TabImportError(error) }
    }

    /// "my_song.txt" → "my song" (web `generatedTitle`).
    static func title(fromFileName name: String) -> String {
        let base = (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        return String(base.trimmingCharacters(in: .whitespaces).prefix(titleLimit))
    }

    // MARK: Arrivals

    /// A draft from a drop or paste on the library screen or the import sheet.
    static func draft(from providers: [NSItemProvider], completion: @escaping @MainActor (Result<ImportDraft, TabImportError>) -> Void) {
        Task { @MainActor in
            do { completion(.success(ImportDraft(try await Ingest.document(from: providers)))) }
            catch { completion(.failure(TabImportError(error))) }
        }
    }

    /// A draft from a file opened in Reps: text, a PDF or a picture.
    static func draft(from url: URL, completion: @escaping @MainActor (Result<ImportDraft, TabImportError>) -> Void) {
        Task { @MainActor in
            do { completion(.success(ImportDraft(try await Ingest.document(from: url)))) }
            catch { completion(.failure(TabImportError(error))) }
        }
    }
}
