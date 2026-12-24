import Foundation

/// One episode's page (episode-detail.tsx).
public struct EpisodePage: Hashable, Sendable {
    public var note: EpisodeNote
    public var imdb: String?
    public var people: [CastMember] = []
    public var stills: [String] = []
}

/// Asks TMDB, OMDb and Harbor's service about a show's episodes, and keeps what they said for the run.
public actor EpisodeBook {
    let tmdb: TmdbBrowse
    private let http: HTTPClient
    private let service: String
    private let clock: BrowseClock
    private var seasons: [String: [Int: EpisodeNote]] = [:]
    private var backup: [String: (until: Int, scores: [String: Double])] = [:]
    private var own: [String: [String: Double]] = [:]
    private var arcs: [String: [StoryArc]] = [:]
    private var listed: [String: [TmdbSeason]] = [:]
    private var pages: [String: EpisodePage] = [:]

    public init(tmdb: TmdbBrowse, http: HTTPClient, service: String, clock: BrowseClock = BrowseClock()) {
        self.tmdb = tmdb; self.http = http; self.service = service; self.clock = clock
    }

    private static func image(_ path: String?, _ width: String) -> String? { path.map { tmdbImage($0, width) } }
    /// Has Japanese or Chinese in it.
    private static func isForeign(_ s: String?) -> Bool { s?.contains(/[\u{3040}-\u{30FF}\u{3400}-\u{4DBF}\u{4E00}-\u{9FFF}]/) ?? false }

    static func note(_ e: JSON.Object, width: String = "w780") -> EpisodeNote {
        EpisodeNote(name: e.content("name")?.trimmed, overview: e.content("overview")?.trimmed, still: image(e.content("still_path"), width), aired: e.content("air_date"),
                    runtime: e.int("runtime").flatMap { $0 > 0 ? $0 : nil }, vote: e.double("vote_average").flatMap { $0 > 0 ? $0 : nil })
    }

    /// The language the words are wanted in, for the names and for the stories.
    private var tongue: (names: String, stories: String) {
        let o = tmdb.options
        return (o.translateTitles ? o.language : "en-US", o.translateOverviews ? o.language : "en-US")
    }

    private func read(_ show: String, _ season: Int, _ language: String) async -> [Int: EpisodeNote]? {
        let list = try? await tmdb.get("tv/\(show)/season/\(season)", language.isEmpty ? [:] : ["language": language]).array("episodes")
        return list.map { Dictionary($0.compactMap(\.object).compactMap { e in e.int("episode_number").map { ($0, Self.note(e)) } }) { a, _ in a } }
    }

    /// A season in the profile's language. Where TMDB has only the Japanese for it, in English.
    public func season(_ show: String, _ season: Int) async -> [Int: EpisodeNote] {
        let key = "\(show):\(season)", t = tongue
        if let had = seasons[key] { return had }
        guard var out = await read(show, season, t.names) else { return [:] }
        let base = t.names.lowercased().substringBefore("-")
        if !["", "en", "ja"].contains(base), out.values.contains(where: { Self.isForeign($0.name) || Self.isForeign($0.overview) }), base != "zh",
           let english = await read(show, season, "en-US") { out = english }
        if t.stories != t.names, let other = await read(show, season, t.stories) { for (n, e) in other { out[n]?.overview = e.overview } }
        seasons[key] = out
        return out
    }

    /// The seasons as they stand with the show.
    public func seasons(_ show: String) async -> [TmdbSeason] {
        if let had = listed[show] { return had }
        guard let all = try? await tmdb.get("tv/\(show)", tongue.names.isEmpty ? [:] : ["language": tongue.names]).array("seasons") else { return [] }
        let out = all.compactMap(\.object).compactMap { s in
            s.int("season_number").map { TmdbSeason(number: $0, name: s.content("name")?.trimmed, overview: s.content("overview")?.trimmed.nilIfBlank, poster: Self.image(s.content("poster_path"), "w500"), aired: s.content("air_date")) }
        }
        listed[show] = out
        return out
    }

    /// The seasons' names, those that say more than a number.
    public func seasonNames(_ show: String) async -> [Int: String] {
        Dictionary(await seasons(show).compactMap { s in s.name.flatMap { EpisodeRules.isGenericSeason($0, s.number) ? nil : (s.number, $0) } }) { a, _ in a }
    }

    // MARK: Scores

    /// IMDb's by "2:4": OMDb's with the profile's key, over those of Harbor's service.
    public func scores(imdb: String?, season: Int, omdbKey: String?) async -> [String: Double] {
        guard let imdb, imdb.wholeMatch(of: /tt\d+/) != nil else { return [:] }
        async let ours = served(imdb)
        async let theirs = omdb(imdb, season, omdbKey?.trimmed.nilIfBlank)
        return await ours.merging(theirs) { $1 }
    }

    private static func usable(_ v: Double?) -> Double? { v.flatMap { $0.isFinite && $0 > 0 && $0 <= 10 ? $0 : nil } }

    private func served(_ imdb: String) async -> [String: Double] {
        if let had = backup[imdb], had.until > clock.now() { return had.scores }
        let r = await within(5000) { [http, service] in try await http.send(HTTPRequest("GET", "\(service)/api/imdb/episodes/\(imdb)", headers: ["Accept": "application/json"])) }
        var out: [String: Double] = [:]
        for (k, v) in (r?.ok == true ? r?.json?["ratings"]?.object : nil) ?? JSON.Object() { if let n = Self.usable(v.looseDouble) { out[k] = n } }
        backup[imdb] = (clock.now() + (out.isEmpty ? 60_000 : 3_600_000), out)
        return out
    }

    private func omdb(_ imdb: String, _ season: Int, _ key: String?) async -> [String: Double] {
        guard let key, season >= 1 else { return [:] }
        if let had = own["\(imdb):\(season)"] { return had }
        guard let o = await Ratings.omdbObject(http, "i=\(imdb)&Season=\(season)", key: key), o.string("Response") != "False" else { return [:] }
        var out: [String: Double] = [:]
        for e in o.array("Episodes") ?? [] { if let n = e["Episode"]?.looseInt, let v = Self.usable(e["imdbRating"]?.looseDouble) { out["\(season):\(n)"] = v } }
        own["\(imdb):\(season)"] = out
        return out
    }

    // MARK: Story arcs

    /// The largest of the show's divisions by story, in its order; none where TMDB has none.
    public func arcs(_ show: String) async -> [StoryArc] {
        if let had = arcs[show] { return had }
        guard let all = try? await tmdb.get("tv/\(show)/episode_groups").array("results")?.compactMap(\.object) else { return [] }
        let stories = all.filter { $0.int("type") == 5 }.stableSorted { ($0.int("group_count") ?? 0) > ($1.int("group_count") ?? 0) }
        guard let id = stories.first?.content("id") else { arcs[show] = []; return [] }
        guard let groups = try? await tmdb.get("tv/episode_group/\(id.queryEncoded)").array("groups")?.compactMap(\.object) else { return [] }
        let out = groups.stableSorted { ($0.int("order") ?? 0) < ($1.int("order") ?? 0) }.compactMap { g -> StoryArc? in
            guard let id = g.content("id"), let name = g.content("name") else { return nil }
            let episodes = (g.array("episodes") ?? []).compactMap { e in e["season_number"]?.looseInt.flatMap { s in e["episode_number"]?.looseInt.map { SeasonEpisode(season: s, episode: $0) } } }
            return episodes.isEmpty ? nil : StoryArc(id: id, name: name, episodes: episodes)
        }
        arcs[show] = out
        return out
    }

    // MARK: One episode

    /// Nil where TMDB doesn't know it.
    public func page(_ show: String, _ at: SeasonEpisode) async -> EpisodePage? {
        let key = "\(show):\(at.season):\(at.episode)", t = tongue
        if let had = pages[key] { return had }
        let own = tmdb.options.language.lowercased().substringBefore("-"), art = (["", "en"].contains(own) ? ["en", "null"] : [own, "en", "null"]).joined(separator: ",")
        guard let raw = try? await tmdb.get("tv/\(show)/season/\(at.season)/episode/\(at.episode)", ["append_to_response": "credits,images,external_ids", "include_image_language": art, "language": t.names.isEmpty ? "en" : t.names]) else { return nil }
        var out = EpisodePage(note: Self.note(raw, width: "original"), imdb: raw.object("external_ids")?.content("imdb_id"))
        if let season = seasons["\(show):\(at.season)"]?[at.episode] {
            // As it stands in the list, where the two are asked in different languages.
            out.note.name = season.name ?? out.note.name; out.note.overview = season.overview ?? out.note.overview
        }
        var seen = Set<Int>()
        let all = (raw.object("credits")?.array("cast") ?? []) + (raw.object("credits")?.array("guest_stars") ?? [])
        out.people = all.compactMap(\.object).stableSorted { ($0.int("order") ?? .max) < ($1.int("order") ?? .max) }.compactMap { p in
            guard let id = p.int("id"), let name = p.content("name"), seen.insert(id).inserted else { return nil }
            return CastMember(name: name, character: p.content("character") ?? "", photo: Self.image(p.content("profile_path"), "w185"), id: id)
        }
        out.stills = (raw.object("images")?.array("stills") ?? []).compactMap { Self.image($0["file_path"]?.content, "w780") }.prefix(12).map { $0 }
        pages[key] = out
        return out
    }
}
