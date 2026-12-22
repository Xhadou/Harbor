import Foundation
import HarborKit

/// The folder mpv's disk cache writes into, when the profile has switched it on (disk_cache.rs):
/// the app's own, or one inside the folder that was chosen, never that folder itself.
enum DiskCacheFolder {
    /// Ready to write to and cleared of what an earlier run left; nil when it can't be used.
    static func ready(_ c: MpvTuning.DiskCache) -> String? {
        let folder: URL
        if c.folder.isEmpty {
            folder = AppPaths.caches.appending(path: "mpv-cache", directoryHint: .isDirectory)
        } else {
            guard c.folder.hasPrefix("/") else { return nil }
            folder = URL(filePath: c.folder).appending(path: "harbor-playback-cache", directoryHint: .isDirectory)
        }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        guard files.isWritableFile(atPath: folder.path(percentEncoded: false)) else {
            log.warning("the disk cache's folder cannot be written to")
            return nil
        }
        // mpv takes its file off the folder at once, so what is listed is from a run that crashed.
        let day = Date().addingTimeInterval(-86_400)
        for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])) ?? [] {
            let v = try? old.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            if v?.isRegularFile == true, (v?.contentModificationDate ?? .now) < day { try? files.removeItem(at: old) }
        }
        return folder.path(percentEncoded: false)
    }
}
