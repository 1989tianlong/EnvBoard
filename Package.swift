// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EnvBoard",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "EnvBoard",
            path: "Sources/EnvBoard"
        ),
    ]
)
