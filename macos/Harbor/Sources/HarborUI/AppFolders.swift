import CryptoKit
import HarborKit
import ImageIO
import IOSurface
import SwiftUI

/// Where this app keeps its files: its own, never the released app's.
public enum AppPaths {
    /// The build's own id, which its settings, cache and Keychain items go by.
    public static let bundleId = Bundle.main.bundleIdentifier.flatMap { $0.hasPrefix("app.harbor.") ? $0 : nil } ?? "app.harbor.mac.native"

    /// A test's own folder, in place of the user's: an app made there keeps out of what the installed one has.
    nonisolated(unsafe) static var testFolder: URL?

    public static var caches: URL {
        let base = (testFolder?.appending(path: "Caches") ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]).appendingPathComponent(bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
}
