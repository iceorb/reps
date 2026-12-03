import CoreGraphics
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Turns whatever the user brings — a file, a drop, a paste, photos, a scan — into one
/// `IngestedDocument`. The original is the content; recognition only adds a name, searchable
/// text and hints beside it.
enum Ingest {
    /// Most pages one document may have when built from pictures.
    static let maxPages = 60
    /// Pages of a PDF without a text layer that are read; later pages are still imported.
    static let maxRecognizedPDFPages = 40

    static let textExtensions: Set<String> = ["txt", "tab", "text", "crd", "cho", "chopro", "chordpro", "asc", "md"]
    /// Tab editors' own formats, which need exporting first.
    static let appExtensions: Set<String> = ["gp", "gp3", "gp4", "gp5", "gpx", "gtp", "ptb", "tg", "tef", "mscz", "mscx", "musicxml", "mxl", "mid", "midi"]
    /// What the file picker and drop targets accept.
    static let importTypes: [UTType] = [.pdf, .image, .plainText, .text]
        + UTType.types(tag: "tab", tagClass: .filenameExtension, conformingTo: nil)
    static let dropTypes: [UTType] = [.pdf, .image, .plainText, .text, .fileURL]

    // MARK: Files

    /// A file from "Open in Reps", a drop, the Share sheet or the file picker.
    static func document(from url: URL) async throws -> IngestedDocument {
        try await document(from: url, options: .standard)
    }

    static func document(from url: URL, options: IngestOptions) async throws -> IngestedDocument {
        try await document(fromFile: read(url), fileName: url.lastPathComponent, options: options)
    }

    /// Several picked files: one tab of any kind, or pictures that become the pages of one tab.
    static func document(from urls: [URL], options: IngestOptions = .standard) async throws -> IngestedDocument {
        guard let first = urls.first else { throw IngestError.unreadable }
        guard urls.count > 1 else { return try await document(from: first, options: options) }
        let files = try urls.map { (data: try read($0), name: $0.lastPathComponent) }
        guard files.allSatisfy({ IngestPages.isImage($0.data) }) else { throw IngestError.mixedSelection }
        return try await document(fromImageFiles: files.map(\.data), fileName: files[0].name, placeholder: "Tab", options: options)
    }

