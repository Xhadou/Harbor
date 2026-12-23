import Foundation

// What the addons are asked for a video, and what the answers are checked against (stream-ids.ts, addons.ts,
// episode-pipeline-input.ts).

/// The ids a video goes by, and which of them each addon takes.
public struct SourceQuestion: Hashable, Sendable {
    public var type: String
    public var ids: [String]
    /// The IMDb number of an anime's episode, where the profile wants addons asked with that one first.
    public var preferred: String?
    /// The anime number is a guess: whoever also takes the IMDb one is asked with that.
    public var unverified = false
    /// The addon the title was listed by, as `Meta.origin` has it, and the id it knows the video by: it is always asked.
    public var origin: String?
    public var originId: String?

    public init(type: String, ids: [String]) { self.type = type; self.ids = ids }

    /// One request: the type it is asked under, then those tried when that gives nothing.
    struct Ask: Hashable, Sendable { var id: String; var types: [String] }
    /// `asks` go out at once; the ids of `others` one after another, only when those gave nothing.
    struct Plan: Hashable, Sendable { var asks: [Ask]; var others: [String] = [] }

    private static let order = ["kitsu", "mal", "anidb", "anilist", "tt", "tmdb"]
    private static let anime = ["kitsu", "mal", "anidb", "anilist"]
    private static let known = ["tt", "tmdb:", "kitsu:", "mal:", "anidb:", "anilist:", "tvdb:", "simkl:"]

    static func isAnime(_ id: String) -> Bool { anime.contains(where: id.hasPrefix) }

    private var sorted: [String] {
        func place(_ id: String) -> Int { id == preferred && id.hasPrefix("tt") ? -1 : Self.order.firstIndex(where: id.hasPrefix) ?? 999 }
        return ids.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    /// Nil: the addon has nothing for this, and isn't asked.
    func plan(_ addon: Addon) -> Plan? {
        guard addon.has("stream"), !AddonRanking.isSilent(addon.ranked) else { return nil }
        func others(_ id: String) -> [String] { addon.streamTypes(for: id).filter { $0 != type } }
        if let origin, let originId, addon.origin == origin { return Plan(asks: [Ask(id: originId, types: [type] + others(originId))]) }
        let sorted = sorted, takes = sorted.filter { addon.serves("stream", type: type, id: $0) }
        guard let first = takes.first else {
            // A type of its own, under which its lists give it.
            for id in sorted { let types = addon.streamTypes(for: id); if !types.isEmpty { return Plan(asks: [Ask(id: id, types: types)]) } }
            return nil
        }
        var mine = [first]
        if let a = takes.first(where: Self.isAnime), let tt = takes.first(where: { $0.hasPrefix("tt") }) {
            // Specials have no sure anime number, so they are asked for by both.
            if tt.wholeMatch(of: /tt\d+:0:\d+/) != nil { mine = tt == preferred ? [tt, a] : [a, tt] } else { mine = [tt == preferred || unverified ? tt : a] }
        }
        return Plan(asks: mine.map { id in Ask(id: id, types: [type] + (Self.known.contains(where: id.hasPrefix) ? [] : others(id))) },
                    others: ids.contains(where: Self.isAnime) ? [] : takes.filter { !mine.contains($0) })
    }
}

extension Addon {
    /// What a title keeps of the addon that listed it: never the address itself, which can hold a key.
    public var origin: String? { Self.origin(base) }
    static func origin(_ base: String) -> String? { base == Stremio.cinemeta || base == Anime.kitsuMeta ? nil : PlayedSource.digest(base) }

    /// The types it takes `id` under for sources.
    func streamTypes(for id: String) -> [String] {
        var seen = Set<String>()
        return resources.filter { $0.name == "stream" && ($0.prefixes ?? []).isEmpty || $0.name == "stream" && $0.prefixes!.contains(where: id.hasPrefix) }
            .flatMap { $0.types ?? [] }.filter { seen.insert($0).inserted }
    }
}

extension AddonRanking {
    /// They answer with status cards, live in Stremio's own app, or were taken down.
    public static func isSilent(_ a: AddonDescriptor) -> Bool { isStatusOnly(a) || isStremioLocal(a) || isRetiredTorbox(a) }

    private static let slow = JSRegex("mediafusion|comet|torrentio|knightcrawler|aiostreams|jackettio|torbox", "i")

