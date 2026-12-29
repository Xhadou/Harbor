import Foundation

// The Anime page (anime.tsx, anime-rows.tsx, jikan.ts, anime-catalog-client.ts): MyAnimeList's
// lists from Jikan's mirrors, AniList's charts, and the profile's own lists on both.

/// MyAnimeList's lists, asked one after another with the pause each mirror wants. When the first
/// fails, the second stands in and the first is left alone for a minute. A list is kept six hours.
actor AnimeCatalogs {
    private struct Source { let base: String; let pause: Int; var next = 0; var downUntil = 0 }

    private var sources = [Source(base: Anime.base, pause: 550), Source(base: Anime.fallback, pause: 1100)]
    private let http: HTTPClient
    private let hideAdult: Bool
    private let naming: AnimeNaming
    private let clock: BrowseClock
    private let sleep: @Sendable (Int) async throws -> Void
    private let turn = RequestGate(1)
    private var kept: [String: (until: Int, items: Packed)] = [:]

    init(http: HTTPClient, hideAdult: Bool, naming: AnimeNaming = .english, clock: BrowseClock, sleep: @escaping @Sendable (Int) async throws -> Void) {
        self.http = http; self.hideAdult = hideAdult; self.naming = naming; self.clock = clock; self.sleep = sleep
    }

    /// A page of a list as cards, each show once by its first season. The cards are `mal:N`; the title page finds their Kitsu entry.
    func list(_ path: String, page: Int = 1) async throws -> [Meta] { cards(try await raw(path, page: page)) }

    func cards(_ items: [JSON.Object]) -> [Meta] { Anime.parse(["data": .array(items.map(JSON.object))], naming: naming) }

    /// The entries as they came, adult ones left out.
    func raw(_ path: String, page: Int = 1, limit: Int = 25) async throws -> [JSON.Object] {
        let address = path + (path.contains("?") ? "&" : "?") + "limit=\(limit)&sfw=true&page=\(page)"
        if let hit = kept[address], hit.until > clock.now(), let items = hit.items.json?.array { return items.compactMap(\.object) }
        let all = try await turn.run { try await self.ask(address) }
        let items = all.filter { !hideAdult || !AdultText.matches($0.content("title_english"), $0.content("title"), $0.content("title_japanese")) }
        // Searches would push the page's own lists out (jikan-cache.ts).
        if !path.contains("q=") { kept[address] = (clock.now() + 6 * 3_600_000, Packed(.array(items.map(JSON.object)))) }
        return items
    }

    private func ask(_ address: String) async throws -> [JSON.Object] {
        var failure = BrowseFailure.unreachable
        for i in sources.indices where sources[i].downUntil <= clock.now() {
            let wait = sources[i].next - clock.now()
            if wait > 0 { try await sleep(wait) }
            let url = sources[i].base + address
            let answer = await within(12_000) { [http] in try await http.send(HTTPRequest("GET", url, headers: ["Accept": "application/json"])) }
            try Task.checkCancellation()
            sources[i].next = clock.now() + sources[i].pause
            if let answer, answer.ok, let list = answer.json?["data"]?.array {
                sources[i].downUntil = 0
                return list.compactMap(\.object)
            }
            if let answer { failure = .refused(answer.status) }
            // A bad question says nothing about the mirror; a busy one is soon free again.
            let rest = switch answer?.status { case 400, 404, 422: 0; case 429: 2000; default: 60_000 }
            sources[i].downUntil = clock.now() + rest
        }
        throw failure
    }
}

