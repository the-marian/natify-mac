// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Natify",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Natify",
            path: "Sources/Natify"
        )
    ]
)
