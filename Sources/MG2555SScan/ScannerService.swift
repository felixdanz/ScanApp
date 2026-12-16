import Foundation

/// A scanner as reported by `scanimage -L`.
struct ScannerDevice: Identifiable, Hashable {
    let id: String          // SANE device name, e.g. "pixma:04A9176D_123456"
    let description: String // e.g. "CANON Canon PIXMA MG2500 Series multi-function peripheral"
}

enum ColorMode: String, CaseIterable, Identifiable {
    // GUESS: these are the mode names the SANE pixma backend uses. Confirm with
    // `scanimage -d <device> -A` once the scanner is detected.
    case color = "Color"
    case gray = "Gray"
    case lineart = "Lineart"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .color: return "Color"
        case .gray: return "Grayscale"
        case .lineart: return "Black & white"
        }
    }
}

struct ScanSettings {
    var resolution: Int
    var mode: ColorMode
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
            return "No scanner found. Check that the printer is on and connected by USB, then press Refresh."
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

    /// Scans the whole flatbed into a PNG file and returns its URL.
    func scan(device: ScannerDevice, settings: ScanSettings) async throws -> URL {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("mg2555s-scan-\(UUID().uuidString).png")
        let args = [
            "--device-name=\(device.id)",
            "--mode", settings.mode.rawValue,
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
