import Foundation
import HarborEngine
import HarborKit
import HarborPlayer

/// The film a player has open, as syncing its subtitles needs to know it.
struct SyncFilm: Equatable {
    /// What mpv was given: a link or a file on this Mac.
    var url: String
    var headers: [String: String] = [:]
    var title: TitleRef
    var videoId: String
    var season: Int?
    var episode: Int?
    /// How long it runs by its page, in minutes.
    var minutes: Double?
    var infoHash: String?
    var file: Int?
    var addon: String?
    /// The file's name, or what the source list calls it.
    var release: String?
    var size: Int?
    /// OpenSubtitles' hash of the file, where the add-on gave it.
    var hash: String?

    /// This film or episode from this source.
    var key: String { "\(title.id)|\(season ?? -1)|\(episode ?? -1)|\(url)" }
    var memoryKey: String { SubtitleMemory.media(title.id, season: season, episode: episode) }
    var streamKey: String? { SubtitleMemory.stream(infoHash: infoHash, file: file, addon: addon, title: release, size: size) }
}

/// All that syncing needs of a player: the film now open (nil while there is none) and mpv.
@MainActor
protocol SyncPlayer: AnyObject {
    var player: Player { get }
    var syncFilm: SyncFilm? { get }
}

extension Player {
    func subtitleDelay() async -> Double { await property("sub-delay").flatMap(Double.init) ?? 0 }
    func setSubtitleDelay(_ s: Double) { set("sub-delay", String(format: "%.3f", s)) }

    /// The stretches mpv has read and still holds.
    func heldRanges() async -> [ClosedRange<Double>] {
        guard let s = await property("demuxer-cache-state"), let o = try? JSON(parsing: s) else { return [] }
        return (o.object?["seekable-ranges"]?.array ?? []).compactMap { r in
            guard let a = r.object?["start"]?.looseDouble, let b = r.object?["end"]?.looseDouble, a.isFinite, b > a else { return nil }
            return a...b
        }
    }
}

extension AppModel {
    /// The Rust helpers, started when something first needs them; nil in a build without them.
    func subtitleEngine() -> Engine? {
        let engine = Engine.shared
        if engine.isRunning { return engine }
        guard Engine.isBuilt else { return nil }
        var c = Engine.Configuration(dataDirectory: URL.applicationSupportDirectory.appending(path: "\(AppPaths.bundleId)/engine"),
                                     cacheDirectory: AppPaths.caches.appending(path: "engine"), downloadDirectory: URL.downloadsDirectory.appending(path: "Harbor"))
        c.deferTorrents = true
        c.isolated = environment["HARBOR_DEV_ISOLATED"] != nil
        do { try engine.start(c) } catch {
            log.error("engine did not start: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return engine
    }

    var subtitleFolder: URL { URL.applicationSupportDirectory.appending(path: "\(AppPaths.bundleId)/harbor-subs/saved") }

    /// What the online sources are asked about a film.
    func subtitleQuery(_ f: SyncFilm, langs: [String]) -> SubtitleQuery {
        func of(_ p: String) -> String? { f.title.id.hasPrefix(p) ? String(f.title.id.dropFirst(p == "tt" ? 0 : p.count)) : nil }
        let imdb = of("tt") ?? (f.videoId.hasPrefix("tt") ? f.videoId.split(separator: ":").first.map(String.init) : nil)
        return SubtitleQuery(type: f.title.isMovie ? "movie" : "series", imdb: imdb, tmdb: of("tmdb:"), id: f.videoId, title: f.title.name,
                             year: f.title.releaseInfo.flatMap { Int($0.prefix(4)) }, season: f.season, episode: f.episode, langs: langs,
                             hash: f.hash, size: f.size.map(Int64.init), file: f.release)
    }

    /// The languages subtitles are wanted in, best first.
    var subtitleLangs: [String] { (setting("preferredSubLangs")?.array ?? []).compactMap(\.string).map(SubLang.normalize).filter { !$0.isEmpty } }

    private static let crowd = SyncCrowd.Memory(), hashes = SyncHash.Memory()

    var syncCrowd: SyncCrowd? { setting("subtitleAutoSyncCrowd")?.bool == false ? nil : SyncCrowd(settings: settings, http: subtitleHTTP, memory: Self.crowd) }

    func syncOutside(_ f: SyncFilm) -> SyncOutside {
        SyncOutside(prefs: SubtitleSourcePrefs(settings: settings, keys: subtitleKeys), online: onlineSubtitles, addons: subtitleAddons, download: subtitleDownload,
                    hash: subtitleKeys.openSubtitles.map { SyncHash(key: $0, http: subtitleHTTP, memory: Self.hashes) }, crowd: syncCrowd,
                    query: subtitleQuery(f, langs: subtitleLangs), film: ReleaseTags(f.release))
    }
}
