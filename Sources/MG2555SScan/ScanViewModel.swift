import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ScanViewModel: ObservableObject {
    // GUESS: the MG2500 series is listed in SANE as 600 dpi max. 1200 may or may not work.
    static let resolutions = [75, 150, 300, 600]
    static let previewResolution = 75

    @Published var devices: [ScannerDevice] = []
    @Published var selectedDeviceID: String?
    @Published var resolution = 300
    @Published var mode: ColorMode = .color
    @Published var format: ExportFormat = .pdf
    @Published var jpegQuality = 0.85

    @Published var image: NSImage?
    @Published var imageIsPreview = false
    @Published var isBusy = false
    @Published var status = "Looking for scanners…"
    @Published var errorMessage: String?

    private var service: ScannerService?
    private var lastScanURL: URL?
    private var lastScanResolution = 300

    var selectedDevice: ScannerDevice? {
        devices.first { $0.id == selectedDeviceID }
    }

    var canSave: Bool { lastScanURL != nil && !imageIsPreview && !isBusy }

    func start() async {
        do {
            service = try ScannerService()
            await refreshDevices()
        } catch {
            show(error)
            status = "SANE is not installed."
        }
    }

    func refreshDevices() async {
        guard let service else { return }
        isBusy = true
        status = "Looking for scanners…"
        defer { isBusy = false }
        do {
            let found = try await service.listDevices()
            devices = found
            // Prefer a Canon PIXMA if there are several devices.
            if selectedDevice == nil {
                selectedDeviceID = (found.first { $0.description.localizedCaseInsensitiveContains("pixma") } ?? found.first)?.id
            }
            status = found.isEmpty ? "No scanner found." : "Ready."
            if found.isEmpty { show(ScannerError.noDevices) }
        } catch {
            show(error)
            status = "Could not list scanners."
        }
    }

    func preview() async {
        await performScan(resolution: Self.previewResolution, isPreview: true)
    }

    func scan() async {
        await performScan(resolution: resolution, isPreview: false)
    }

    private func performScan(resolution: Int, isPreview: Bool) async {
        guard let service, let device = selectedDevice else {
            show(ScannerError.noDevices)
            return
        }
        isBusy = true
        status = isPreview ? "Scanning preview…" : "Scanning at \(resolution) dpi…"
        defer { isBusy = false }
        do {
            let url = try await service.scan(device: device, settings: ScanSettings(resolution: resolution, mode: mode))
            guard let img = NSImage(contentsOf: url) else { throw ExportError.unreadableImage }
            image = img
            imageIsPreview = isPreview
            if isPreview {
                try? FileManager.default.removeItem(at: url)
                status = "Preview ready. Press Scan for the full scan."
            } else {
                if let old = lastScanURL { try? FileManager.default.removeItem(at: old) }
                lastScanURL = url
                lastScanResolution = resolution
                status = "Scan ready to save."
            }
        } catch {
            show(error)
            status = "Scan failed."
        }
    }

    func save() {
        guard let scanURL = lastScanURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .pdf ? UTType.pdf : UTType.jpeg]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultFileName()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try Exporter.export(scan: scanURL, resolution: lastScanResolution, format: format,
                                jpegQuality: jpegQuality, to: destination)
            status = "Saved \(destination.lastPathComponent)."
        } catch {
            show(error)
        }
    }

    private func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Scan \(formatter.string(from: Date())).\(format.fileExtension)"
    }

    private func show(_ error: Error) {
        errorMessage = error.localizedDescription
    }
}
