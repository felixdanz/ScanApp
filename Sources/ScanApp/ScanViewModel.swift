import AppKit
import Foundation
import UniformTypeIdentifiers

/// One page of a multi-page document.
struct ScannedPage: Identifiable {
    let id = UUID()
    var file: ScanFile
    let thumbnail: NSImage
}

@MainActor
final class ScanViewModel: ObservableObject {
    private static let lastDeviceKey = "lastDeviceID"

    @Published var devices: [ScannerDevice] = []
    @Published var selectedDeviceID: String? {
        didSet {
            if let selectedDeviceID { UserDefaults.standard.set(selectedDeviceID, forKey: Self.lastDeviceKey) }
        }
    }
    /// What the selected scanner supports; drives the resolution and color pickers.
    @Published private(set) var capabilities = ScannerCapabilities.fallback
    @Published var resolution = 300
    @Published var mode = "Color"
    @Published var format: ExportFormat = .pdf
    @Published var jpegQuality = 0.85

    @Published var image: NSImage?
    /// Size of the shown scan in points (1/72 inch), so the selection can be placed on it.
    @Published private(set) var pageSize: CGSize = .zero
    /// The area to save. Kept in page points, so a selection drawn on the preview
    /// carries over to the next scan. In multi-page mode each page keeps its own.
    @Published var selection: CropSelection? {
        didSet { storeSelectionOnSelectedPage() }
    }
    @Published var imageIsPreview = false
    @Published var isBusy = false
    @Published var status = "Looking for scanners…"
    @Published var errorMessage: String?

    // Multi-page mode: every full scan is added as a page; Save writes them all into one PDF.
    @Published private(set) var multiPageMode = false
    @Published private(set) var pages: [ScannedPage] = []
    @Published var selectedPageID: UUID? {
        didSet { showSelectedPage() }
    }

    private var service: ScannerService?
    private var lastScanURL: URL?
    private var lastScanResolution = 300
    private var capabilitiesDeviceID: String?

    /// Lowest supported resolution at or above 75 dpi, for quick previews.
    private var previewResolution: Int {
        capabilities.resolutions.first { $0 >= 75 } ?? capabilities.resolutions.first ?? 75
    }

    var selectedDevice: ScannerDevice? {
        devices.first { $0.id == selectedDeviceID }
    }

