// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ScanApp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ScanApp",
            path: "Sources/ScanApp"
        )
    ]
)
