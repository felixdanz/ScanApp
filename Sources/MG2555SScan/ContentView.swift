import SwiftUI

struct ContentView: View {
    @StateObject private var model = ScanViewModel()

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 240, idealWidth: 260, maxWidth: 320)
            previewArea
                .frame(minWidth: 400)
        }
        .frame(minWidth: 720, minHeight: 520)
        .task { await model.start() }
        .alert("Scanner problem", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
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
                    ForEach(ScanViewModel.resolutions, id: \.self) { dpi in
                        Text("\(dpi) dpi").tag(dpi)
                    }
                }
                Picker("Color", selection: $model.mode) {
                    ForEach(ColorMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }

            Section("Save as") {
                Picker("Format", selection: $model.format) {
                    ForEach(ExportFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent("Quality") {
                    Slider(value: $model.jpegQuality, in: 0.4...1.0)
                }
            }

            Section {
                HStack {
                    Button("Preview") { Task { await model.preview() } }
                        .disabled(model.isBusy || model.selectedDevice == nil)
                    Button("Scan") { Task { await model.scan() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isBusy || model.selectedDevice == nil)
                }
                Button("Save…") { model.save() }
                    .keyboardShortcut("s")
                    .disabled(!model.canSave)
            }
        }
        .formStyle(.grouped)
    }

    private var previewArea: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if let image = model.image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .shadow(radius: 4)
                        .padding(20)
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
