// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Natify",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Sparkle powers in-place auto-updates. It's added only to the `Natify`
        // executable target below (not NatifyCore), so the framework never has
        // to be linked into NatifyCoreTests / `swift test`.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(
            name: "NatifyCore",
            path: "Sources/NatifyCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Natify",
            dependencies: [
                "NatifyCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/Natify",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // build.sh embeds Sparkle.framework in Contents/Frameworks; the
            // rpath lets the executable resolve it there at launch.
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "NatifyCoreTests",
            dependencies: ["NatifyCore"],
            path: "Tests/NatifyCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