    /// Reads a file that may live outside the sandbox or still be in iCloud.
    private static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var data: Data?
        var coordination: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { data = try? Data(contentsOf: $0) }
        guard let data else { throw IngestError.unreadable }
        return data
    }

    /// Bytes of unknown kind. The content decides (a PDF header, a decodable picture); the
    /// extension only settles what to call a file that is neither.
    static func document(fromFile data: Data, fileName: String?, placeholder: String = "Tab",
                         options: IngestOptions = .standard) async throws -> IngestedDocument {
        guard !data.isEmpty else { throw IngestError.empty }
        let ending = ((fileName ?? "") as NSString).pathExtension.lowercased()
        if data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            return try await document(fromPDF: data, fileName: fileName, placeholder: placeholder, options: options)
        }
        if ending == "pdf" { throw IngestError.damagedPDF }
        if IngestPages.isImage(data) {
            return try await document(fromImageFiles: [data], fileName: fileName, placeholder: placeholder, options: options)
        }
        let type = UTType(filenameExtension: ending)
        if type?.conforms(to: .image) == true { throw IngestError.badImage }
        if appExtensions.contains(ending) { throw IngestError.appFormat }
        guard ending.isEmpty || textExtensions.contains(ending) || type?.conforms(to: .text) == true else { throw IngestError.unsupported }
        return try document(fromText: IngestText.decode(data), fileName: fileName, placeholder: placeholder)
    }

    // MARK: Text

    /// Pasted or decoded text, kept as written apart from line endings.
    static func document(fromText raw: String, fileName: String? = nil, placeholder: String = "Pasted tab") throws -> IngestedDocument {
        let text = IngestText.normalizeLineEndings(raw)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IngestError.noText }
        let naming = IngestText.suggestion(heading: IngestText.naming(fromText: text), fileName: fileName, preferFileName: true)
        return IngestedDocument(content: .text(text), suggestedTitle: naming.title ?? IngestText.placeholderTitle(placeholder),
                                suggestedArtist: naming.artist, fileName: fileName, recognizedText: nil, pageCount: 1)
    }

    // MARK: PDF

    /// A PDF, stored byte for byte. Its text layer names it and feeds search; pages without one are read on device.
    static func document(fromPDF data: Data, fileName: String?, placeholder: String = "Tab",
                         options: IngestOptions = .standard) async throws -> IngestedDocument {
        guard let pdf = PDFDocument(data: data) else { throw IngestError.damagedPDF }
        if pdf.isLocked, !pdf.unlock(withPassword: "") { throw IngestError.lockedPDF }
        let count = pdf.pageCount
        guard count > 0 else { throw IngestError.damagedPDF }
        options.progress?(IngestProgress(page: 0, pageCount: count, fraction: 0))

        var texts = [String](repeating: "", count: count)
        var heading = IngestText.Naming()
        var stopped = !options.recognizesText
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = pdf.page(at: index) else { continue }
            let layer = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            texts[index] = layer
            if index == 0, hasRealText(layer) { heading = IngestText.naming(from: headingLines(of: page)) }
            guard !hasRealText(layer), !stopped, index < maxRecognizedPDFPages else { continue }
            if options.shouldStopReading?() == true { stopped = true; continue }
            options.progress?(IngestProgress(page: index + 1, pageCount: count, fraction: Double(index) / Double(count)))
            guard let image = page.pageRef.flatMap({ IngestPages.render($0) }) else { continue }
            let read = try await TextRecognizer.recognize(image) { fraction in
                options.progress?(IngestProgress(page: index + 1, pageCount: count, fraction: (Double(index) + fraction) / Double(count)))
            }
            if read.text.count > layer.count { texts[index] = read.text }
            if index == 0 { heading = IngestText.naming(from: read.headingLines) }
        }
        let naming = IngestText.suggestion(heading: heading, fileName: fileName)
        return IngestedDocument(content: .pdf(data), suggestedTitle: naming.title ?? IngestText.placeholderTitle(placeholder),
                                suggestedArtist: naming.artist, fileName: fileName, recognizedText: joined(texts), pageCount: count)
    }

    /// A stray watermark or page number is not a text layer.
    private static func hasRealText(_ text: String) -> Bool {
        text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count >= 24
    }

    /// Page lines with their font sizes, from the PDF's own text layer.
    private static func headingLines(of page: PDFPage) -> [IngestText.HeadingLine] {
        guard let attributed = page.attributedString else { return [] }
        let text = attributed.string as NSString
        var lines: [IngestText.HeadingLine] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { line, range, _, stop in
            guard let line, !line.trimmingCharacters(in: .whitespaces).isEmpty, range.length > 0 else { return }
            var size: CGFloat = 0
            attributed.enumerateAttribute(.font, in: range) { value, _, _ in
                guard let value else { return }
                // UIFont and NSFont are both toll-free bridged to CTFont.
                size = max(size, CTFontGetSize(value as! CTFont))
            }
            lines.append(IngestText.HeadingLine(text: line, size: Double(max(size, 1)), top: Double(lines.count) * 0.02))
            if lines.count >= 24 { stop.pointee = true }
        }
        return lines
    }

    private static func joined(_ pages: [String]) -> String? {
        pages.contains { !$0.isEmpty } ? pages.joined(separator: IngestedDocument.pageSeparator) : nil
    }

    // MARK: Pictures

    /// Picture files (photos, screenshots, a multi-page TIFF) as the pages of one PDF, in order.
    static func document(fromImageFiles files: [Data], fileName: String?, placeholder: String,
                         options: IngestOptions = .standard) async throws -> IngestedDocument {
        options.progress?(IngestProgress(page: 0, pageCount: files.count, fraction: 0))
        var pages: [IngestPageImage] = []
        for file in files {
            try Task.checkCancellation()
            pages += try IngestPages.images(from: file)
            guard pages.count <= maxPages else { throw IngestError.tooManyPages }
        }
        return try await document(fromPages: pages, fileName: fileName, placeholder: placeholder, options: options)
    }

    /// Decoded pictures (a camera scan) as the pages of one PDF.
    static func document(fromPages pages: [IngestPageImage], fileName: String?, placeholder: String,
                         options: IngestOptions = .standard) async throws -> IngestedDocument {
        guard !pages.isEmpty else { throw IngestError.badImage }
        guard pages.count <= maxPages else { throw IngestError.tooManyPages }
        var read: [RecognizedPage] = []
        if options.recognizesText {
            read = try await TextRecognizer.recognize(pages.map(\.image), shouldStop: options.shouldStopReading) { page, fraction in
                options.progress?(IngestProgress(page: page, pageCount: pages.count, fraction: fraction))
            }
        }
        try Task.checkCancellation()
        let data = try IngestPages.pdf(from: pages, text: read)
        let naming = IngestText.suggestion(heading: read.first.map { IngestText.naming(from: $0.headingLines) } ?? .init(), fileName: fileName)
        let texts = read.map(\.text) + Array(repeating: "", count: pages.count - read.count)
        return IngestedDocument(content: .pdf(data), suggestedTitle: naming.title ?? IngestText.placeholderTitle(placeholder),
                                suggestedArtist: naming.artist, fileName: pdfFileName(fileName), recognizedText: joined(texts),
                                pageCount: pages.count)
    }

    /// "IMG_2041.heic" → "IMG_2041.pdf": the stored file is a PDF of the picture.
    private static func pdfFileName(_ name: String?) -> String? {
        name.map { ($0 as NSString).deletingPathExtension + ".pdf" }
    }

    // MARK: Drops and pastes

    /// A drop or paste: several pictures become one tab; otherwise the first PDF, picture, file or text found.
    static func document(from providers: [NSItemProvider]) async throws -> IngestedDocument {
        try await document(from: providers, placeholder: "Tab", options: .standard)
    }

    static func document(from providers: [NSItemProvider], placeholder: String, options: IngestOptions) async throws -> IngestedDocument {
        guard !providers.isEmpty else { throw IngestError.nothingToPaste }
        let pictures = providers.filter { type(in: $0, conformingTo: .image) != nil && type(in: $0, conformingTo: .pdf) == nil }
        if pictures.count > 1, pictures.count == providers.count {
            var files: [Data] = []
            for provider in pictures {
                guard let type = type(in: provider, conformingTo: .image) else { continue }
                files.append(try await data(from: provider, type: type))
            }
            return try await document(fromImageFiles: files, fileName: fileName(of: pictures[0], type: .png), placeholder: placeholder, options: options)
        }
        var lastError = IngestError.unsupported
        for provider in providers {
            do { return try await document(from: provider, placeholder: placeholder, options: options) }
            catch let error as IngestError { lastError = error }
        }
        throw lastError
    }

    private static func document(from provider: NSItemProvider, placeholder: String, options: IngestOptions) async throws -> IngestedDocument {
        if let type = type(in: provider, conformingTo: .pdf) ?? type(in: provider, conformingTo: .image) {
            return try await document(fromFile: data(from: provider, type: type), fileName: fileName(of: provider, type: type),
                                      placeholder: placeholder, options: options)
        }
        if type(in: provider, conformingTo: .fileURL) != nil, let url = try? await fileURL(from: provider) {
            return try await document(from: url, options: options)
        }
        let named = provider.suggestedName?.isEmpty == false
        if named, let type = type(in: provider, conformingTo: .text) ?? type(in: provider, conformingTo: .data) {
            return try await document(fromFile: data(from: provider, type: type), fileName: fileName(of: provider, type: type),
                                      placeholder: placeholder, options: options)
        }
        if provider.canLoadObject(ofClass: NSString.self) {
            let text = try await string(from: provider)
            return try document(fromText: text, placeholder: placeholder == "Tab" ? "Pasted tab" : placeholder)
        }
        throw IngestError.unsupported
    }

    private static func type(in provider: NSItemProvider, conformingTo parent: UTType) -> UTType? {
        provider.registeredTypeIdentifiers.lazy.compactMap { UTType($0) }.first { $0.conforms(to: parent) }
    }

    private static func fileName(of provider: NSItemProvider, type: UTType) -> String? {
        guard let name = provider.suggestedName, !name.isEmpty else { return nil }
        guard (name as NSString).pathExtension.isEmpty, let ending = type.preferredFilenameExtension else { return name }
        return name + "." + ending
    }

    private static func data(from provider: NSItemProvider, type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                if let data, !data.isEmpty { continuation.resume(returning: data) } else { continuation.resume(throwing: IngestError.unreadable) }
            }
        }
    }

    private static func fileURL(from provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { value, _ in
                if let url = value as? URL, url.isFileURL { continuation.resume(returning: url) } else { continuation.resume(throwing: IngestError.unreadable) }
            }
        }
    }

    private static func string(from provider: NSItemProvider) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSString.self) { value, _ in
                if let text = value as? String { continuation.resume(returning: text) } else { continuation.resume(throwing: IngestError.nothingToPaste) }
            }
        }
    }
}
