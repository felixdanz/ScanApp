import Foundation

/// A scanner as reported by `scanimage -L`.
struct ScannerDevice: Identifiable, Hashable {
    let id: String          // SANE device name, e.g. "pixma:04A9176D_123456" or "airscan:e0:My Scanner"
    let description: String // e.g. "CANON Canon PIXMA MG2500 Series multi-function peripheral"
}

/// What a scanner supports, read from `scanimage -A`.
struct ScannerCapabilities: Equatable {
    var resolutions: [Int]
    var modes: [String] // SANE mode names, passed to --mode as-is

    /// Used when the device's options can't be read.
    static let fallback = ScannerCapabilities(resolutions: [75, 150, 300, 600], modes: ["Color", "Gray", "Lineart"])

    /// Values offered when the device reports a resolution range instead of a list.
    private static let commonResolutions = [75, 100, 150, 200, 300, 400, 600, 1200, 2400, 4800]

    /// Parses `scanimage -A` output. Handles lists ("75|150|300dpi") and ranges ("50..1200dpi").
    static func parse(_ output: String) -> ScannerCapabilities {
        var result = fallback
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let values = optionValues(line, option: "--resolution") {
                let parsed = parseResolutions(values)
                if !parsed.isEmpty { result.resolutions = parsed }
            } else if let values = optionValues(line, option: "--mode") {
                let modes = values.split(separator: "|").map(String.init)
                    .filter { !$0.isEmpty && $0 != "auto" }
                if !modes.isEmpty { result.modes = modes }
            }
        }
        return result
    }

    /// For a line like `--mode auto|Color|Gray [Color]`, returns `auto|Color|Gray`.
    private static func optionValues(_ line: String, option: String) -> String? {
        guard line.hasPrefix(option + " ") else { return nil }
        var values = String(line.dropFirst(option.count + 1))
        if let bracket = values.range(of: " [", options: .backwards) {
            values = String(values[..<bracket.lowerBound])
        }
        return values.trimmingCharacters(in: .whitespaces)
    }

    private static func parseResolutions(_ values: String) -> [Int] {
        // Drop the unit and any "(in steps of N)" note.
        var text = values
        if let paren = text.firstIndex(of: "(") { text = String(text[..<paren]) }
        text = text.replacingOccurrences(of: "dpi", with: "").trimmingCharacters(in: .whitespaces)

        if let range = text.range(of: "..") {
            let low = Int(text[..<range.lowerBound].split(separator: "|").last ?? "") ?? 0
            let high = Int(text[range.upperBound...].trimmingCharacters(in: .whitespaces)) ?? 0
            guard low > 0, high >= low else { return [] }
            return commonResolutions.filter { $0 >= low && $0 <= high }
        }
        let list = text.split(separator: "|").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return Array(Set(list)).sorted()
    }

    /// A friendlier label for the common SANE mode names.
    static func label(forMode mode: String) -> String {
        switch mode.lowercased() {
        case "color": return "Color"
        case "gray", "grey", "grayscale": return "Grayscale"
        case "lineart", "binary", "black & white": return "Black & white"
        default: return mode
        }
    }
}

struct ScanSettings {
    var resolution: Int
    var mode: String
}

enum ScannerError: LocalizedError {
    case scanimageNotFound
    case noDevices
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .scanimageNotFound:
            return "Could not find the scanimage tool. Install SANE with: brew install sane-backends"
        case .noDevices:
            return "No scanner found. Check that the scanner is on and connected, then press Refresh."
        case .failed(let message):
            return message
        }
    }
}

/// Talks to the scanner by running Homebrew's `scanimage` command.
struct ScannerService {
    /// GUI apps don't get the shell's PATH, so look in the usual Homebrew locations.
    static let candidatePaths = [
        "/opt/homebrew/bin/scanimage", // Apple Silicon Homebrew
        "/usr/local/bin/scanimage",    // Intel Homebrew
        "/opt/local/bin/scanimage"     // MacPorts
    ]

    let scanimagePath: String

    init() throws {
        guard let path = Self.candidatePaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ScannerError.scanimageNotFound
        }
        scanimagePath = path
    }

    /// Lists scanners. Uses a machine-readable format string so parsing is reliable.
    func listDevices() async throws -> [ScannerDevice] {
        let result = try await run(["-f", "%d\t%v %m %t%n"])
        guard result.status == 0 else {
            throw ScannerError.failed("scanimage -L failed: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        let devices = result.stdout
            .split(separator: "\n")
            .compactMap { line -> ScannerDevice? in
                let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                guard let name = parts.first, !name.isEmpty else { return nil }
                return ScannerDevice(id: name, description: parts.count > 1 ? parts[1] : name)
            }
        return devices
    }

    /// Reads the device's supported resolutions and modes. Falls back to common values on failure.
    func capabilities(of device: ScannerDevice) async -> ScannerCapabilities {
        guard let result = try? await run(["--device-name=\(device.id)", "-A"]), result.status == 0 else {
            return .fallback
        }
        return ScannerCapabilities.parse(result.stdout)
    }

    /// Scans the whole flatbed into a PNG file and returns its URL.
    func scan(device: ScannerDevice, settings: ScanSettings) async throws -> URL {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("scan-\(UUID().uuidString).png")
        let args = [
            "--device-name=\(device.id)",
            "--mode", settings.mode,
            "--resolution", String(settings.resolution),
            "--format=png",
            "--output-file=\(output.path)"
        ]
        let result = try await run(args)
        guard result.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ScannerError.failed(message.isEmpty ? "Scan failed (exit code \(result.status))." : message)
        }
        return output
    }

    // MARK: - Process helper

    struct RunResult {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private func run(_ arguments: [String]) async throws -> RunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scanimagePath)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        // Drain both pipes while the process runs so a full buffer can't block it.
        let collector = OutputCollector()
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            collector.appendOut(handle.availableData)
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            collector.appendErr(handle.availableData)
        }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                collector.appendOut(outPipe.fileHandleForReading.readDataToEndOfFile())
                collector.appendErr(errPipe.fileHandleForReading.readDataToEndOfFile())
                let (out, err) = collector.strings()
                continuation.resume(returning: RunResult(status: proc.terminationStatus, stdout: out, stderr: err))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

/// Thread-safe buffer for process output.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    func appendOut(_ data: Data) { lock.lock(); out.append(data); lock.unlock() }
    func appendErr(_ data: Data) { lock.lock(); err.append(data); lock.unlock() }
    func strings() -> (String, String) {
        lock.lock(); defer { lock.unlock() }
        return (String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self))
    }
}
