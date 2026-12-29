import Foundation

/// What a search has found so far.
public struct SearchResults: Hashable, Sendable {
    /// The first result, shown large: a film, a show or an anime.
    public var top: Meta?
    public var people: [PersonHit] = []
    public var movies: [Meta] = []
    public var shows: [Meta] = []
    public var anime: [AnimeHit] = []
    /// A genre or a year to open instead.
    public var intent: SearchIntent?
    /// Each installed addon that can be searched, in the installed order, from the start.
    public var addons: [AddonAnswer] = []
    /// TMDB should have been asked and didn't answer: nothing found is not the whole truth.
    public var tmdbUnavailable = false

    public struct AddonAnswer: Hashable, Sendable, Identifiable {
        public enum State: Hashable, Sendable { case pending, ok, empty, failed }
        public let id: String
        public let name: String
        public let logo: String?
        public var state: State = .pending
        /// What it found that isn't in Movies or Shows already.
        public var titles: [Meta] = []
    }

    public var isEmpty: Bool {
        top == nil && people.isEmpty && movies.isEmpty && shows.isEmpty && anime.isEmpty && addons.allSatisfy(\.titles.isEmpty)
    }
}

/// Search as it is typed (search-context.tsx): titles and people from TMDB, titles from Cinemeta
/// and the installed addons, anime from three lists, each shown as it answers. A new query stops
/// the one before it, whose late answers are dropped. A kid's profile has no search,
/// or only films and shows of its age (`children`): no people, anime or addons, and each title asked about by `KidsGate`.
///
///     let search = TitleSearch(browsing: browsing, addons: await shelf.read())
///     for await shown in await search.updates() { … }
///     await search.type(text)          // on every change of the box
///     RecentSearches(store, profile: id).add(text)   // when a result is opened or Return pressed
public actor TitleSearch {
    public struct Shown: Hashable, Sendable {
        public enum Status: Hashable, Sendable { case idle, typing, loading, done }
        public var query = ""
        public var status = Status.idle
        public var results = SearchResults()

        /// Everything answered and there is nothing: only then may the page say so.
        public var noResults: Bool { status == .done && results.isEmpty && !results.tmdbUnavailable }
    }

    public private(set) var shown = Shown()
    private let browsing: Browsing
    private var catalogues: [SearchableCatalogue]
    /// `searchTmdbTopMatch`: TMDB's best match goes before an addon's.
    private let tmdbFirst: Bool
    private let children: Bool
    private var request = 0
    private var running: Task<Void, Never>?
    private var listeners: [Int: AsyncStream<Shown>.Continuation] = [:]
    private var nextListener = 0
    /// The last answers, a minute each.
    private var kept: [(key: String, until: Int, part: Part)] = []

    static let wait = 180
    private static let sourceLimit = 8000, addonLimit = 20_000

    fileprivate enum Part: Sendable {
        case tmdb([BrowseTitle], [PersonHit])
        case cinemeta([Meta], [Meta])
        case anime([AnimeHit])
    }
    private struct Found {
        var tmdb: (titles: [BrowseTitle], people: [PersonHit])?
        var tmdbFailed = false
        var cinemeta: (movies: [Meta], shows: [Meta]) = ([], [])
        var anime: [AnimeHit] = []
        /// By catalogue; nil while it hasn't answered.
        var addons: [[Meta]?]
        var addonFailed: Set<Int> = []
    }

    public init(browsing: Browsing, addons: [JSON.Object], tmdbFirst: Bool = true, children: Bool = false) {
        self.browsing = browsing; self.tmdbFirst = tmdbFirst; self.children = children
        catalogues = browsing.viewer.isKid ? [] : Self.asked(addons)
    }

    /// Six catalogues of an addon at most, so one with fifty doesn't hold up the rest.
    private static func asked(_ addons: [JSON.Object]) -> [SearchableCatalogue] {
        var count: [String: Int] = [:]
        return SearchableCatalogue.of(addons).filter { c in count[c.addonId, default: 0] += 1; return count[c.addonId]! <= 6 }
    }

    public func updates() -> AsyncStream<Shown> {
        let (stream, out) = AsyncStream.makeStream(of: Shown.self, bufferingPolicy: .bufferingNewest(1))
        let id = nextListener
        nextListener += 1
        listeners[id] = out
        out.onTermination = { _ in Task { await self.drop(id) } }
        out.yield(shown)
        return stream
    }

    private func drop(_ id: Int) { listeners[id] = nil }
    private func tell() { for l in listeners.values { l.yield(shown) } }

    /// The box now reads this. The search itself starts once the typing pauses.
    public func type(_ text: String) {
        if searchKey(text) == searchKey(shown.query), shown.status != .idle { shown.query = text; return }
        start(text, after: Self.wait)
    }

    /// The addons changed: the same query is asked of the new ones.
    public func use(_ addons: [JSON.Object]) {
        let next = browsing.viewer.isKid ? [] : Self.asked(addons)
        guard next != catalogues else { return }
        catalogues = next
        retry()
    }

    /// The same query again, for an addon that didn't answer.
    public func retry() { start(shown.query, after: 0) }

    /// Waits for the query there is to be answered in full.
    public func finished() async -> Shown {
        while let r = running, request != 0 {
            let id = request
            await r.value
            if id == request { break }
        }
        return shown
    }

    private func start(_ text: String, after ms: Int) {
        running?.cancel()
        running = nil
        request += 1
        let id = request, query = text.trimmed
        shown = Shown(query: text)
        guard !query.isEmpty, children || !browsing.viewer.isKid else { tell(); return }
        shown.status = .typing
        tell()
        running = Task { await self.run(id, query, after: ms) }
    }

    private func run(_ id: Int, _ query: String, after ms: Int) async {
        if ms > 0 { try? await browsing.sleep(ms) }
        guard id == request, !Task.isCancelled else { return }
        shown.status = .loading
        var found = Found(addons: Array(repeating: nil, count: catalogues.count))
        let asked = catalogues, client = browsing.catalogues, lanes = RequestGate(8)
        show(found, query, id)
        await withTaskGroup(of: (Int, Part?, [Meta]?).self) { group in
            // Negative numbers are the three public sources, the others a catalogue each.
            if browsing.tmdb.hasKey { group.addTask { (-3, await self.kept("tmdb", query) { try await self.fit(self.browsing.searchTmdb(query)) }, nil) } }
            group.addTask { (-2, await self.kept("cinemeta", query) { try await self.fit(self.browsing.searchCinemeta(query)) }, nil) }
            if !browsing.options.hideAnime, !browsing.viewer.isKid { group.addTask { (-1, await self.kept("anime", query) { .anime(try await self.browsing.searchAnime(query)) }, nil) } }
            for (i, c) in asked.enumerated() {
                group.addTask { (i, nil, await within(Self.addonLimit) { try await lanes.run { try await client.titles(c.url(query)).from(c.base).collections(c.isCollections) } }) }
            }
            for await (i, part, titles) in group {
                switch (i, part) {
                case (_, .tmdb(let t, let p)): found.tmdb = (t, p)
                case (_, .cinemeta(let m, let s)): found.cinemeta = (m, s)
                case (_, .anime(let a)): found.anime = a
                case (-3, nil): found.tmdbFailed = true
                case (0..., nil):
                    if let titles {
                        found.addons[i] = titles.map { t in var t = t; if t.type.isEmpty { t.type = asked[i].type }; return t }
                    } else { found.addons[i] = []; found.addonFailed.insert(i) }
                default: break
                }
                show(found, query, id)
            }
        }
        guard id == request, !Task.isCancelled else { return }
        shown.status = .done
        tell()
    }

    /// What a kid's profile may see of it.
    private func fit(_ part: Part) async -> Part {
        guard browsing.viewer.isKid else { return part }
        switch part {
        case .tmdb(let titles, _): return .tmdb(await browsing.gate.filter(titles) { ($0.meta.id, $0.meta.type) }, [])
        case .cinemeta(let films, let shows): return await .cinemeta(browsing.gate.allowed(films), browsing.gate.allowed(shows))
        case .anime: return .anime([])
        }
    }

    /// A source's answer, from the last minute where it was asked then; nil when it fails or takes too long.
    private func kept(_ source: String, _ query: String, _ ask: @escaping @Sendable () async throws -> Part) async -> Part? {
        let key = "\(source) \(searchKey(query))", now = browsing.clock.now()
        kept.removeAll { $0.until <= now }
        if let hit = kept.first(where: { $0.key == key }) { return hit.part }
        guard let part = await within(Self.sourceLimit, ask) else { return nil }
        kept.append((key, browsing.clock.now() + 60_000, part))
        if kept.count > 48 { kept.removeFirst() }
        return part
    }

    private func show(_ f: Found, _ query: String, _ id: Int) {
        guard id == request, !Task.isCancelled else { return }
        shown.results = results(f, query)
        tell()
    }

    private func results(_ f: Found, _ query: String) -> SearchResults {
        let hide = browsing.options.hideAnime
        func plain(_ l: [Meta]) -> [Meta] { hide ? l.filter { !$0.looksAnime } : l }
        var r = SearchResults()
        r.intent = browsing.viewer.isKid ? nil : SearchIntent.of(query)
        r.tmdbUnavailable = f.tmdbFailed
        r.anime = f.anime
        r.people = f.tmdb?.people ?? []

        // The addons' films and shows, one catalogue of each addon at a time, so the last
        // addon's are not pushed out by the first one's.
        var turnOf: [Int] = [], seenOf: [String: Int] = [:]
        for c in catalogues { turnOf.append(seenOf[c.addonId, default: 0]); if c.type == "movie" || c.type == "series" { seenOf[c.addonId, default: 0] += 1 } }
        let turns = catalogues.indices.filter { catalogues[$0].type == "movie" || catalogues[$0].type == "series" }.stableSorted { turnOf[$0] < turnOf[$1] }.prefix(24)
        var ids = Set<String>(), films: [Meta] = [], series: [Meta] = []
        for i in turns {
            for m in (f.addons[i] ?? []).prefix(catalogues[i].isLong ? 100 : 20) where ids.insert(m.id).inserted {
                if catalogues[i].type == "series" || m.type == "series" { series.append(m) } else { films.append(m) }
            }
        }
        let most = catalogues.indices.contains { catalogues[$0].isLong && f.addons[$0]?.isEmpty == false } ? 100 : 20
        func merged(_ kind: String, _ addon: [Meta], _ cine: [Meta]) -> [Meta] {
            let own = Array((f.tmdb?.titles ?? []).filter { $0.kind == kind }.cards.prefix(12))
            return plain(dedupeByTitle(mergeMetas(mergeMetas(own, addon, most: most), cine, most: most)).filter { !isAnimeTwin($0, f.anime) })
        }
        r.movies = merged("movie", films, f.cinemeta.movies)
        r.shows = merged("tv", series, f.cinemeta.shows)

        let listed = Set((r.movies + r.shows).map(\.id))
        var order: [String] = []
        for c in catalogues where !order.contains(c.addonId) { order.append(c.addonId) }
        var whole: [[Meta]] = []
        r.addons = order.map { addon in
            let of = catalogues.indices.filter { catalogues[$0].addonId == addon }, c = catalogues[of[0]]
            var mine = Set<String>()
            let titles = Array(plain(of.flatMap { f.addons[$0] ?? [] }.filter { mine.insert($0.id).inserted }).prefix(c.isLong ? 100 : 14))
            whole.append(titles)
            // One answer is enough to show; failed is when none of its catalogues gave any.
            let state: SearchResults.AddonAnswer.State = !titles.isEmpty ? .ok
                : of.contains { f.addons[$0] == nil } ? .pending : of.allSatisfy(f.addonFailed.contains) ? .failed : .empty
            return .init(id: addon, name: c.addon, logo: c.logo, state: state, titles: titles.filter { !listed.contains($0.id) })
        }
        let popular = plain((f.tmdb?.titles ?? []).reduce(nil as BrowseTitle?) { best, t in
            t.meta.poster != nil && t.popularity > (best?.popularity ?? -1) ? t : best
        }.map { [$0.meta] } ?? []).first
        let addon = addonTopMatch(whole, query)
        let top = chooseTopMatch(configured: tmdbFirst ? popular ?? addon : addon ?? popular, anime: f.anime, query: query, movies: r.movies, shows: r.shows)
        r.top = top.flatMap { plain([$0]).first }
        return r
    }
}

