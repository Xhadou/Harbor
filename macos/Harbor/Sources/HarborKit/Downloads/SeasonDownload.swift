import Foundation

/// A whole season saved at once: from one torrent that holds it, or an episode at a time
/// (download/season-pack.ts, season-download.ts).
public enum SeasonPack {
    public static func isPack(_ s: ParsedStream, season: Int?) -> Bool {
        s.seasonPack && s.stream.infoHash?.isEmpty == false && (season == nil || s.season == nil || s.season == season)
    }

    /// The torrent alone: which file and how big it is differ by episode.
    public static func source(_ s: ParsedStream, file: Int? = nil) -> ParsedStream {
        var p = s
        p.stream.url = nil; p.stream.externalUrl = nil; p.stream.ytId = nil; p.stream.nzbUrl = nil
        p.stream.fileIdx = file.map(Double.init)
        p.stream.fileMustInclude = nil
        p.stream.behaviorHints?.filename = nil
        p.stream.behaviorHints?.fileName = nil
        p.stream.behaviorHints?.videoSize = nil
        p.size = nil
        return p
    }

    /// The file of each episode, none of them twice.
    public static func files(_ files: [TorrentSource.File], for episodes: [Video]) -> [(video: Video, file: Int)] {
        let films = files.filter { DownloadName.videos.contains(($0.path as NSString).pathExtension.lowercased()) }
        let pool = films.isEmpty ? files : films, names = pool.map(\.path)
        var used = Set<Int>()
        return episodes.compactMap { v in
            let i = EpisodeFile.matchIndex(names, hint: EpisodeHint(season: v.season, episode: v.episode))
            guard i >= 0, used.insert(pool[i].index).inserted else { return nil }
            return (v, pool[i].index)
        }
    }

    public static func matches(_ filename: String?, _ v: Video) -> Bool {
        filename.map { EpisodeFile.variantMatch($0, season: v.season, episode: v.episode) } ?? true
    }

    /// The episodes nothing is saved of yet, or on its way.
    public static func pending(_ episodes: [Video], title: String, in items: [DownloadItem], there: (DownloadItem) -> Bool = { _ in true }) -> [Video] {
        episodes.filter { v in
            !items.contains { d in
                d.titleId == title && d.season == v.season && d.episode == v.episode && d.status != .error && d.status != .canceled && (d.status != .done || there(d))
            }
        }
    }
}

public struct SeasonResult: Equatable, Sendable {
    public var total = 0, queued = 0, failed = 0
    public init(total: Int = 0) { self.total = total }
}
