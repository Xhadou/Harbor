// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Harbor",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HarborKit", targets: ["HarborKit"])],
    targets: [
        // Rules and data. No SwiftUI and no AppKit, so all of it runs in tests.
        .target(name: "HarborKit"),
        .testTarget(name: "HarborKitTests", dependencies: ["HarborKit"], resources: [.copy("Fixtures")]),
    ]
)
