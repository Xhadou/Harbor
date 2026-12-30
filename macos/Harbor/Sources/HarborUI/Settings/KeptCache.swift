import HarborKit
import SwiftUI

/// What this Mac keeps to be quick, by what it is for. All of it is made again as it is needed.
enum KeptCache: CaseIterable {
    case pages, pictures, temporary

    private static let pageFolders = ["people", "ids", "anime-names", "addon-directory", "addon-stars", "lists", "library", "tvdb", "fillers", "awards", "adaptations", "anime-picks", "anime-entries",
                                      "pmdb", "continue-facts", "card-scores", "portraits", "sports", "guides"]

    /// Left out: what the torrent engine keeps, which has its own button and its own limits.
    var places: [URL] {
        let all = AppPaths.caches
        switch self {
        case .pages:
            let homes = ((try? FileManager.default.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).filter { ($0.lastPathComponent.hasPrefix("home-") || $0.lastPathComponent == "live-titles.json") && $0.pathExtension == "json" }
            return Self.pageFolders.map { all.appending(path: $0, directoryHint: .isDirectory) } + homes
        // The phone's Search has pictures of its own making, and beside them which is whose.
        case .pictures: return ["images", "kind-pictures", "kinds", "FilmPictures"].map { all.appending(path: $0, directoryHint: .isDirectory) }
        case .temporary: return ["subtitles", "update", "mpv-cache"].map { all.appending(path: $0, directoryHint: .isDirectory) }
        }
    }

    struct Size: Equatable, Sendable { var bytes = 0, files = 0 }

    func size() -> Size { Self.size(of: files()) }

    static func size(of files: [URL]) -> Size {
        var out = Size()
        for file in files {
            out.bytes += (try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
            out.files += 1
        }
        return out
    }

    /// The files go, their folders stay: what keeps them holds on to those.
    func clear() -> Bool {
        var ok = true
        for file in files() { do { try FileManager.default.removeItem(at: file) } catch CocoaError.fileNoSuchFile {} catch { ok = false } }
        if self == .pages { URLCache.shared.removeAllCachedResponses() }
        return ok
    }

    private func files() -> [URL] { Self.files(in: places) }

    static func files(in places: [URL]) -> [URL] {
        places.flatMap { place -> [URL] in
            guard place.hasDirectoryPath else { return [place] }
            guard let all = FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey]) else { return [] }
            return all.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        }
    }
}