extension Browsing {
    /// TMDB's films, shows and people for these words, people a slip of the keys away included.
    fileprivate func searchTmdb(_ query: String) async throws -> TitleSearch.Part {
        var params = ["query": query, "include_adult": "false"]
        if !options.translateTitles { params["language"] = "en-US" }
        let all = try await tmdb.get("search/multi", params)["results"]?.array ?? []
        let titles = try await tmdb.read(all, path: "search/multi", kind: { ["movie", "tv"].contains($0["media_type"]?.text) ? $0["media_type"]?.text : nil }, params: params).filter { $0.meta.poster != nil && !$0.adult }
        var people = all.filter { $0["media_type"]?.text == "person" && $0["adult"]?.looseBool != true }.compactMap(PersonHit.init)
        let words = query.split(whereSeparator: \.isWhitespace)
        if words.count >= 2, !people.isEmpty || titles.isEmpty, let longest = words.filter({ $0.count >= 3 }).max(by: { $0.count < $1.count }) {
            let more = (try? await tmdb.get("search/person", ["query": String(longest), "include_adult": "false", "language": "en-US"]))?["results"]?.array ?? []
            var ids = Set(people.map(\.id))
            people += more.filter { $0["adult"]?.looseBool != true }.compactMap(PersonHit.init).filter { nameClose($0.name, to: query) && ids.insert($0.id).inserted }
        }
        return .tmdb(titles, Array(people.stableSorted { $0.popularity > $1.popularity }.prefix(10)))
    }

