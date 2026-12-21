// swift-tools-version: 6.2
import PackageDescription

// The OpenGL headers mark everything deprecated unless this is defined; the player draws through
// CAOpenGLLayer on purpose (libmpv's render API), so the warnings say nothing.
let silenceGL: [SwiftSetting] = [.unsafeFlags(["-Xcc", "-DGL_SILENCE_DEPRECATION"])]

let package = Package(
    name: "Harbor",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HarborKit", targets: ["HarborKit"]),
        .library(name: "HarborPlayer", targets: ["HarborPlayer"]),
        .library(name: "HarborUI", targets: ["HarborUI"]),
        .executable(name: "HarborApp", targets: ["HarborApp"]),
    ],
    targets: [
        // Rules and data. No SwiftUI and no AppKit, so all of it runs in tests.
        .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
        .target(name: "HarborKit", dependencies: ["CZlib"]),
        .testTarget(name: "HarborKitTests", dependencies: ["HarborKit"], resources: [.copy("Fixtures")]),

        // libmpv: the core on its own queue, the picture through the render API, state for SwiftUI.
        .systemLibrary(name: "CMpv", path: "Sources/CMpv", pkgConfig: "mpv", providers: [.brew(["mpv"])]),
        .target(name: "HarborPlayer", dependencies: ["CMpv", "HarborKit"], swiftSettings: silenceGL),
        .testTarget(name: "HarborPlayerTests", dependencies: ["HarborPlayer", "HarborKit"], resources: [.copy("Fixtures")]),
        // Plays a file in a window, to check the picture by eye: HarborPlayerDemo <file>.
        .executableTarget(name: "HarborPlayerDemo", dependencies: ["HarborPlayer"], swiftSettings: silenceGL),

        // The screens and the pieces they share; the app itself is only its entry, menus and window.
        .target(name: "HarborUI", dependencies: ["HarborKit", "HarborPlayer"], swiftSettings: silenceGL),
        .testTarget(name: "HarborUITests", dependencies: ["HarborUI", "HarborKit"]),
        .executableTarget(name: "HarborApp", dependencies: ["HarborUI"], swiftSettings: silenceGL),
    ]
)