/// AniList's public charts and search. Its limit is shared by everything asked without a sign-in,
/// so once it says stop, nothing is asked for a minute (anilist/client.ts).
actor AniListBrowse {
    private let http: HTTPClient
    private let clock: BrowseClock
    let naming: AnimeNaming
    private var quietUntil = 0

    init(http: HTTPClient, naming: AnimeNaming = .english, clock: BrowseClock) { self.http = http; self.naming = naming; self.clock = clock }

    static let fields = "id idMal title { romaji english native userPreferred } coverImage { extraLarge large } bannerImage format averageScore seasonYear countryOfOrigin description status"

    func ask(_ query: String, _ variables: JSON.Object, token: String? = nil) async throws -> JSON.Object {
        if token == nil, quietUntil > clock.now() { throw BrowseFailure.refused(429) }
        var headers = ["Accept": "application/json"]
        headers["Authorization"] = token.map { "Bearer \($0)" }
        let r: HTTPResponse
        do {
            r = try await http.send(.json("POST", "https://graphql.anilist.co", ["query": .string(query), "variables": .object(variables)], headers: headers))
        } catch is CancellationError { throw CancellationError() } catch { throw BrowseFailure.unreachable }
        if r.status == 429, token == nil { quietUntil = clock.now() + 60_000 }
        guard r.ok, let data = r.json?["data"]?.object else { throw BrowseFailure.refused(r.status) }
        return data
    }

    /// `sort`: "TRENDING_DESC", "SCORE_DESC"; fifty at most a page. What isn't out yet is left out.
    func chart(_ sort: String, count: Int = 50, page: Int = 1) async throws -> [Media] {
        let data = try await ask(
            "query ($page: Int, $count: Int, $sort: [MediaSort]) { Page(page: $page, perPage: $count) { media(type: ANIME, sort: $sort, isAdult: false) { \(Self.fields) } } }",
            ["page": JSON(page), "count": JSON(count), "sort": [.string(sort)]])
        return (data["Page"]?["media"]?.array ?? []).compactMap { Media($0, naming) }.filter { !$0.unreleased }
    }

    func search(_ text: String, count: Int) async throws -> [Media] {
        let data = try await ask(
            "query ($q: String, $count: Int) { Page(perPage: $count) { media(search: $q, type: ANIME, sort: SEARCH_MATCH) { \(Self.fields) } } }",
            ["q": .string(text), "count": JSON(count)])
        return (data["Page"]?["media"]?.array ?? []).compactMap { Media($0, naming) }
    }

    struct Media: Hashable, Sendable {
        var meta: Meta
        var format: String?
        var country: String?
        var unreleased: Bool

        /// to-meta.ts: by its MyAnimeList id where it has one.
        init?(_ j: JSON, _ naming: AnimeNaming = .english) {
            guard let o = j.object, let id = o.int("id"), let t = o.object("title"),
                  let name = naming.pick(english: t.content("english"), romaji: t.content("romaji") ?? t.content("userPreferred"), native: t.content("native")) else { return nil }
            format = o.content("format")
            country = o.content("countryOfOrigin")
            unreleased = o.content("status") == "NOT_YET_RELEASED"
            let cover = o.object("coverImage")
            meta = Meta(
                id: o.int("idMal").map { "mal:\($0)" } ?? "anilist:\(id)", type: format == "MOVIE" ? "movie" : "series", name: name,
                poster: cover?.content("large") ?? cover?.content("extraLarge"), background: o.content("bannerImage"),
                description: o.content("description")?.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: [.regularExpression, .caseInsensitive])
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed,
                releaseInfo: o.int("seasonYear").map(String.init), imdbRating: o.double("averageScore").map { Num.oneDecimal($0 / 10) })
        }
    }
}

/// The profile's own MyAnimeList or AniList lists as rows ("Your MAL: Watching").
public enum AnimeShelves {
    private static let mal = [("watching", "Watching", "watching"), ("planning", "Plan to Watch", "plan_to_watch"), ("completed", "Completed", "completed"), ("onhold", "On Hold", "on_hold"), ("dropped", "Dropped", "dropped")]
    private static let aniList = [
        ("watching", "Watching", ["CURRENT", "REPEATING"]), ("planning", "Plan to Watch", ["PLANNING"]), ("completed", "Completed", ["COMPLETED"]),
        ("paused", "On Hold", ["PAUSED"]), ("dropped", "Dropped", ["DROPPED"]),
    ]

