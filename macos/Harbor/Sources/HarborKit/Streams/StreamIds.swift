import Foundation

/// An episode as the app plays it: where the viewer's catalog numbers it, and where other providers do.
public struct StreamEpisode: Sendable, Hashable {
    public var season: Int
    public var episode: Int
    public var imdbId: String?
    public var imdbSeason: Int?
    public var imdbEpisode: Int?
    public var kitsuStreamId: String?
    public var videoId: String?

    public init(
        season: Int, episode: Int, imdbId: String? = nil, imdbSeason: Int? = nil, imdbEpisode: Int? = nil,
        kitsuStreamId: String? = nil, videoId: String? = nil
    ) {
        self.season = season
        self.episode = episode
        self.imdbId = imdbId
        self.imdbSeason = imdbSeason
        self.imdbEpisode = imdbEpisode
        self.kitsuStreamId = kitsuStreamId
        self.videoId = videoId
    }
}

/// The identifiers streams are asked for under, which differ by addon and by what the title is.
public enum StreamIds {
    private static let animeScheme = JSRegex(#"^(kitsu|mal|anilist|anidb):"#)
    private static let imdbId = JSRegex(#"^tt\d+$"#)
    private static let bareTmdb = JSRegex(#"^tmdb:(movie|tv):"#)

    public static func hasAnimeStreamIds(_ ids: [String]) -> Bool { ids.contains { animeScheme.test($0) } }

    public static func preferredAnimeImdbStreamId(
        metaId: String, episode: StreamEpisode?, imdbId imdb: String?, imdbIdVerified: Bool, streamIds: [String]
    ) -> String? {
        if !hasAnimeStreamIds(streamIds) { return nil }
        let verifiedId = imdbId.test(metaId) ? metaId : imdbIdVerified ? imdb : nil
        let id = episode != nil ? (episode!.imdbId ?? verifiedId) : verifiedId
        guard let id, !id.isEmpty, imdbId.test(id) else { return nil }
        var candidate = id
        if let episode {
            guard let s = episode.imdbSeason, let e = episode.imdbEpisode, s >= 0, e >= 1 else { return nil }
            candidate = "\(id):\(s):\(e)"
        }
        return streamIds.contains(candidate) ? candidate : nil
    }

    public static func unverifiedAnimeSeasonId(metaId: String, episode: StreamEpisode?) -> String? {
        guard let episode, episode.kitsuStreamId == nil else { return nil }
        if !animeScheme.test(metaId) { return nil }
        guard let season = episode.imdbSeason, season >= 2 else { return nil }
        let parts = JS.split(metaId, ":")
        return "\(parts[0]):\(parts.count > 1 ? parts[1] : "undefined"):\(episode.episode)"
    }

    /// A catalog's own addon has to be asked with the episode's coordinates, not the series id.
    public static func catalogEpisodeStreamId(metaId: String, episode: StreamEpisode?, streamIds: [String]) -> String {
        guard let episode else { return metaId }
        if JS.truthy(episode.videoId), streamIds.contains(episode.videoId!) { return episode.videoId! }
        let scoped = "\(metaId):\(episode.season):\(episode.episode)"
        return streamIds.first { $0 == scoped } ?? scoped
    }

    public static func build(metaId: String, episode: StreamEpisode?, imdbId imdb: String?, defaultVideoId: String? = nil) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        func push(_ s: String?) {
            guard let s, !s.isEmpty, seen.insert(s).inserted else { return }
            out.append(s)
        }

        if JS.truthy(episode?.videoId) { push(episode!.videoId) }
        if episode == nil, JS.truthy(defaultVideoId) { push(defaultVideoId) }

        let animeMeta = animeScheme.test(metaId) || episode?.kitsuStreamId != nil
        let mappedImdb: String? = episode?.imdbSeason != nil && episode?.imdbEpisode != nil ? (episode!.imdbId ?? imdb) : nil
        let imdbEpAligned: Bool = {
            if !animeMeta { return true }
            guard let e = episode else { return true }
            return e.imdbEpisode != nil && e.episode == e.imdbEpisode
        }()
        let courOffset = animeMeta && episode?.imdbEpisode != nil && episode != nil && episode!.episode < episode!.imdbEpisode!
        func tt(_ s: String?) -> Bool { JS.truthy(s) && JS.startsWith(s!, "tt") }
        if !animeMeta, tt(mappedImdb), imdbEpAligned {
            push("\(mappedImdb!):\(episode!.imdbSeason!):\(episode!.imdbEpisode!)")
        }

        let unverified = unverifiedAnimeSeasonId(metaId: metaId, episode: episode)
        let metaParts = JS.split(metaId, ":")

        if JS.truthy(episode?.kitsuStreamId) {
            push(episode!.kitsuStreamId)
        } else if animeScheme.test(metaId), let episode {
            if episode.imdbSeason != 0, unverified == nil {
                push("\(metaParts[0]):\(metaParts.count > 1 ? metaParts[1] : "undefined"):\(episode.episode)")
            }
        } else if JS.startsWith(metaId, "kitsu:") || JS.startsWith(metaId, "mal:"), episode == nil {
            push(metaId)
        } else if JS.startsWith(metaId, "tt"), let episode {
            if !animeMeta { push("\(metaId):\(episode.season):\(episode.episode)") }
        } else if JS.startsWith(metaId, "tt"), episode == nil {
            push(metaId)
        } else if JS.startsWith(metaId, "tmdb:") {
            // Some addons use the bare `tmdb:{id}` form and answer nothing to the scoped one.
            let bareBase = bareTmdb.replacingFirst(in: metaId, with: "tmdb:")
            if let episode {
                if !animeMeta {
                    if bareBase != metaId { push("\(bareBase):\(episode.season):\(episode.episode)") }
                    push("\(metaId):\(episode.season):\(episode.episode)")
                }
            } else {
                if bareBase != metaId { push(bareBase) }
                push(metaId)
            }
        } else {
            if let episode { push("\(metaId):\(episode.season):\(episode.episode)") } else { push(metaId) }
        }

        if let imdb, JS.truthy(imdb), JS.startsWith(imdb, "tt") {
            if let episode {
                if !animeMeta { push("\(imdb):\(episode.season):\(episode.episode)") }
            } else {
                push(imdb)
            }
        }

        if tt(mappedImdb), !imdbEpAligned, courOffset {
            push("\(mappedImdb!):\(episode!.imdbSeason!):\(episode!.imdbEpisode!)")
        }

        let isSpecialWithImdb = animeMeta && episode?.imdbSeason == 0 && episode?.imdbEpisode != nil
        if isSpecialWithImdb, tt(mappedImdb) { push("\(mappedImdb!):0:\(episode!.imdbEpisode!)") }

        let synthSeason = animeMeta && episode?.kitsuStreamId == nil && episode?.imdbSeason != nil && episode!.imdbSeason! >= 2
            && episode!.season == episode!.imdbSeason!
        if synthSeason, tt(mappedImdb) { push("\(mappedImdb!):\(episode!.imdbSeason!):\(episode!.imdbEpisode!)") }

        // A split franchise's cour numbers ahead of the provider's, and its season differs, so
        // neither check above finds it; the provider pair is added by name.
        if animeMeta, let e = episode, e.kitsuStreamId == nil, tt(mappedImdb), let s = e.imdbSeason, s >= 1,
            let n = e.imdbEpisode, n >= 1, e.season != s || e.episode != n
        {
            push("\(mappedImdb!):\(s):\(n)")
        }

        if animeMeta, let e = episode, tt(mappedImdb), let s = e.imdbSeason, s >= 1, let n = e.imdbEpisode, n >= 1 {
            push("\(mappedImdb!):\(s):\(n)")
        }

        push(unverified)

        // That provider's numbering belongs to the base show, so it stays an alias and is never asked.
        if AnimeCore.splitStreamCoordinates(episode?.kitsuStreamId) != nil {
            return out.filter { !JS.startsWith($0, "tt") && !JS.startsWith($0, "tmdb:") }
        }
        return out
    }
}