    /// How long the addon may take, in seconds: the setting, or more for those that ask many others.
    static func wait(_ a: AddonDescriptor, setting: Double) -> Double {
        // The setting starts at 8.
        if setting < 8 { return setting }
        if family(a) == .aiostreams { return max(60, setting) }
        return max([a.manifestName, a.manifestId, a.transportUrl].contains { slow.test($0 ?? "") } ? 22 : 8, setting)
    }
}

/// Everything a video is asked for and checked by, once its details are known.
public struct AskedFacts: Sendable {
    public var question: SourceQuestion
    /// As the checks count the episode: where the title's IMDb page has it.
    public var season: Int?
    public var episode: Int?
    public var isAnime = false
    var absolute: Double?
    var aliases: [Double]?
    var coordinates: [(Double, Double)]?
    var splitPart: Int?

    public var released: String?
    public var runtime: Double?
    /// The names it also goes by.
    public var titles: [String]?
    /// Only its own addon knows it: there is nothing to check the sources against.
    public var native = false
    /// The id of the addon that listed it, whose sources go first.
    public var originId: String?
    /// Sources that came with its details: no addon is asked then.
    public var embedded: [AddonStream] = []
    /// The release group of the episode before.
    public var group: String?

    /// `entry`: the anime entry the episode was found in, "kitsu:1:3".
    public init(id: String, type: String, episode e: StreamEpisode?, imdb: String?, verified: Bool, entry: String? = nil, defaultVideo: String? = nil,
                prefersImdb: Bool = true, native: Bool = false) {
        var ids = StreamIds.build(metaId: id, episode: e, imdbId: imdb, defaultVideoId: defaultVideo)
        if let entry { ids = [entry] + ids.filter { $0 != entry } }
        self.native = native
        question = SourceQuestion(type: native ? type : e != nil || type == "series" ? "series" : "movie", ids: ids)
        if prefersImdb, !native { question.preferred = StreamIds.preferredAnimeImdbStreamId(metaId: id, episode: e, imdbId: imdb, imdbIdVerified: verified, streamIds: ids) }
        if let guess = StreamIds.unverifiedAnimeSeasonId(metaId: id, episode: e), ids.contains(guess), ids.first != guess {
            question.unverified = !ids.contains { $0 != guess && ["kitsu:", "mal:", "anidb:", "anilist:"].contains(where: $0.hasPrefix) }
        }
        question.originId = StreamIds.catalogEpisodeStreamId(metaId: id, episode: e, streamIds: ids)

        isAnime = ids.contains { $0.hasPrefix("kitsu:") || $0.hasPrefix("mal:") }
        absolute = isAnime ? ids.lazy.compactMap(AnimeCore.absoluteFromScopedId).first : nil
        let split = AnimeCore.splitStreamCoordinates(e?.kitsuStreamId ?? ids.first { $0.hasPrefix("kitsu:") })
        let aligned = !isAnime || e?.imdbEpisode == nil || e?.episode == e?.imdbEpisode
        season = split.map { Int($0.coordinates[0].0) } ?? (aligned ? e?.imdbSeason ?? e?.season : e?.season)
        episode = split.map { Int($0.coordinates[0].1) } ?? (aligned ? e?.imdbEpisode ?? e?.episode : e?.episode)
        // A cour of a split show counts from 1, and its files often as the show does: both are right.
        aliases = split?.absoluteNumbers ?? (isAnime && !aligned ? e?.imdbEpisode.map { [Double($0)] } : nil)
        coordinates = split?.coordinates ?? (isAnime ? season.flatMap { s in episode.map { [(Double(s), Double($0))] } } : nil)
        splitPart = split.map { Int($0.coordinates[0].0) }
    }
}

extension Meta {
    /// The title is known to its own addon only.
    public var isAddonOwn: Bool {
        if type == "tv" || type == "channel" { return true }
        return origin != nil && id.firstMatch(of: /^tt\d/) == nil && !["tmdb:", "kitsu:", "mal:"].contains(where: id.hasPrefix)
    }

    /// The sources its details hold for the video.
    public func embedded(_ videoId: String?, _ at: SeasonEpisode?, addon: Addon?) -> [AddonStream] {
        let pick: Video? = if let videoId, let v = videos.first(where: { $0.id == videoId }) { v } else if let at { videos.first { $0.season == at.season && $0.episode == at.episode } }
            else { videos.first { $0.id == id } ?? (videos.count == 1 ? videos[0] : nil) }
        return (pick?.streams ?? []).enumerated().map { i, s in
            var s = s
            s.addonId = addon.map { $0.id.isEmpty ? $0.base : $0.id } ?? "embedded"
            s.addonName = addon?.name ?? "Addon"
            s.addonUrl = addon?.base
            s.addonReturnIdx = Double(i)
            return s
        }
    }
}
