import AppKit
import PDFKit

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

enum Exporter {
    /// Writes the scanned PNG to `destination` as PDF or JPEG.
    /// `resolution` is the scan DPI, used so the PDF page has the real paper size.
    static func export(scan: URL, resolution: Int, format: ExportFormat, jpegQuality: Double, to destination: URL) throws {
        guard let data = try? Data(contentsOf: scan),
              let rep = NSBitmapImageRep(data: data) else {
            throw ExportError.unreadableImage
        }

        switch format {
        case .jpeg:
            guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: jpegQuality]) else {
                throw ExportError.encodingFailed
            }
            try jpeg.write(to: destination)

        case .pdf:
            // Size the image in points (1/72 inch) so the PDF page matches the paper.
            let points = NSSize(
                width: Double(rep.pixelsWide) * 72.0 / Double(resolution),
                height: Double(rep.pixelsHigh) * 72.0 / Double(resolution)
            )
            // Embed as JPEG to keep PDFs small; PNG-in-PDF of a 600 dpi color page is huge.
            let embedded: NSImage
            if let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: jpegQuality]),
               let img = NSImage(data: jpeg) {
                embedded = img
            } else {
                embedded = NSImage(size: points)
                embedded.addRepresentation(rep)
            }
            embedded.size = points

            guard let page = PDFPage(image: embedded) else { throw ExportError.encodingFailed }
            let document = PDFDocument()
            document.insert(page, at: 0)
            guard document.write(to: destination) else { throw ExportError.encodingFailed }
        }
    }
}
