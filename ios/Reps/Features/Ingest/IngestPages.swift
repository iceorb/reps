import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture on its way to becoming a PDF page.
struct IngestPageImage: @unchecked Sendable {
    var image: CGImage
    /// Camera and photo formats are stored as JPEG; screenshots and graphics stay lossless when small.
    var isPhoto: Bool
}

/// Pictures in, PDF pages out. Pixels are never filtered, sharpened or thresholded: a page is
/// the picture itself, turned upright, scaled down only past `maxLongEdge`.
enum IngestPages {
    /// Longest edge kept, in pixels. A phone camera frame (4032) and a scanner page (about 3300)
    /// pass through at or near full size; only stitched panoramas and giant exports shrink.
    static let maxLongEdge = 4000
    /// JPEG quality for photos and scans. Text edges stay clean at this setting.
    static let jpegQuality = 0.85
    /// A screenshot or graphic is kept pixel-exact while its lossless size stays under this.
    static let losslessByteLimit = 3_000_000
    /// PDF page width in points for upright pages (US Letter), and for sideways ones.
    static let pageWidth: CGFloat = 612
    static let landscapePageWidth: CGFloat = 792

    static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .pdf)
    }

    /// Decodes a picture file (every frame of a multi-page TIFF, the first of an animation),
    /// applying its orientation and the size cap.
    static func images(from data: Data) throws -> [IngestPageImage] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw IngestError.badImage }
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        let lossless = [UTType.png, .gif, .bmp, .tiff].contains { type?.conforms(to: $0) == true }
        let frames = type?.conforms(to: .tiff) == true ? CGImageSourceGetCount(source) : min(1, CGImageSourceGetCount(source))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxLongEdge,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        let pages = (0..<frames).compactMap { CGImageSourceCreateThumbnailAtIndex(source, $0, options as CFDictionary) }
            .map { IngestPageImage(image: $0, isPhoto: !lossless) }
        guard !pages.isEmpty else { throw IngestError.badImage }
        return pages
    }

    /// Scales a picture down to the size cap; smaller pictures are returned as they are.
    static func capped(_ image: CGImage) -> CGImage {
        let longEdge = max(image.width, image.height)
        guard longEdge > maxLongEdge else { return image }
        let scale = CGFloat(maxLongEdge) / CGFloat(longEdge)
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        return redraw(image, size: size) ?? image
    }

    /// One PDF page per picture. `text`, when given, is laid over each page as invisible text
    /// at the place it was read, so the page can be searched, selected and copied; the picture
    /// is what is seen and printed.
    static func pdf(from pages: [IngestPageImage], text: [RecognizedPage] = []) throws -> Data {
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw IngestError.badImage }
        for (index, page) in pages.enumerated() {
            let image = page.image
            let width = image.width >= image.height * 5 / 4 ? landscapePageWidth : pageWidth
            var box = CGRect(x: 0, y: 0, width: width, height: (width * CGFloat(image.height) / CGFloat(max(1, image.width))).rounded())
            let info = [kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary
            context.beginPDFPage(info)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(box)
            context.interpolationQuality = .high
            context.draw(stored(page), in: box)
            if text.indices.contains(index) { drawTextLayer(text[index], in: box, context: context) }
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    /// The picture as the PDF will hold it: lossless when that is small, otherwise a JPEG whose
    /// compressed bytes are embedded as they are.
    private static func stored(_ page: IngestPageImage) -> CGImage {
        let opaque = flattened(page.image)
        if !page.isPhoto, let png = encode(opaque, as: .png, quality: 1), png.count <= losslessByteLimit { return opaque }
        guard let jpeg = encode(opaque, as: .jpeg, quality: jpegQuality), let provider = CGDataProvider(data: jpeg as CFData),
              let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return opaque }
        return image
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Drops an alpha channel onto white; opaque pictures are returned untouched.
    private static func flattened(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: return redraw(image, size: CGSize(width: image.width, height: image.height)) ?? image
        }
    }

    private static func redraw(_ image: CGImage, size: CGSize) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(origin: .zero, size: size)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        return context.makeImage()
    }

    private static func drawTextLayer(_ page: RecognizedPage, in box: CGRect, context: CGContext) {
        context.saveGState()
        context.setTextDrawingMode(.invisible)
        for line in page.lines where line.box.width > 0 && line.box.height > 0 {
            let height = line.box.height * box.height
            let font = CTFontCreateWithName("Helvetica" as CFString, max(2, height * 0.8), nil)
            let attributed = NSAttributedString(string: line.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            let typeset = CTLineCreateWithAttributedString(attributed)
            let width = CGFloat(CTLineGetTypographicBounds(typeset, nil, nil, nil))
            guard width > 0 else { continue }
            context.saveGState()
            context.translateBy(x: line.box.minX * box.width, y: (1 - line.box.maxY) * box.height + height * 0.2)
            context.scaleBy(x: line.box.width * box.width / width, y: 1)
            context.textPosition = .zero
            CTLineDraw(typeset, context)
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// Draws one PDF page to a bitmap for recognition, upright, `longEdge` pixels on its longer side.
    static func render(_ page: CGPDFPage, longEdge: CGFloat = 2200) -> CGImage? {
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let sideways = page.rotationAngle % 180 != 0
        let size = sideways ? CGSize(width: box.height, height: box.width) : box.size
        let scale = longEdge / max(size.width, size.height)
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