    fileprivate func searchCinemeta(_ query: String) async throws -> TitleSearch.Part {
        if query.count < 2 { return .cinemeta([], []) }
        async let films = try? cinemeta.search("movie", query), series = try? cinemeta.search("series", query)
        // Neither answered: that isn't kept as nothing found.
        if await films == nil, await series == nil { throw BrowseFailure.unreachable }
        return await .cinemeta(Array((films ?? []).prefix(12)), Array((series ?? []).prefix(12)))
    }

    /// The same words asked of AniList, MyAnimeList and Kitsu, whose slowest is not waited for long.
    func searchAnime(_ query: String, limit: Int = 8) async throws -> [AnimeHit] {
        if query.count < 2 || viewer.isKid { return [] }
        async let one = within(1500) { [aniList] in try await aniList.search(query, count: limit).map { AnimeHit(meta: $0.meta, format: $0.format, mal: $0.meta.id.startsWith("mal:") ? Int($0.meta.id.dropFirst(4)) : nil) } }
        let naming = options.animeNaming
        async let two = within(1200) { [animeCatalogs] in
            try await animeCatalogs.raw("/anime?q=\(query.queryEncoded)&order_by=popularity&sort=asc", limit: limit).compactMap { o -> AnimeHit? in
                Anime.parse(["data": [.object(o)]], naming: naming).first.map { AnimeHit(meta: $0, format: o.content("type"), mal: o.int("mal_id")) }
            }
        }
        async let three = within(3000) { [http] in
            let r = try await http.send(HTTPRequest("GET", "https://kitsu.io/api/edge/anime?filter%5Btext%5D=\(query.queryEncoded)&page%5Blimit%5D=\(limit)&sort=-userCount", headers: ["Accept": "application/vnd.api+json"]))
            return (r.json?["data"]?.array ?? []).compactMap(AnimeHit.init(kitsu:))
        }
        if await one == nil, await two == nil, await three == nil { throw BrowseFailure.unreachable }
        var mals = Set<Int>(), names = Set<String>()
        let all = await (one ?? []) + (two ?? []) + (three ?? [])
        return Array(all.filter { a in
            let name = a.meta.name.lowercased().trimmed
            if name.isEmpty || a.mal.map(mals.contains) == true || names.contains(name) || (options.hideAdult && AdultText.matches(a.meta.name)) { return false }
            if let m = a.mal { mals.insert(m) }
            names.insert(name)
            return true
        }.prefix(limit))
    }
}

extension AnimeHit {
    init?(kitsu j: JSON) {
        guard let id = j["id"]?.looseInt, let a = j["attributes"]?.object, let name = a.object("titles")?.content("en")?.trimmed.nilIfBlank ?? a.content("canonicalTitle"),
              a.content("ageRating") != "R18" else { return nil }
        let film = a.content("subtype")?.lowercased() == "movie"
        let art = a.object("posterImage")
        self.init(meta: Meta(
            id: "kitsu:\(id)", type: film ? "movie" : "series", name: name, poster: art?.content("medium") ?? art?.content("large"),
            background: a.object("coverImage")?.content("large"), description: a.content("synopsis"), releaseInfo: a.content("startDate")?.take(4),
            imdbRating: a.double("averageRating").map { Num.oneDecimal($0 / 10) }), format: a.content("subtype"), mal: nil)
    }
}

extension Browsing {
    /// People by name, best known first, for the Calendar to follow.
    public func people(named query: String) async -> [PersonHit] {
        let q = query.trimmed
        guard !q.isEmpty, case .tmdb(_, let people)? = try? await searchTmdb(q) else { return [] }
        return Array(people.prefix(8))
    }
}
