// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MG2555SScan",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MG2555SScan",
            path: "Sources/MG2555SScan"
        )
    ]
)