    /// `entries` are the `data` of every page of `/users/@me/animelist`.
    static func ofMal(_ entries: [JSON], naming: AnimeNaming = .english) -> [BrowseRow] {
        var seen = Set<Int>()
        let all = entries.compactMap { e -> (status: String, at: String, meta: Meta)? in
            guard let n = e["node"]?.object, let id = n.int("id"), let name = naming.ofMal(n), let s = n.object("my_list_status"),
                  let status = s.content("status"), seen.insert(id).inserted else { return nil }
            let art = n.object("main_picture")
            return (status, s.content("updated_at") ?? "", Meta(
                id: "mal:\(id)", type: n.content("media_type") == "movie" ? "movie" : "series", name: name,
                poster: art?.content("large") ?? art?.content("medium"), imdbRating: n.double("mean").map(Num.oneDecimal)))
        }
        return mal.compactMap { key, title, status in
            var of = all.filter { $0.status == status }
            if key == "watching" || key == "completed" { of = of.stableSorted { (ISODate.instantMs($0.at) ?? 0) > (ISODate.instantMs($1.at) ?? 0) } }
            return of.isEmpty ? nil : BrowseRow(key: "mal:\(key)", title: "Your MAL: \(title)", items: of.map(\.meta))
        }
    }

    /// The five states, then the profile's custom lists by their names. A title AniList files
    /// under two of the states' lists shows once.
    static func ofAniList(_ data: JSON.Object, naming: AnimeNaming = .english) -> [BrowseRow] {
        var by: [String: [Meta]] = [:], custom: [BrowseRow] = []
        var seen = Set<Int>()
        for list in (data["MediaListCollection"]?["lists"]?.array ?? []).compactMap(\.object) {
            let entries = (list.array("entries") ?? []).compactMap { $0["media"] }
            if list.bool("isCustomList") == true {
                let metas = entries.compactMap { AniListBrowse.Media($0, naming)?.meta }
                if let name = list.content("name")?.trimmed.nilIfBlank, !metas.isEmpty { custom.append(BrowseRow(key: "anilist:custom:\(name)", title: "Your AniList: \(name)", items: metas)) }
            } else if let status = list.content("status") {
                by[status, default: []] += entries.compactMap { m in
                    guard let id = m["id"]?.looseInt, seen.insert(id).inserted else { return nil }
                    return AniListBrowse.Media(m, naming)?.meta
                }
            }
        }
        return aniList.compactMap { key, title, states in
            let metas = states.flatMap { by[$0] ?? [] }
            return metas.isEmpty ? nil : BrowseRow(key: "anilist:\(key)", title: "Your AniList: \(title)", items: metas)
        } + custom
    }
}

