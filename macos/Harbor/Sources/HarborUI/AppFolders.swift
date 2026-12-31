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

    /// Up to 1.3.0 the system's cache of answers was on for every request, and wrote keys and sign-ins to disk with
    /// them. What it left goes once. To be called before anything is asked for: from then on the files are open.
    public static func dropOldAnswers() { dropOldAnswers(in: caches, noted: .standard) }

    static func dropOldAnswers(in folder: URL, noted: UserDefaults) {
        let key = "answers.dropped"
        guard !noted.bool(forKey: key) else { return }
        for name in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData"] {
            let old = folder.appending(path: name)
            guard FileManager.default.fileExists(atPath: old.path) else { continue }
            do { try FileManager.default.removeItem(at: old) } catch { return }
        }
        noted.set(true, forKey: key)
    }
}
