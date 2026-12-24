// swift-tools-version: 6.2
import PackageDescription

// Harbor for iPhone. The rules, the data and mpv's core are the Mac app's own files, by link: one
// copy, and the Mac package knows nothing of this one.
let package = Package(
    name: "HarborPhone",
    platforms: [.iOS("26.0")],
    products: [.library(name: "HarborPhone", targets: ["HarborPhone"])],
    dependencies: [.package(url: "https://github.com/mpvkit/MPVKit.git", exact: "1.1.1")],
    targets: [
        .systemLibrary(name: "CZlib"),
        // The Mac updater replaces its own app; a phone's apps can't.
        .target(name: "HarborKit", dependencies: ["CZlib"], exclude: ["Update/UpdateInstaller.swift"]),
        // libmpv under the name the shared files know it by.
        .target(name: "CMpv", dependencies: [.product(name: "MPVKit", package: "MPVKit")]),
        .target(name: "PhonePlayer", dependencies: ["CMpv", "HarborKit"]),
        .target(name: "HarborPhone", dependencies: ["HarborKit", "PhonePlayer"]),
    ]
)
