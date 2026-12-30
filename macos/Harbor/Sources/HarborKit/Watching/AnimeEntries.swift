import Foundation

// Which entry of the anime lists holds an episode, and which episode of it that is
// (streams/anime-identity-core.ts, anime-tracker-entry.ts): a show's seasons are entries of their own there.

/// An entry's numbers on the sites that list anime.
public struct AnimeEntryIds: Hashable, Codable, Sendable {
    public var kitsu: Int?
    public var aniList: Int?
    public var mal: Int?

    public init(kitsu: Int? = nil, aniList: Int? = nil, mal: Int? = nil) { self.kitsu = kitsu; self.aniList = aniList; self.mal = mal }

    public func on(_ t: Tracker) -> Int? { t == .mal ? mal : t == .aniList ? aniList : nil }
}

/// An episode where the lists count it.
public struct AnimeAt: Hashable, Codable, Sendable {
    public var ids: AnimeEntryIds
    public var episode: Int

    public init(ids: AnimeEntryIds, episode: Int) { self.ids = ids; self.episode = episode }
}

/// What ani.zip knows of an entry: its numbers, and where each of its episodes aired.
public struct AniZip: Hashable, Sendable {
    struct Episode: Hashable, Sendable {
        var key: Int?
        var season: Int?
        var episode: Int?
        var absolute: Int?
    }

    public var ids: AnimeEntryIds
    var episodes: [Episode]

    public init(_ o: JSON.Object) {
        let m = o.object("mappings")
        ids = AnimeEntryIds(kitsu: m?.int("kitsu_id"), aniList: m?.int("anilist_id"), mal: m?.int("mal_id"))
        let all = (o.object("episodes") ?? JSON.Object()).compactMap { k, v in
            v.object.map { Episode(key: k.toInt.flatMap { $0 > 0 ? $0 : nil }, season: $0.int("seasonNumber"), episode: $0.int("episodeNumber"), absolute: $0.int("absoluteEpisodeNumber")) }
        }
        episodes = all.filter { $0.key != nil }.sorted { $0.key! < $1.key! } + all.filter { $0.key == nil }
    }

    /// The entry's own number for an episode that aired at one of `pairs`; nil where another entry has it.
    public func number(_ pairs: [SeasonEpisode]) -> Int? {
        if episodes.isEmpty { return nil }
        for p in pairs {
            let there = episodes.filter { $0.season == p.season }
            if let e = there.first(where: { $0.episode == p.episode }) { return (e.key ?? e.absolute).flatMap { $0 > 0 ? $0 : nil } }
            // A season it knows without that episode: never guessed.
            if !there.isEmpty { return nil }
        }
        // A new entry may say only its own numbers, which are the first season's.
        guard episodes.allSatisfy({ $0.season == nil && $0.episode == nil }) else { return nil }
        for p in pairs where p.season == 1 {
            if let e = episodes.first(where: { $0.key == p.episode || $0.absolute == p.episode }) { return (e.key ?? e.absolute).flatMap { $0 > 0 ? $0 : nil } }
        }
        return nil
    }

    /// The last season it covers; one without seasons covers the first.
    var lastSeason: Int { max(1, episodes.compactMap(\.season).max() ?? 1) }

    func lists(_ season: Int) -> Bool { episodes.contains { $0.season == season } }

    /// The last episode it lists of a season.
    func end(of season: Int) -> Int { episodes.filter { $0.season == season }.compactMap(\.episode).max() ?? 0 }

    /// False for a page without its episodes yet: which season it is, only its place among the others tells.
    var seasoned: Bool { episodes.contains { $0.season != nil } }

    /// Where an episode may be looked for: as it aired, then as it is listed.
    public static func pairs(listed: SeasonEpisode?, aired: SeasonEpisode?) -> [SeasonEpisode] {
        var out: [SeasonEpisode] = []
        for p in [aired, listed].compactMap({ $0 }) where p.season >= 1 && p.episode >= 1 && !out.contains(p) { out.append(p) }
        return out
    }
}

/// The entries after one, in the order they came out. `whole`: nothing on the way was out of reach.
public struct AnimeChain: Equatable, Sendable {
    public var ids: [Int]
    public var whole: Bool

    public init(_ ids: [Int], whole: Bool = true) { self.ids = ids; self.whole = whole }
}

