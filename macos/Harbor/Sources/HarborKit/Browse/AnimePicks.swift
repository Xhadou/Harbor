import Foundation

/// "Tune anime" (anime-genre-picker.tsx, anime-filter.ts): which genres a profile wants more of,
/// and what it doesn't want to be shown.
public struct AnimeTuning: Equatable, Sendable {
    public static let genres: [(id: Int, name: String)] = [
        (1, "Action"), (2, "Adventure"), (4, "Comedy"), (8, "Drama"), (10, "Fantasy"), (24, "Sci-Fi"), (22, "Romance"), (36, "Slice of Life"),
        (37, "Supernatural"), (7, "Mystery"), (40, "Psychological"), (14, "Horror"), (41, "Thriller"), (18, "Mecha"), (30, "Sports"), (19, "Music"),
    ]
    public static let origins: [(code: String, name: String)] = [("CN", "Chinese (Donghua)"), ("KR", "Korean (Aeni)"), ("TW", "Taiwanese")]

    /// In the order they were ticked: the first three count.
    public var genres: [Int]
    public var hiddenOrigins: [String]
    public var hideWatched: Bool

    public init(_ s: JSON.Object?) {
        genres = (s?["animeFavoriteGenres"]?.array ?? []).compactMap(\.looseInt)
        hiddenOrigins = s?.strings("animeExcludeOrigins") ?? ["CN"]
        hideWatched = s?.bool("animeHideWatchedPicks") ?? true
    }

    public mutating func toggle(genre id: Int) { if let i = genres.firstIndex(of: id) { genres.remove(at: i) } else { genres.append(id) } }
    public mutating func toggle(origin code: String) { if let i = hiddenOrigins.firstIndex(of: code) { hiddenOrigins.remove(at: i) } else { hiddenOrigins.append(code) } }

    /// The settings as the released app writes them.
    public func changes(now: Int) -> [(String, JSON)] {
        [("animeFavoriteGenres", .array(genres.map { JSON($0) })), ("animeExcludeOrigins", .array(hiddenOrigins.map(JSON.string))),
         ("animeHideWatchedPicks", .bool(hideWatched)), ("animePicksDismissedAt", JSON(now))]
    }
}

/// "Top Picks for You" on the Anime page (use-anime-top-picks.ts): what others liked after the
/// profile's own shows, its genres, and what is new; one entry a series, others on each visit.
struct AnimePicks {
    enum From { case sequel, liked(Int, of: Int), genre, new, airing, top }
    static let most = 24

    private var by: [String: (meta: Meta, score: Double)] = [:]

    /// `day` and the visit's number, so that no two visits put them in the same order.
    static func seed(day: Int, visit: Int) -> UInt32 { UInt32(truncatingIfNeeded: day * 1000 + visit) }

    /// What there is when everything else was shown lately: only what isn't there yet, whatever `skip` says.
    mutating func fill(_ l: [Meta], unless gone: (Meta) -> Bool) {
        for m in l where count < Self.most && by[Anime.franchiseKey(m.name)] == nil && !gone(m) {
            var n = m
            n.name = Anime.franchiseName(m.name)
            by[Anime.franchiseKey(m.name)] = (n, 3)
        }
    }

    let skip: (Meta) -> Bool

    init(skip: @escaping (Meta) -> Bool) { self.skip = skip }

    var count: Int { by.count }

    mutating func add(_ m: Meta, _ from: From) {
        guard !skip(m) else { return }
        let score: Double = switch from {
        case .sequel: 100
        case .liked(let i, let n): 40 + Double(max(0, n - i)) * 0.5
        case .genre: 20
        case .new: 5
        case .airing: 3
        case .top: 2
        }
        let key = Anime.franchiseKey(m.name)
        if by[key] != nil { by[key]!.score += score } else {
            var m = m
            m.name = Anime.franchiseName(m.name)
            by[key] = (m, score)
        }
    }

    func ranked(seed: UInt32) -> [Meta] {
        by.map { key, v in
            var n = Chance.Numbers(seed, key)
            return (meta: v.meta, score: v.score, turn: n.next(), key: key)
        }
        .sorted { ($1.score, $0.turn, $0.key) < ($0.score, $1.turn, $1.key) }
        .prefix(Self.most).map(\.meta)
    }

    static func page(_ key: String, day: UInt32) -> Int {
        var n = Chance.Numbers(day, key)
        return 1 + n.index(3)
    }
}

/// Which picks were shown when, so that nothing comes back within three days (anime-top-picks-utils.ts).
public struct ShownPicks: Codable, Equatable, Sendable {
    struct Turn: Codable, Equatable { var at: Int; var keys: [String] }
    public private(set) var visits = 0
    private(set) var turns: [Turn] = []

