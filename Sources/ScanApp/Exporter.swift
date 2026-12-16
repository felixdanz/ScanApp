import AppKit
import CoreGraphics
import ImageIO

enum ExportFormat: String, CaseIterable, Identifiable {
    case pdf = "PDF"
    case jpeg = "JPEG"

    var id: String { rawValue }
    var fileExtension: String { self == .pdf ? "pdf" : "jpg" }
}

enum ExportError: LocalizedError {
    case unreadableImage
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "The scanned image could not be read."
        case .encodingFailed: return "The file could not be written."
        }
    }
}

/// One scanned image plus the DPI it was scanned at (needed for the real paper size).
struct ScanFile {
    let url: URL
    let resolution: Int
}

enum Exporter {
    /// Writes the scanned PNG to `destination` as PDF or JPEG.
    static func export(scan: URL, resolution: Int, format: ExportFormat, jpegQuality: Double, to destination: URL) throws {
        switch format {
        case .jpeg:
            let rep = try loadRep(scan)
            guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: jpegQuality]) else {
                throw ExportError.encodingFailed
            }
            try jpeg.write(to: destination)

        case .pdf:
            try exportPDF(pages: [ScanFile(url: scan, resolution: resolution)], jpegQuality: jpegQuality, to: destination)
        }
    }

    /// Writes several scans into one PDF, one page per scan, in the given order.
    /// Pages are written one at a time, so a long document does not need all images in memory.
    static func exportPDF(pages: [ScanFile], jpegQuality: Double, to destination: URL) throws {
        guard !pages.isEmpty,
              let context = CGContext(destination as CFURL, mediaBox: nil, nil) else {
            throw ExportError.encodingFailed
        }
        do {
            for page in pages {
                try autoreleasepool {
                    let rep = try loadRep(page.url)
                    // Size the page in points (1/72 inch) so it matches the paper.
                    var box = CGRect(
                        x: 0, y: 0,
                        width: Double(rep.pixelsWide) * 72.0 / Double(page.resolution),
                        height: Double(rep.pixelsHigh) * 72.0 / Double(page.resolution)
                    )
                    // Embed as JPEG to keep PDFs small; PNG-in-PDF of a 600 dpi color page is huge.
                    // A CGImage decoded from JPEG data is usually passed through to the PDF as-is.
                    let image = jpegImage(from: rep, quality: jpegQuality) ?? rep.cgImage
                    guard let image else { throw ExportError.encodingFailed }
                    context.beginPage(mediaBox: &box)
                    context.interpolationQuality = .high
                    context.draw(image, in: box)
                    context.endPage()
                }
            }
            context.closePDF()
        } catch {
            context.closePDF()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// A small preview image for the page list, without decoding the full scan into memory.
    static func thumbnail(for url: URL, maxPixelSize: Int = 400) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private static func loadRep(_ url: URL) throws -> NSBitmapImageRep {
        guard let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) else {
            throw ExportError.unreadableImage
        }
        return rep
    }

    private static func jpegImage(from rep: NSBitmapImageRep, quality: Double) -> CGImage? {
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]),
              let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
