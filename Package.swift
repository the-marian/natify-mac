// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Natify",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "NatifyCore",
            path: "Sources/NatifyCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Natify",
            dependencies: ["NatifyCore"],
            path: "Sources/Natify",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "NatifyCoreTests",
            dependencies: ["NatifyCore"],
            path: "Tests/NatifyCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