public actor AnimeEntries {
    private let http: HTTPClient
    /// AniList's sequels of an entry, without films and extras.
    private let sequels: @Sendable (Int) async -> AnimeChain
    private var pages: [String: AniZip?] = [:]
    private var chains: [Int: AnimeChain] = [:]

    public init(http: HTTPClient, sequels: @escaping @Sendable (Int) async -> AnimeChain) { self.http = http; self.sequels = sequels }

    /// Nil where there is none; throws where it is out of reach.
    private func page(_ key: String) async throws -> AniZip? {
        if let p = pages[key] { return p }
        let r = try await http.send(HTTPRequest("GET", "https://api.ani.zip/mappings?\(key)", headers: ["Accept": "application/json"]))
        guard r.ok || r.status == 404 || r.status == 400 else { throw URLError(.badServerResponse) }
        var p = r.ok ? r.json?.object.map(AniZip.init) : nil
        if p != nil, p!.ids == AnimeEntryIds() { p = nil }
        if pages.count > 200 { pages = [:] }
        pages[key] = .some(p)
        return p
    }

    /// An entry's page by its number on one of the sites, with the numbers the page lacks from elsewhere.
    private func entry(_ e: AnimeEntry) async -> AniZip? {
        var p = (try? await page("\(e.scheme)_id=\(e.id)")) ?? AniZip(JSON.Object())
        switch e.scheme {
        case "kitsu": p.ids.kitsu = p.ids.kitsu ?? e.id
        case "mal": p.ids.mal = p.ids.mal ?? e.id
        case "anilist": p.ids.aniList = p.ids.aniList ?? e.id
        default: break
        }
        if p.ids.mal == nil || p.ids.aniList == nil {
            let source = e.scheme == "mal" ? "myanimelist" : e.scheme
            if let o = try? await Anime.arm(source, e.id, http) {
                let known = ListPlan.ids(arm: o)
                p.ids.mal = p.ids.mal ?? known.mal
                p.ids.aniList = p.ids.aniList ?? known.anilist
                p.ids.kitsu = p.ids.kitsu ?? Anime.kitsuOf(o)
            }
        }
        return p.ids == AnimeEntryIds() ? nil : p
    }

    /// The show's first entry, by how IMDb or TMDB knows it.
    private func base(_ ids: [String]) async -> AniZip? {
        for id in ids {
            if let e = AnimeEntry(id) { return await entry(e) }
            if id.hasPrefix("tt") { if let p = try? await page("imdb_id=\(id.substringBefore(":"))") { return p } }
            else if let t = Tmdb.tmdbId(id), t.kind == "tv" { if let p = try? await page("themoviedb_id=\(t.id)") { return p } }
        }
        return nil
    }

    /// The entry that holds an episode, or the film's; nil for what no list has.
    /// `ids`: the title's own id, then its others.
    public func at(_ ids: [String], videoId: String, listed: SeasonEpisode?, aired: SeasonEpisode?) async -> AnimeAt? {
        if let own = AnimeEntry(videoId) ?? ids.lazy.compactMap({ AnimeEntry($0) }).first {
            guard let p = await entry(own) else { return nil }
            return AnimeAt(ids: p.ids, episode: own.episode ?? listed?.episode ?? 1)
        }
        guard let first = await base(ids) else { return nil }
        guard listed != nil || aired != nil else { return AnimeAt(ids: first.ids, episode: 1) }
        let pairs = AniZip.pairs(listed: listed, aired: aired)
        if let n = first.number(pairs) { return AnimeAt(ids: first.ids, episode: n) }
        guard let (next, n) = await later(than: first, pairs) else { return nil }
        return AnimeAt(ids: next.ids, episode: n)
    }

    /// The furthest of `videos` in each entry they belong to, in the order they stand on the page.
    public func furthest(_ ids: [String], _ videos: [Video]) async -> [AnimeAt] {
        var out: [AnimeAt] = []
        for v in videos where v.season >= 1 || AnimeEntry(v.id) != nil {
            guard let at = await at(ids, videoId: v.id, listed: SeasonEpisode(season: v.season, episode: v.episode), aired: v.aired) else { return out }
            if let i = out.firstIndex(where: { $0.ids == at.ids }) { out[i].episode = max(out[i].episode, at.episode) } else { out.append(at) }
        }
        return out
    }

    private func chain(after n: Int) async -> AnimeChain {
        if let c = chains[n] { return c }
        let c = await sequels(n)
        if c.whole, !c.ids.isEmpty { chains[n] = c }
        return c
    }

    /// The later entry that holds an episode, and its number there. A season can be two entries, so counting
    /// seasons names the wrong one: the entries' own lists of episodes decide. Only a season that none of them
    /// lists is counted, over the entries whose episodes aren't listed yet, and only if all could be read.
    private func later(than first: AniZip, _ pairs: [SeasonEpisode]) async -> (AniZip, Int)? {
        guard let want = pairs.first, let n = first.ids.aniList else { return nil }
        func named(_ id: Int, _ number: Int) async -> (AniZip, Int)? { await entry(AnimeEntry(scheme: "anilist", id: id)).map { ($0, number) } }
        let chain = await chain(after: n)
        var whole = chain.whole, all: [(id: Int, page: AniZip?)] = []
        for id in chain.ids {
            do {
                let p = try await page("anilist_id=\(id)")
                if let p, p.seasoned, let k = p.number([want]) { return await named(id, k) }
                all.append((id, p))
            } catch { whole = false }
        }
        guard whole else { return nil }

        let listing = all.compactMap { e in e.page.flatMap { $0.lists(want.season) ? (id: e.id, page: $0, end: $0.end(of: want.season)) : nil } }
        if var last = listing.first {
            // Just out: its season's last entry doesn't list it yet.
            for e in listing where e.end > last.end { last = e }
            guard want.episode > last.end, let k = last.page.number([.init(season: want.season, episode: last.end)]) else { return nil }
            return await named(last.id, k + want.episode - last.end)
        }
        if first.lists(want.season) { return nil }
        for p in pairs.dropFirst() { for e in all { if let page = e.page, page.seasoned, let k = page.number([p]) { return await named(e.id, k) } } }
        var count = first.lastSeason
        for e in all {
            if let page = e.page, page.seasoned { count = max(count, page.lastSeason); continue }
            count += 1
            if count == want.season { return await named(e.id, want.episode) }
        }
        return nil
    }

    /// The entry a season on the page belongs to, with the page's episodes that are its, in its order.
    public func part(_ m: Meta, season: Int) async -> (ids: AnimeEntryIds, videos: [Video])? {
        let shown = m.videos.filter { $0.season == season }.sorted { $0.episode < $1.episode }
        guard let one = shown.first else { return nil }
        let ids = [m.id] + (m.imdbId.map { [$0] } ?? [])
        if let own = AnimeEntry(m.id) { return await entry(own).map { ($0.ids, m.videos.filter { $0.season >= 1 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }) } }
        guard let first = await base(ids) else { return nil }
        func inside(_ p: AniZip) -> [Video] {
            m.videos.compactMap { v in p.number(AniZip.pairs(listed: .init(season: v.season, episode: v.episode), aired: v.aired)).map { ($0, v) } }.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let pairs = AniZip.pairs(listed: .init(season: one.season, episode: one.episode), aired: one.aired)
        if first.number(pairs) != nil { return (first.ids, inside(first)) }
        guard let (next, _) = await later(than: first, pairs) else { return nil }
        let its = next.seasoned ? inside(next) : []
        return (next.ids, its.isEmpty ? shown : its)
    }
}

extension Browsing {
    /// The anime entries as the lists count them, asked with this session's connection.
    public func animeEntries() -> AnimeEntries {
        let aniList = aniList
        return AnimeEntries(http: http) { await AnimeSequels.after($0) { try? await aniList.ask(AnimeSequels.query, ["id": JSON($0)])["Media"]?.object } }
    }
}

/// anilist/relations.ts animeRelations: the seasons after an entry.
enum AnimeSequels {
    static let query = """
        query ($id: Int) { Media(id: $id, type: ANIME) { relations { edges { relationType(version: 2)
          node { id format seasonYear startDate { year } title { english romaji userPreferred } } } } } }
        """

    static func after(_ id: Int, ask: (Int) async -> JSON.Object?) async -> AnimeChain {
        var seen: Set<Int> = [id], found: [(id: Int, year: Int, format: String?)] = [], all = 0, whole = true
        var line = [(id: id, way: 0)]
        while !line.isEmpty, all < 20 {
            var next: [(id: Int, way: Int)] = []
            for at in line {
                let answer = await ask(at.id)
                if answer == nil { whole = false }
                for e in answer?.object("relations")?.array("edges") ?? [] {
                    guard let kind = e["relationType"].content, kind == "SEQUEL" || kind == "PREQUEL", let n = e["node"].object, let id = n.int("id"),
                          n.content("format") != "MOVIE", seen.insert(id).inserted else { continue }
                    let way = at.way + (kind == "SEQUEL" ? 1 : -1)
                    all += 1
                    next.append((id, way))
                    if way >= 0 { found.append((id, n.int("seasonYear") ?? n.object("startDate")?.int("year") ?? .max, n.content("format"))) }
                }
            }
            line = next
        }
        // One without a year isn't out yet: it comes last.
        return AnimeChain(found.filter { $0.format != "OVA" && $0.format != "SPECIAL" }.stableSorted { $0.year < $1.year }.map(\.id), whole: whole && all < 20)
    }
}
