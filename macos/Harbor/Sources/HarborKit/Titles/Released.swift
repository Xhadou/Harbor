import Foundation

/// The episodes that are out (lib/aired.ts, media-context-actions.ts): seasons from the first, in
/// order. One without a date counts when a later one is out, and all do when none has a date.
public func releasedEpisodes(_ videos: [Video], now: Int, zone: TimeZone = .current) -> [SeasonEpisode] {
    let all = videos.filter { $0.season >= 1 && $0.episode >= 1 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    let dates = all.map { EpisodeDates.out($0, zone) }
    let last = dates.lastIndex { $0.map { $0 <= now } ?? false } ?? -1
    var seen: Set<SeasonEpisode> = []
    return zip(all, dates).enumerated().compactMap { i, e in
        let out = dates.allSatisfy { $0 == nil } || (e.1.map { $0 <= now } ?? (i <= last))
        let key = SeasonEpisode(season: e.0.season, episode: e.0.episode)
        return out && seen.insert(key).inserted ? key : nil
    }
}
