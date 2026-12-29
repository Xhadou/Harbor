import HarborKit
import SwiftUI

// Skip times: asked for as soon as a film is chosen, and put together once its length is known (skip-intro/index.ts).

/// One film's lookup, from before its source is open.
struct SkipLookup {
    private static let cache = SkipCache()

    let services: SkipServices
    let place: Task<SkipPlace?, Never>
    let entry: Task<SkipEntry?, Never>
    let key: String?

    @MainActor init?(_ r: SourcesRequest, app: AppModel) {
        let id = r.title.id, anime = SourceHistory.isAnimeListing(id), mind = app.mind
        // Nobody knows a file of the viewer's own, or an addon's own title.
        guard anime || id.hasPrefix("tt") || id.hasPrefix("tmdb:") else { return nil }
        let numbers = r.title.isMovie ? nil : app.video(r, mind.title(id))
        let own = id.hasPrefix("kitsu:") && !r.title.isMovie ? seasonEpisode(id, r.videoId).flatMap { SkipEntry("\(id.split(separator: ":").prefix(2).joined(separator: ":")):\($0.episode)") } : nil
        let found = Task { await app.placed(r) }
        let entry = Task { () -> SkipEntry? in if let own { own } else { SkipEntry(await found.value.entry) } }
        place = Task {
            // An IMDb title says all there is to ask.
            if id.hasPrefix("tt"), r.title.isMovie || numbers != nil {
                return SkipPlace(titleId: id, numbers: numbers.map { SeasonEpisode(season: $0.season, episode: $0.episode) }, aired: numbers.flatMap(Self.aired), imdb: nil)
            }
            let m = await found.value.meta, e = app.video(r, m)
            var aired = e.flatMap(Self.aired), imdb = m?.imdbId
            if anime, imdb == nil || (aired == nil && e != nil) {
                let known: (kitsu: Int, episode: Int?)? = if let at = await entry.value { (at.kitsu, at.episode) } else if r.title.isMovie { await mind.anime.kitsu(id).map { ($0, nil) } } else { nil }
                if let known, let there = await mind.anime.imdb(kitsu: known.kitsu, episode: known.episode) { imdb = there.id; aired = there.at }
            }
            return SkipPlace(titleId: id, numbers: e.map { SeasonEpisode(season: $0.season, episode: $0.episode) }, aired: aired, imdb: imdb)
        }
        self.entry = entry
        services = mind.skips
        key = app.key("theIntroDbKey")
        services.prefetch(place: place, entry: entry, introDbKey: key)
    }

    private static func aired(_ e: StreamEpisode) -> SeasonEpisode? {
        if let s = e.imdbSeason, let n = e.imdbEpisode { SeasonEpisode(season: s, episode: n) } else { nil }
    }

    /// The merge again and again as the services answer; `chapters`: the file's own.
    static func segments(_ lookup: SkipLookup?, videoId: String, durationMs: Int, chapters: @escaping @Sendable () async -> ChapterSkips) -> AsyncStream<[SkipSegment]> {
        HarborKit.lookUp(key: SkipTimes.cacheKey(videoId: videoId, durationMs: durationMs), cache: cache, durationMs: durationMs) {
            let own = Task { await chapters() }
            var asks: [SkipSource: @Sendable () async throws -> SourceAnswer] = [.chapters: { await own.value.titled }, .chapterShapes: { await own.value.shaped }]
            if let l = lookup { asks.merge(l.services.asks(place: l.place, entry: l.entry, durationMs: durationMs, introDbKey: l.key)) { a, _ in a } }
            return asks
        }
    }
}