extension Browsing {
    /// The Anime page. `addons` are the installed addons' catalogues (only the anime ones show),
    /// `own` the catalogues and collections the profile pinned here. Its lists on MyAnimeList and
    /// AniList come from `animeShelves`, over these rows.
    public func anime(addons: [AddonCatalogue] = [], own: [RowSpec] = [], seen: SeenTitles = SeenTitles()) -> RowsLoader {
        if viewer.isKid { return kids() }
        func mal(_ key: String, _ title: String, _ path: String, pool: String = "general", ranked: Bool = false, whole: Bool = false) -> RowSpec {
            var r = RowSpec(key, title, ranked: ranked, repeats: whole) { [animeCatalogs] in try await animeCatalogs.list(path, page: $0) }
            r.pool = pool
            return r
        }
        func chart(_ key: String, _ title: String, _ sort: String, _ pages: Int) -> RowSpec {
            RowSpec(key, title, repeats: true, pages: pages > 1) { [aniList] page in page > pages ? [] : Self.franchises(try await aniList.chart(sort, page: page)) }
        }
        func era(_ from: Int, _ title: String) -> RowSpec {
            mal("era-\(from)s", title, "/anime?start_date=\(from)-01-01&end_date=\(from + 9)-12-31&order_by=score&sort=desc&min_score=7.5", pool: "era")
        }
        func genre(_ key: String, _ title: String, _ id: Int) -> RowSpec {
            mal("genre-\(key)", title, "/anime?genres=\(id)&order_by=score&sort=desc&min_score=7", pool: "genre")
        }
        let rows = [
            chart("anilistTrending", "Trending on AniList", "TRENDING_DESC", 1),
            chart("anilistTop100", "Top 100 on AniList", "SCORE_DESC", 2),
            mal("airing", "Airing Now", "/seasons/now"),
            mal("top-airing", "Top Airing on MAL", "/top/anime?filter=airing", ranked: true),
            mal("upcoming", "Upcoming Season", "/seasons/upcoming", whole: true),
            mal("top-tv", "Top Series on MAL", "/top/anime?type=tv", ranked: true),
            mal("top-movies", "Top Movies on MAL", "/top/anime?type=movie"),
            mal("popular", "Most Popular on MAL", "/top/anime?filter=bypopularity"),
            mal("all-time", "Top Rated on MAL", "/top/anime"),
            { var r = RowSpec("gems", "Hidden Gems on MAL") { [animeCatalogs] in try await animeCatalogs.gems($0) }; r.pool = "general"; return r }(),
            era(2020, "2020s Hits"), era(2010, "2010s Classics"), era(2000, "2000s Era"), era(1990, "Foundation Years (90s)"),
            genre("action", "Action & Adventure", 1), genre("romance", "Romance", 22), genre("slice", "Slice of Life", 36), genre("mecha", "Mecha", 18),
            genre("fantasy", "Fantasy", 10), genre("scifi", "Sci-Fi", 24), genre("psych", "Psychological", 40), genre("horror", "Horror & Supernatural", 14),
        ]
        // An addon's row by the name of one that is here already is that row.
        var names = Set(rows.map { AddonCatalogue.plainName($0.title) })
        let extra = addons.filter { names.insert(AddonCatalogue.plainName($0.name)).inserted }.map { c in
            let pages = CataloguePages(client: catalogues, catalogue: c)
            return RowSpec("addon:\(c.key)", c.name, addon: c.addon, repeats: true) { [options] page in
                let got = try await pages.page(page)
                return c.isAnime(got) ? got.filter { !options.hideAdult || !AdultText.matches($0.name) } : []
            }
        }
        return RowsLoader(
            rows + extra + held(own), rules: RowRules(repeats: .franchise, least: 1, most: 80, fullPage: 12, mostPages: 5, leastPage: 12, fill: 12),
            hero: { [aniList, options] in
                let all = Self.franchises(try await aniList.chart("TRENDING_DESC").filter { !options.hiddenOrigins.contains($0.country ?? "") }).filter { $0.background != nil }
                let new = options.hideWatchedAnime ? all.filter { !seen.has($0) } : all
                return Array((new.isEmpty ? all : new).prefix(12))
            })
    }

    /// The profile's lists where it is signed in to MyAnimeList or AniList, over the page's rows.
    /// Throws when neither could be read; a kid has none.
    public func animeShelves(mal: TrackerSession?, aniList session: TrackerSession?) async throws -> [BrowseRow] {
        if viewer.isKid { return [] }
        async let mine = mal.asyncMap { try await malShelves($0) }
        async let theirs = session.asyncMap { try await aniListShelves($0) }
        var failure: Error?
        var out: [BrowseRow] = []
        do { out += try await mine ?? [] } catch { failure = error }
        do { out += try await theirs ?? [] } catch { failure = error }
        if out.isEmpty, let failure { throw failure }
        return out
    }

