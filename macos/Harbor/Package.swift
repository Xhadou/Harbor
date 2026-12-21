// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Harbor",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HarborKit", targets: ["HarborKit"])],
    targets: [
        // Rules and data. No SwiftUI and no AppKit, so all of it runs in tests.
        .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
        .target(name: "HarborKit", dependencies: ["CZlib"]),
        .testTarget(name: "HarborKitTests", dependencies: ["HarborKit"], resources: [.copy("Fixtures")]),
    ]
)