    var canSave: Bool {
        if multiPageMode { return !pages.isEmpty && !isBusy }
        return lastScanURL != nil && !imageIsPreview && !isBusy
    }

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
            // Keep the current choice, else the scanner used last time, else the first one.
            if selectedDevice == nil {
                let last = UserDefaults.standard.string(forKey: Self.lastDeviceKey)
                selectedDeviceID = (found.first { $0.id == last } ?? found.first)?.id
            }
            status = found.isEmpty ? "No scanner found." : "Ready."
            if found.isEmpty { show(ScannerError.noDevices) }
        } catch {
            show(error)
            status = "Could not list scanners."
        }
    }

    /// Reads the selected scanner's resolutions and modes, once per device.
    func loadCapabilities() async {
        guard let service, let device = selectedDevice, device.id != capabilitiesDeviceID, !isBusy else { return }
        isBusy = true
        status = "Reading scanner options…"
        defer { isBusy = false }
        let caps = await service.capabilities(of: device)
        guard selectedDeviceID == device.id else { return } // selection changed meanwhile
        capabilities = caps
        capabilitiesDeviceID = device.id
        if !caps.resolutions.contains(resolution) {
            // Closest supported value to 300 dpi.
            resolution = caps.resolutions.min { abs($0 - 300) < abs($1 - 300) } ?? resolution
        }
        if !caps.modes.contains(mode) {
            mode = caps.modes.first { ScannerCapabilities.label(forMode: $0) == "Color" } ?? caps.modes.first ?? mode
        }
        status = "Ready."
    }

    func preview() async {
        await performScan(resolution: previewResolution, isPreview: true)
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
            display(img, resolution: resolution)
            imageIsPreview = isPreview
            if isPreview {
                try? FileManager.default.removeItem(at: url)
                status = selection == nil
                    ? "Preview ready. Drag on it to pick an area, or press Scan for the full scan."
                    : "Preview ready. Press Scan; only the selected area will be saved."
            } else if multiPageMode {
                guard let thumb = Exporter.thumbnail(for: url) else { throw ExportError.unreadableImage }
                let page = ScannedPage(file: ScanFile(url: url, resolution: resolution, crop: selection), thumbnail: thumb)
                pages.append(page)
                selectedPageID = page.id
                status = "Page \(pages.count) added. Put the next page on the glass and press Scan."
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
        if multiPageMode {
            saveMultiPage()
            return
        }
        guard let scanURL = lastScanURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == .pdf ? UTType.pdf : UTType.jpeg]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultFileName()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let file = ScanFile(url: scanURL, resolution: lastScanResolution, crop: selection)
            try Exporter.export(file, format: format, jpegQuality: jpegQuality, to: destination)
            status = "Saved \(destination.lastPathComponent)\(selection == nil ? "" : " (selected area)")."
        } catch {
            show(error)
        }
    }

    // MARK: - Multi-page mode

    func setMultiPageMode(_ on: Bool) {
        guard on != multiPageMode else { return }
        if !on { discardPages() }
        multiPageMode = on
        if on, let carried = carryOverCurrentScan() {
            pages = [carried]
            selectedPageID = carried.id
            status = "Page 1 added from your last scan. Put the next page on the glass and press Scan."
            return
        }
        image = nil
        imageIsPreview = false
        status = on ? "Multi-page: put the first page on the glass and press Scan." : "Ready."
    }

    /// When entering multi-page mode, turns the single scan on screen into page 1.
    /// The page takes over the scan's temporary file. A scan hidden behind a newer
    /// preview is not carried over; its file is deleted so it can't be saved later by mistake.
    private func carryOverCurrentScan() -> ScannedPage? {
        guard let url = lastScanURL else { return nil }
        lastScanURL = nil
        guard !imageIsPreview, image != nil, let thumb = Exporter.thumbnail(for: url) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return ScannedPage(file: ScanFile(url: url, resolution: lastScanResolution, crop: selection), thumbnail: thumb)
    }

    /// Deletes all collected pages and their temporary files.
    func discardPages() {
        for page in pages { try? FileManager.default.removeItem(at: page.file.url) }
        pages = []
        selectedPageID = nil
        if multiPageMode {
            image = nil
            status = "Pages cleared. Put the first page on the glass and press Scan."
        }
    }

    func removePage(_ id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let removed = pages.remove(at: index)
        try? FileManager.default.removeItem(at: removed.file.url)
        if selectedPageID == id {
            selectedPageID = pages.isEmpty ? nil : pages[min(index, pages.count - 1)].id
            if pages.isEmpty { image = nil }
        }
        status = pages.isEmpty ? "No pages yet." : "\(pages.count) page\(pages.count == 1 ? "" : "s")."
    }

    func removeSelectedPage() {
        if let id = selectedPageID { removePage(id) }
    }

    func movePages(from offsets: IndexSet, to destination: Int) {
        pages.move(fromOffsets: offsets, toOffset: destination)
    }

    func movePage(_ id: UUID, by delta: Int) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard pages.indices.contains(target) else { return }
        pages.swapAt(index, target)
    }

    private func showSelectedPage() {
        guard let id = selectedPageID, let page = pages.first(where: { $0.id == id }) else { return }
        if let img = NSImage(contentsOf: page.file.url) {
            display(img, resolution: page.file.resolution)
        } else {
            image = nil
        }
        imageIsPreview = false
        selection = page.file.crop
    }

    /// Keeps the selected page's crop in step with what the user draws.
    /// A selection drawn on a preview is meant for the next scan, not the selected page.
    private func storeSelectionOnSelectedPage() {
        guard multiPageMode, !imageIsPreview, let id = selectedPageID,
              let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].file.crop != selection else { return }
        pages[index].file.crop = selection
    }

    // MARK: - Selection

    func clearSelection() {
        selection = nil
    }

    func straightenSelection() {
        selection?.angle = 0
    }

    /// Shows a scan and works out its paper size from its pixel size and resolution.
    private func display(_ img: NSImage, resolution: Int) {
        image = img
        let pixels = img.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
        if let pixels, pixels.width > 0, pixels.height > 0, resolution > 0 {
            pageSize = CGSize(width: pixels.width * 72 / CGFloat(resolution),
                              height: pixels.height * 72 / CGFloat(resolution))
        } else {
            pageSize = img.size
        }
    }

    private func saveMultiPage() {
        guard !pages.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultFileName(ext: "pdf")
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try Exporter.exportPDF(pages: pages.map(\.file), jpegQuality: jpegQuality, to: destination)
            status = "Saved \(destination.lastPathComponent) (\(pages.count) page\(pages.count == 1 ? "" : "s"))."
        } catch {
            show(error)
        }
    }

    private func defaultFileName(ext: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Scan \(formatter.string(from: Date())).\(ext)"
    }

    private func defaultFileName() -> String {
        defaultFileName(ext: format.fileExtension)
    }

    private func show(_ error: Error) {
        errorMessage = error.localizedDescription
    }
}