    public init() {}

    public mutating func show(_ names: [String], at now: Int = nowMs()) {
        visits += 1
        guard !names.isEmpty else { return }
        turns = Array((turns + [Turn(at: now, keys: names.map(Anime.franchiseKey))]).suffix(12))
    }

    func recent(_ now: Int) -> Set<String> { Set(turns.filter { now - $0.at < 3 * dayLength }.flatMap(\.keys)) }
}

extension Browsing {
    /// `watching` is what is part-way (newest first), `finished` what was seen to its end;
    /// `hero` stands in the big picture already, `shown` was offered before.
    public func animePicks(_ tuning: AnimeTuning, watching: [Meta], finished: [Meta] = [], hero: [Meta], seen: SeenTitles, shown: ShownPicks = ShownPicks()) async -> [Meta] {
        guard !viewer.isKid else { return [] }
        let held = Set((watching + finished + hero).map { Anime.franchiseKey($0.name) }), blocked = held.union(shown.recent(clock.now()))
        var picks = AnimePicks { m in
            blocked.contains(Anime.franchiseKey(m.name)) || seen.refused.contains(m.id) || seen.has(m)
        }
        let day = UInt32(truncatingIfNeeded: clock.dailySeed), genres = Array(tuning.genres.prefix(3))
        func genre(_ id: Int, _ page: Int) async -> [Meta] { (try? await animeCatalogs.list("/anime?genres=\(id)&order_by=score&sort=desc&min_score=7", page: page)) ?? [] }
        func list(_ path: String, _ page: Int = 1) async -> [Meta] { (try? await animeCatalogs.list(path, page: page)) ?? [] }

        let liked = await othersLiked(after: watching)
        for (i, m) in liked.enumerated() { picks.add(m, .liked(i, of: liked.count)) }
        var lists: [[Meta]] = []
        for g in genres { lists.append(await genre(g, AnimePicks.page("g\(g)", day: day))) }
        for i in 0..<(lists.map(\.count).max() ?? 0) { for l in lists where i < l.count { picks.add(l[i], .genre) } }
        for m in await list("/anime?order_by=start_date&sort=desc&status=airing&min_score=6", AnimePicks.page("new", day: day)) { picks.add(m, .new) }
        for m in await list("/top/anime?filter=airing", AnimePicks.page("airing", day: day)) { picks.add(m, .airing) }
        for m in await sequels(of: finished) { picks.add(m, .sequel) }
        var page = 2
        while picks.count < AnimePicks.most, page <= 5, !Task.isCancelled {
            for g in genres { for m in await genre(g, page) { picks.add(m, .top) } }
            if page == 2 { for m in await list("/top/anime") { picks.add(m, .top) } }
            if page == 3 { for m in await list("/top/anime?filter=bypopularity") { picks.add(m, .top) } }
            page += 1
        }
        if picks.count < AnimePicks.most, !Task.isCancelled { picks.fill(await list("/top/anime?filter=airing")) { held.contains(Anime.franchiseKey($0.name)) || seen.refused.contains($0.id) || seen.has($0) } }
        let ranked = picks.ranked(seed: AnimePicks.seed(day: clock.dayIndex, visit: shown.visits))
        guard !tuning.hiddenOrigins.isEmpty else { return ranked }
        let from = await aniList.countries(ranked.compactMap(\.malNumber))
        return ranked.filter { m in !(m.malNumber.flatMap { from[$0] }.map(tuning.hiddenOrigins.contains) ?? false) }
    }

    /// use-watch-history-recs.ts: what MyAnimeList's viewers recommend after each of the last six.
    func othersLiked(after watching: [Meta]) async -> [Meta] {
        let seeds = watching.prefix(6).filter { !$0.name.isEmpty && ($0.id.hasPrefix("kitsu:") || $0.id.hasPrefix("mal:")) }
        let own = Set(seeds.map { Anime.franchiseKey($0.name) })
        var by: [String: (meta: Meta, score: Double)] = [:], order: [String] = []
        for s in seeds {
            guard let id = await malId(of: s), let raw = try? await animeCatalogs.raw("/anime/\(id)/recommendations") else { continue }
            let pool = await animeCatalogs.cards(raw.stableSorted { ($0.int("votes") ?? 0) > ($1.int("votes") ?? 0) }.compactMap { $0.object("entry") }.filter { $0.int("mal_id") != nil }.prefix(12).map { $0 })
            for (i, m) in pool.enumerated() {
                let key = Anime.franchiseKey(m.name)
                guard !own.contains(key) else { continue }
                let weight = 1 + Double(12 - i) * 0.05
                if by[key] != nil { by[key]!.score += weight } else { by[key] = (m, weight); order.append(key) }
            }
        }
        return order.compactMap { by[$0] }.stableSorted { $0.score > $1.score }.map(\.meta)
    }

