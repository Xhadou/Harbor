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
    /// How subtitle sites count an anime's episode, once that was looked up.
    var numbers: AnimeNumbers?
    /// A home server's copy, by the name that may be kept: its link holds the way in.
    var home: String?

    /// Its number as subtitles count; an anime's own numbering is another.
    var counted: (season: Int?, episode: Int?) { videoId.contains(/^(kitsu|mal|anilist|anidb):/) ? (numbers?.season, numbers?.episode) : (season, episode) }
    var tags: ReleaseTags { ReleaseTags(release, season: counted.season, episode: counted.episode) }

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
    func subtitleEngine() -> Engine? { extras.engine() }

    /// Where a timing the viewer saved stays.
    var savedSubtitles: URL { AppPaths.support.appending(path: "harbor-subs/saved") }

    /// What the online sources are asked about a film.
    func subtitleQuery(_ f: SyncFilm, langs: [String]) -> SubtitleQuery {
        // A file or a cloud entry nobody has recognised only goes by its name.
        let own = LocalFile.isOwnId(f.title.id) || Self.isCloudFile(f.title.id)
        let all = own ? [] : ids(f.title), tmdb = all.first { $0.hasPrefix("tmdb:") }.flatMap { $0.split(separator: ":").last.map(String.init) }
        let n = f.numbers, imdb = n?.imdb ?? all.first { $0.hasPrefix("tt") } ?? (f.videoId.hasPrefix("tt") ? f.videoId.split(separator: ":").first.map(String.init) : nil)
        // An add-on that only knows IMDb's ids is asked by those.
        let also = n.flatMap { n in n.imdb.flatMap { i in n.season.flatMap { s in n.episode.map { ["\(i):\(s):\($0)"] } } } } ?? []
        return SubtitleQuery(type: f.title.isMovie ? "movie" : "series", imdb: imdb, tmdb: tmdb, id: own ? nil : f.videoId, ids: also, title: f.title.name,
                             year: f.title.releaseInfo.flatMap { Int($0.prefix(4)) }, season: n?.episode == nil ? f.season : n?.season, episode: n?.episode ?? f.episode, langs: langs,
                             hash: f.hash, size: f.size.map(Int64.init), file: f.release)
    }

    /// The languages subtitles are wanted in, best first.
    var subtitleLangs: [String] { (setting("preferredSubLangs")?.array ?? []).compactMap(\.string).map(SubLang.normalize).filter { !$0.isEmpty } }

    private static let crowd = SyncCrowd.Memory(), hashes = SyncHash.Memory()

    var syncCrowd: SyncCrowd? { setting("subtitleAutoSyncCrowd")?.bool == false ? nil : SyncCrowd(settings: settings, http: subtitleHTTP, memory: Self.crowd) }

    func syncOutside(_ f: SyncFilm) -> SyncOutside {
        SyncOutside(prefs: SubtitleSourcePrefs(settings: settings, keys: subtitleKeys), online: onlineSubtitles, addons: subtitleAddons, download: subtitleDownload,
                    hash: subtitleKeys.openSubtitles.map { SyncHash(key: $0, http: subtitleHTTP, memory: Self.hashes) }, crowd: syncCrowd,
                    query: subtitleQuery(f, langs: subtitleLangs), film: f.tags)
    }
}
