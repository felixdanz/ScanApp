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
    /// The part of the page to save; nil saves the whole page.
    var crop: CropSelection? = nil
}

enum Exporter {
    /// Writes the scan (or its selected area) to `destination` as PDF or JPEG.
    static func export(_ file: ScanFile, format: ExportFormat, jpegQuality: Double, to destination: URL) throws {
        switch format {
        case .jpeg:
            let rep = try loadRep(file)
            guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: jpegQuality]) else {
                throw ExportError.encodingFailed
            }
            try jpeg.write(to: destination)

        case .pdf:
            try exportPDF(pages: [file], jpegQuality: jpegQuality, to: destination)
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
                    let rep = try loadRep(page)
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

    /// Loads a scan, cut down to its selected area if it has one.
    private static func loadRep(_ file: ScanFile) throws -> NSBitmapImageRep {
        let rep = try loadRep(file.url)
        guard let selection = file.crop else { return rep }
        guard let source = rep.cgImage else { throw ExportError.unreadableImage }
        return NSBitmapImageRep(cgImage: try crop(source, to: selection, resolution: file.resolution))
    }

    /// Cuts the (possibly rotated) selection out of the scan and turns it upright.
    /// The result keeps the scan's resolution. Parts of the selection that stick out
    /// past the edge of the scan come out white.
    static func crop(_ image: CGImage, to selection: CropSelection, resolution: Int) throws -> CGImage {
        let k = CGFloat(resolution) / 72 // pixels per point
        let width = max(1, Int((selection.size.width * k).rounded()))
        let height = max(1, Int((selection.size.height * k).rounded()))
        let center = CGPoint(x: selection.center.x * k, y: selection.center.y * k)

        // Not rotated and fully on the page: cut the pixels out directly, no resampling.
        if selection.angle == 0 {
            let rect = CGRect(x: (center.x - CGFloat(width) / 2).rounded(),
                              y: (center.y - CGFloat(height) / 2).rounded(),
                              width: CGFloat(width), height: CGFloat(height))
            if CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(rect),
               let cropped = image.cropping(to: rect) {
                return cropped
            }
        }

        let gray = image.colorSpace?.model == .monochrome
        let space: CGColorSpace? = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)
        guard let space,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue
                                                       : CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ExportError.encodingFailed
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high

        // Work with y pointing down, like the selection does.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        // Map the selection's center to the middle of the output and undo its rotation.
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        context.rotate(by: -CGFloat(selection.angle))
        context.translateBy(x: -center.x, y: -center.y)
        // CGContext.draw expects y up; flip locally so the scan is not drawn upside down.
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        guard let result = context.makeImage() else { throw ExportError.encodingFailed }
        return result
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