    private func malId(of m: Meta) async -> Int? {
        if let n = m.malNumber { return n }
        guard let q = Anime.franchiseName(m.name).addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return (try? await animeCatalogs.raw("/anime?q=\(q)&order_by=popularity&sort=asc", limit: 1))?.first?.int("mal_id")
    }

    private static let sequelRoles: Set<String> = ["sequel", "side_story", "parent_story", "spinoff", "spin_off"]

    /// What follows on from what was finished, by Kitsu.
    private func sequels(of finished: [Meta]) async -> [Meta] {
        let ids = finished.prefix(6).compactMap { m in m.id.hasPrefix("kitsu:") ? Int(m.id.dropFirst("kitsu:".count).prefix { $0 != ":" }) : nil }
        var out: [Meta] = []
        for id in ids {
            let r = try? await http.send(HTTPRequest("GET", "https://kitsu.io/api/edge/anime/\(id)/media-relationships?include=destination&page%5Blimit%5D=12", headers: ["Accept": "application/vnd.api+json"]))
            guard let j = r?.json?.object, r?.ok == true else { continue }
            var shows: [String: JSON.Object] = [:]
            for i in (j.array("included") ?? []).compactMap(\.object) where i.content("type") == "anime" { if let n = i.content("id") { shows[n] = i.object("attributes") } }
            for e in (j.array("data") ?? []) {
                guard let role = e["attributes"]?["role"]?.string, Self.sequelRoles.contains(role), let to = e["relationships"]?["destination"]?["data"]?["id"]?.text, let a = shows[to],
                      let name = options.animeNaming.pick(english: a.object("titles")?.content("en"), romaji: a.object("titles")?.content("en_jp") ?? a.content("canonicalTitle"), native: a.object("titles")?.content("ja_jp")) else { continue }
                out.append(Meta(id: "kitsu:\(to)", type: a.content("subtype") == "movie" ? "movie" : "series", name: name, poster: a.object("posterImage")?.content("large") ?? a.object("posterImage")?.content("original"),
                                background: a.object("coverImage")?.content("original"), description: a.content("synopsis"), releaseInfo: a.content("startDate").map { String($0.prefix(4)) }))
            }
        }
        return out.filter { $0.poster != nil && (!options.hideAdult || !AdultText.matches($0.name)) }
    }
}

extension Meta {
    /// Its MyAnimeList number, where that is its id.
    var malNumber: Int? { id.hasPrefix("mal:") ? Int(id.dropFirst(4).prefix { $0 != ":" }) : nil }
}

extension AniListBrowse {
    /// Where shows were made ("CN"), by their MyAnimeList numbers; what isn't known is left out.
    func countries(_ mal: [Int]) async -> [Int: String] {
        guard !mal.isEmpty else { return [:] }
        let data = try? await ask("query ($ids: [Int]) { Page(perPage: 50) { media(idMal_in: $ids, type: ANIME) { idMal countryOfOrigin } } }", ["ids": .array(mal.prefix(50).map { JSON($0) })])
        return (data?["Page"]?["media"]?.array ?? []).reduce(into: [:]) { o, m in if let id = m["idMal"]?.looseInt, let c = m["countryOfOrigin"]?.string { o[id] = c } }
    }

    /// anilist/recommendations.ts: what AniList's viewers recommend after the profile's own list, by how many say so.
    func recommended(after ids: [Int], not had: Set<Int>) async throws -> [Media] {
        guard !ids.isEmpty else { return [] }
        let data = try await ask(
            "query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: ANIME) { id recommendations(sort: RATING_DESC, perPage: 6) { nodes { rating mediaRecommendation { \(Self.fields) } } } } } }",
            ["ids": .array(ids.prefix(40).map { JSON($0) })])
        var by: [Int: (weight: Int, media: Media)] = [:], order: [Int] = []
        for m in data["Page"]?["media"]?.array ?? [] {
            for n in m["recommendations"]?["nodes"]?.array ?? [] {
                guard let r = n["mediaRecommendation"], let id = r["id"]?.looseInt, !had.contains(id), let media = Media(r, naming) else { continue }
                let weight = max(0, n["rating"]?.looseInt ?? 0) + 1
                if by[id] != nil { by[id]!.weight += weight } else { by[id] = (weight, media); order.append(id) }
            }
        }
        return order.compactMap { by[$0] }.stableSorted { $0.weight > $1.weight }.map(\.media)
    }
}
