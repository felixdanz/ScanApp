import SwiftUI

struct ContentView: View {
    @StateObject private var model = ScanViewModel()
    @State private var confirmLeaveMultiPage = false
    @State private var confirmClearPages = false

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 240, idealWidth: 260, maxWidth: 320)
            previewArea
                .frame(minWidth: 400)
        }
        .frame(minWidth: 720, minHeight: 520)
        .task { await model.start() }
        .task(id: model.selectedDeviceID) { await model.loadCapabilities() }
        .alert("Scanner problem", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog("Discard the scanned pages?", isPresented: $confirmLeaveMultiPage) {
            Button("Discard \(model.pages.count) Pages", role: .destructive) { model.setMultiPageMode(false) }
        } message: {
            Text("Leaving multi-page mode throws away pages you have not saved.")
        }
        .confirmationDialog("Clear all pages?", isPresented: $confirmClearPages) {
            Button("Clear \(model.pages.count) Pages", role: .destructive) { model.discardPages() }
        } message: {
            Text("This removes every scanned page so you can start a new document.")
        }
    }

    private var multiPageBinding: Binding<Bool> {
        Binding(
            get: { model.multiPageMode },
            set: { on in
                if !on && !model.pages.isEmpty {
                    confirmLeaveMultiPage = true
                } else {
                    model.setMultiPageMode(on)
                }
            }
        )
    }

    private var sidebar: some View {
        Form {
            Section("Scanner") {
                HStack {
                    Picker("Scanner", selection: $model.selectedDeviceID) {
                        if model.devices.isEmpty {
                            Text("None found").tag(String?.none)
                        }
                        ForEach(model.devices) { device in
                            Text(device.description).tag(Optional(device.id))
                        }
                    }
                    .labelsHidden()
                    .disabled(model.isBusy)
                    Button {
                        Task { await model.refreshDevices() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Look for scanners again")
                    .disabled(model.isBusy)
                }
            }

            Section("Scan settings") {
                Picker("Resolution", selection: $model.resolution) {
                    ForEach(model.capabilities.resolutions, id: \.self) { dpi in
                        Text("\(dpi) dpi").tag(dpi)
                    }
                }
                Picker("Color", selection: $model.mode) {
                    ForEach(model.capabilities.modes, id: \.self) { mode in
                        Text(ScannerCapabilities.label(forMode: mode)).tag(mode)
                    }
                }
            }

            Section {
                Toggle("Multi-page PDF", isOn: multiPageBinding)
                    .disabled(model.isBusy)
                if model.multiPageMode {
                    Text("Each scan becomes a page. Swap the page on the glass, press Scan again, then save them all as one PDF.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Area to save") {
                if let selection = model.selection {
                    LabeledContent("Size", value: Self.sizeText(selection.size))
                    LabeledContent("Rotation", value: Self.angleText(selection.angle))
                    HStack {
                        Button("Straighten") { model.straightenSelection() }
                            .disabled(selection.angle == 0)
                        Button("Whole Page") { model.clearSelection() }
                            .keyboardShortcut(.cancelAction)
                    }
                    Text("Drag inside to move, the dots to resize, the knob on top to rotate (Shift for 15° steps).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(model.multiPageMode
                         ? "Whole page. Drag on the scan to save only part of it. Each page keeps its own area."
                         : "Whole page. Drag on the scan or preview to save only part of it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Save as") {
                Picker("Format", selection: $model.format) {
                    ForEach(ExportFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(model.multiPageMode)
                LabeledContent("Quality") {
                    Slider(value: $model.jpegQuality, in: 0.4...1.0)
                }
            }

            Section {
                HStack {
                    Button("Preview") { Task { await model.preview() } }
                        .disabled(model.isBusy || model.selectedDevice == nil)
                    Button(model.multiPageMode ? "Scan Page \(model.pages.count + 1)" : "Scan") {
                        Task { await model.scan() }
                    }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isBusy || model.selectedDevice == nil)
                }
                Button(model.multiPageMode ? "Save PDF (\(model.pages.count) page\(model.pages.count == 1 ? "" : "s"))…" : "Save…") {
                    model.save()
                }
                .keyboardShortcut("s")
                .disabled(!model.canSave)
                if model.multiPageMode {
                    Button("Clear Pages…", role: .destructive) { confirmClearPages = true }
                        .disabled(model.pages.isEmpty || model.isBusy)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var previewArea: some View {
        HStack(spacing: 0) {
            imageArea
            if model.multiPageMode {
                Divider()
                pageList
                    .frame(width: 180)
            }
        }
    }

    /// The largest rectangle with the page's proportions that fits in `bounds`, centered.
    private static func fittedRect(for size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    private static func sizeText(_ size: CGSize) -> String {
        let mm = { (points: CGFloat) in Int((points / 72 * 25.4).rounded()) }
        return "\(mm(size.width)) × \(mm(size.height)) mm"
    }

    private static func angleText(_ radians: Double) -> String {
        String(format: "%.1f°", radians * 180 / .pi)
    }

    private var pageList: some View {
        VStack(spacing: 0) {
            Text("Pages (\(model.pages.count))")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Divider()
            if model.pages.isEmpty {
                Text("No pages yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $model.selectedPageID) {
                    ForEach(Array(model.pages.enumerated()), id: \.element.id) { index, page in
                        VStack(spacing: 4) {
                            Image(nsImage: page.thumbnail)
                                .resizable()
                                .interpolation(.medium)
                                .aspectRatio(contentMode: .fit)
                                .frame(maxHeight: 160)
                                .shadow(radius: 1)
                            Text("Page \(index + 1)")
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .tag(page.id)
                        .contextMenu {
                            Button("Move Up") { model.movePage(page.id, by: -1) }
                                .disabled(index == 0)
                            Button("Move Down") { model.movePage(page.id, by: 1) }
                                .disabled(index == model.pages.count - 1)
                            Divider()
                            Button("Delete Page", role: .destructive) { model.removePage(page.id) }
                        }
                    }
                    .onMove { model.movePages(from: $0, to: $1) }
                }
                .onDeleteCommand { model.removeSelectedPage() }
                Divider()
                Text("Drag to reorder. Right-click or press Delete to remove.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
        }
    }

    private var imageArea: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if let image = model.image {
                    GeometryReader { geo in
                        let pageSize = model.pageSize == .zero ? image.size : model.pageSize
                        let frame = Self.fittedRect(for: pageSize, in: CGRect(origin: .zero, size: geo.size).insetBy(dx: 20, dy: 20))
                        ZStack(alignment: .topLeading) {
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: frame.width, height: frame.height)
                                .shadow(radius: 4)
                                .offset(x: frame.minX, y: frame.minY)
                            SelectionOverlay(selection: $model.selection, pageSize: pageSize, imageFrame: frame)
                                .allowsHitTesting(!model.isBusy)
                        }
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("Put a page on the glass and press Preview or Scan.")
                            .foregroundStyle(.secondary)
                    }
                }
                if model.isBusy {
                    ProgressView()
                        .controlSize(.large)
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Divider()
            HStack {
                Text(model.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.image != nil && model.imageIsPreview {
                    Text("Preview (low resolution)")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}