    private func malShelves(_ s: TrackerSession) async throws -> [BrowseRow] {
        let base = "https://api.myanimelist.net/v2/users/@me/animelist"
        var next: String? = base + "?fields=my_list_status,mean,main_picture,alternative_titles,media_type&nsfw=\(!options.hideAdult)&limit=1000"
        var entries: [JSON] = []
        // Only ever MyAnimeList's own next page: the sign-in goes with it.
        while let url = next, url.startsWith(base) {
            let r: HTTPResponse
            do { r = try await http.send(HTTPRequest("GET", url, headers: ["Accept": "application/json", "Authorization": "Bearer \(s.access)"])) } catch is CancellationError { throw CancellationError() } catch { throw BrowseFailure.unreachable }
            guard r.ok, let o = r.json?.object else { throw BrowseFailure.refused(r.status) }
            entries += o.array("data") ?? []
            next = o.object("paging")?.content("next")
        }
        return AnimeShelves.ofMal(entries, naming: options.animeNaming)
    }

    private func aniListShelves(_ s: TrackerSession) async throws -> [BrowseRow] {
        guard let user = s.userId else { return [] }
        let data = try await aniList.ask(
            "query ($user: Int) { MediaListCollection(userId: $user, type: ANIME) { lists { status name isCustomList entries { media { \(AniListBrowse.fields) } } } } }",
            ["user": JSON(user)], token: s.access)
        let own = AnimeShelves.ofAniList(data, naming: options.animeNaming)
        // What others liked after them comes first; without it the lists stand alone.
        let lists = (data["MediaListCollection"]?["lists"]?.array ?? []).compactMap(\.object)
        func ids(_ l: JSON.Object) -> [Int] { (l.array("entries") ?? []).compactMap { $0["media"]?["id"]?.looseInt } }
        let seeds = ["COMPLETED", "CURRENT", "REPEATING"].flatMap { s in lists.filter { $0.content("status") == s && $0.bool("isCustomList") != true }.flatMap(ids) }
        let liked = Self.franchises((try? await aniList.recommended(after: seeds, not: Set(lists.flatMap(ids)))) ?? []).filter { !options.hideAdult || !AdultText.matches($0.name) }
        return (liked.count >= 4 ? [BrowseRow(key: "anilist:recommended", title: "Recommended for you", items: Array(liked.prefix(40)))] : []) + own
    }

    /// Each show once, by the name without its season.
    static func franchises(_ list: [AniListBrowse.Media]) -> [Meta] {
        var seen = Set<String>()
        return list.compactMap { m in
            guard seen.insert(Anime.franchiseKey(m.meta.name)).inserted else { return nil }
            var meta = m.meta
            meta.name = Anime.franchiseName(meta.name)
            return meta
        }
    }
}

extension Optional where Wrapped: Sendable {
    func asyncMap<T: Sendable>(_ f: @Sendable (Wrapped) async throws -> T) async rethrows -> T? {
        if let v = self { try await f(v) } else { nil }
    }
}

extension AnimeCatalogs {
    private static let sequel = try! NSRegularExpression(
        pattern: "\\b(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|Final|Last|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth)\\s+(?:Season|Cour|Part)\\b|\\bSeason\\s+\\d+\\b|\\bS\\d+\\b|\\b(?:Part|Cour)\\s+\\d+\\b|\\s(?:II|III|IV|V|VI|VII|VIII|IX|X)$",
        options: .caseInsensitive)

    /// jikan.ts `jikanUnderratedGems`: well liked, little seen, the first of their series.
    func gems(_ page: Int) async throws -> [Meta] {
        let path = "/anime?order_by=members&sort=asc&min_score=7.8&type=tv"
        let both = try await raw(path, page: page * 2 - 1) + raw(path, page: page * 2)
        var seen = Set<Int>()
        let good = both.filter { a in
            guard let id = a.int("mal_id"), a.int("members") ?? 0 <= 350_000, a.int("scored_by") ?? 0 >= 4000 else { return false }
            let names = ["title_english", "title", "title_japanese"].compactMap { a.content($0) }
            if names.contains(where: { Self.sequel.firstMatch(in: $0, range: NSRange(location: 0, length: $0.utf16.count)) != nil }) { return false }
            return seen.insert(id).inserted
        }
        return cards(good.stableSorted { $0.double("score") ?? 0 > $1.double("score") ?? 0 })
    }
}
