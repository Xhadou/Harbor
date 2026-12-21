import Foundation

// Movies, Shows and Kids as the Mac has them (movie-specs.ts, show-specs.ts, kids-specs.ts and the
// three pages): the rows, the big picture and what stands in for them without a TMDB key.

/// Cinemeta's genres the Mac makes rows of when TMDB can't be asked.
private let cinemetaGenres = ["Action", "Drama", "Comedy", "Sci-Fi", "Thriller", "Horror", "Romance", "Animation", "Adventure", "Crime", "Mystery", "Fantasy", "Documentary"]

private func floor(_ score: String?, _ votes: Int?, by sort: String, _ more: [String: String] = [:]) -> [String: String] {
    var p = more
    p["vote_average.gte"] = score
    p["vote_count.gte"] = votes.map(String.init)
    p["sort_by"] = sort
    return p
}

private let popular = "popularity.desc", rated = "vote_average.desc", voted = "vote_count.desc"

extension Browsing {
    /// The Movies page. `lead` are the profile's own rows, first on the page.
    public func movies(lead: [RowSpec] = [], seen: SeenTitles = SeenTitles()) -> RowsLoader {
        if viewer.isKid { return kids(only: "movie") }
        func decade(_ from: Int) -> [String: String] { ["primary_release_date.gte": "\(from)-01-01", "primary_release_date.lte": "\(from + 9)-12-31"] }
        func language(_ code: String) -> [String: String] { ["with_original_language": code] }
        var rows = [
            row("trending", "Trending This Week") { [tmdb] in try await tmdb.trending("movie", page: $0) },
            row("in-theaters", "In Theaters Now") { [tmdb] in try await tmdb.movies("now_playing", page: $0) },
        ]
        rows += Mood.rows(clock).map { row($0.id, $0.title, "movie", $0.params) }
        rows += [
            row("critics-acclaim", "Critics' Picks", "movie", floor("7.6", 2500, by: rated, ["primary_release_date.gte": "2015-01-01"])),
            row("all-time-greats", "All-Time Greats") { [tmdb] in try await tmdb.movies("top_rated", page: $0) },
            row("hidden-gems", "Hidden Gems", "movie", floor("7.6", 200, by: rated, ["vote_count.lte": "1500"])),
            row("under-90", "Quick Watches Under 90", "movie", floor("7.0", 300, by: rated, ["with_runtime.lte": "90", "with_runtime.gte": "70"])),
            row("coming-soon", "Coming to Theaters") { [tmdb] in try await tmdb.movies("upcoming", page: $0) },
            row("decade-2010", "Defining the 2010s", "movie", floor("7.6", 2000, by: voted, decade(2010))),
            row("decade-90", "Essential 90s", "movie", floor("7.6", 1000, by: popular, decade(1990))),
            row("decade-80", "80s Classics", "movie", floor("7.4", 500, by: popular, decade(1980))),
            row("decade-70", "70s Auteurs", "movie", floor("7.4", 300, by: rated, decade(1970))),
            blackAndWhite,
            row("lang-jp", "Japanese Cinema", "movie", floor("7.5", 200, by: rated, language("ja"))),
            row("lang-kr", "Korean Cinema", "movie", floor("7.5", 200, by: rated, language("ko"))),
            row("lang-fr", "French Cinema", "movie", floor("7.3", 200, by: rated, language("fr"))),
            row("doc", "Documentary Spotlight", "movie", floor("7.5", 200, by: rated, ["with_genres": "99"])),
        ]
        let own = held(lead)
        return RowsLoader(
            own + (tmdb.hasKey ? rows : []), rules: RowRules(topTen: "Top 10 Movies Today"),
            fallback: own + cinemetaRows("movie", "Top Movies") + [blackAndWhite],
            hero: { [self] in tmdb.hasKey ? await movieHero(seen) : [] },
            fallbackHero: { [self] in daily(shown(try await cinemeta.top("movie")).filter { $0.background != nil }, 5, seen) })
    }

    /// The films ship with the app, so this row is there without a network too.
    private var blackAndWhite: RowSpec { RowSpec("black-and-white", "In Black and White") { BlackAndWhite.films.page($0) } }

    private func cinemetaRows(_ type: String, _ top: String) -> [RowSpec] {
        [cinemetaRow("cinemeta-top", top, type)] + cinemetaGenres.map {
            cinemetaRow("cinemeta-genre-" + $0.lowercased().filter(\.isLetter), "Top \($0)", type, genre: $0)
        }
    }

    /// The first pages of these lists in order; one that fails is left out.
    func firstPages(_ asks: [@Sendable () async throws -> [BrowseTitle]]) async -> [[Meta]] {
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, ask) in asks.enumerated() { group.addTask { (i, (try? await ask())?.cards.filter { $0.background != nil } ?? []) } }
            var out = [[Meta]](repeating: [], count: asks.count)
            for await (i, list) in group { out[i] = list }
            return out
        }
    }

    private func movieHero(_ seen: SeenTitles) async -> [Meta] {
        let prestige = floor("8.0", 4000, by: rated)
        let lists = await firstPages([
            { [tmdb] in try await tmdb.discover("movie", prestige) },
            { [tmdb] in try await tmdb.movies("top_rated", region: "US") },
            { [tmdb] in try await tmdb.discover("movie", floor("7.8", 2500, by: rated, ["primary_release_date.gte": "2016-01-01"])) },
            { [tmdb] in try await tmdb.discover("movie", prestige, page: 2) },
            { [tmdb] in try await tmdb.movies("top_rated", region: "US", page: 2) },
        ])
        return daily(lists.flatMap { $0 }.distinct, 5, seen)
    }

    /// movie-specs.ts `rotateDaily`: other titles each day, unwatched ones while there are enough.
    func daily(_ pool: [Meta], _ n: Int, _ seen: SeenTitles) -> [Meta] {
        let fresh = pool.filter { !seen.has($0) && !seen.refused.contains($0.id) }
        let base = fresh.count >= n ? fresh : pool
        var used = Set<Int>()
        var out: [Meta] = []
        while out.count < min(n, base.count) {
            var j = (clock.dayIndex * 13 + out.count * 17) % base.count
            while !used.insert(j).inserted { j = (j + 1) % base.count }
            out.append(base[j])
        }
        return out
    }

    /// The Shows page. The screen puts Continue Watching over the rows, series alone (`LibraryPage.continueShows`).
    public func shows(lead: [RowSpec] = []) -> RowsLoader {
        if viewer.isKid { return kids(only: "tv") }
        func network(_ id: Int) -> [String: String] { ["with_networks": String(id)] }
        func genre(_ id: Int) -> [String: String] { ["with_genres": String(id)] }
        let rows = [
            row("trending", "Trending This Week") { [tmdb] in try await tmdb.trending("tv", page: $0) },
            row("on-the-air", "On Tonight") { [tmdb] in try await tmdb.shows("on_the_air", page: $0) },
            row("fresh", "Premiered This Month", "tv", floor(nil, 20, by: popular, ["first_air_date.gte": clock.utcDate(-45), "first_air_date.lte": clock.utcDate()])),
            row("net-hbo", "From HBO", "tv", floor(nil, 200, by: popular, network(49))),
            row("net-netflix", "Netflix Originals", "tv", floor(nil, 300, by: popular, network(213))),
            row("net-apple", "Apple TV+", "tv", floor(nil, 100, by: popular, network(2552))),
            row("net-amc", "AMC", "tv", floor(nil, 200, by: popular, network(174))),
            row("net-fx", "FX", "tv", floor(nil, 200, by: popular, network(88))),
            row("net-disney", "Disney+ Originals", "tv", floor(nil, 100, by: popular, network(2739))),
            row("net-amazon", "Prime Video", "tv", floor(nil, 200, by: popular, network(1024))),
            row("limited", "Limited Series & Miniseries", "tv", floor("7.5", 300, by: voted, ["with_type": "2"])),
            row("prestige-drama", "Prestige Drama", "tv", floor("8.0", 1000, by: rated, genre(18))),
            row("comedy", "Comedy Series", "tv", floor("7.6", 500, by: popular, genre(35))),
            row("crime", "Crime & Mystery", "tv", floor("7.5", 500, by: rated, genre(80))),
            row("scifi", "Sci-Fi & Fantasy", "tv", floor("7.5", 500, by: popular, genre(10765))),
            row("doc-series", "Documentary Series", "tv", floor("7.5", 100, by: rated, genre(99))),
            row("all-time", "All-Time Great Series") { [tmdb] in try await tmdb.shows("top_rated", page: $0) },
            row("long-runners", "Iconic Long-Runners", "tv", floor("7.8", 500, by: voted, ["first_air_date.lte": "2010-12-31"])),
            row("kdrama", "K-Drama", "tv", floor("7.5", 100, by: popular, ["with_origin_country": "KR"])),
            row("british", "British Television", "tv", floor("7.5", 300, by: rated, ["with_origin_country": "GB"])),
        ]
        let own = held(lead)
        return RowsLoader(
            own + (tmdb.hasKey ? rows : []), rules: RowRules(repeats: .notHero, topTen: "Top 10 Series Today"),
            fallback: own + cinemetaRows("series", "Top Series"),
            hero: { [self] in tmdb.hasKey ? await showHero() : [] },
            fallbackHero: { [self] in Array(shown(try await cinemeta.top("series")).filter { $0.background != nil }.prefix(6)) })
    }

    /// hero-curation.ts: six of the titles these lists share out, others each part of the day.
    private func showHero() async -> [Meta] {
        let asks: [@Sendable () async throws -> [BrowseTitle]] = [
            { [tmdb] in try await tmdb.trending("tv") }, { [tmdb] in try await tmdb.shows("popular") },
            { [tmdb] in try await tmdb.shows("on_the_air") }, { [tmdb] in try await tmdb.shows("top_rated") },
        ] + [
            floor("8.6", 2000, by: rated),
            floor("8.2", 1000, by: popular, ["with_genres": "18", "first_air_date.gte": "2018-01-01"]),
            floor("8.0", 700, by: rated, ["with_genres": "35"]),
            floor("8.0", 600, by: voted, ["with_genres": "80"]),
            floor("8.0", 600, by: voted, ["with_genres": "10765"]),
            floor("8.0", 150, by: rated, ["with_genres": "99"]),
            floor("7.8", 300, by: voted, ["with_type": "2"]),
            floor("7.4", 60, by: popular, ["first_air_date.gte": clock.utcDate(-90)]),
            floor("8.0", 300, by: rated, ["with_origin_country": "GB"]),
            floor("7.8", 120, by: popular, ["with_origin_country": "KR"]),
            floor(nil, 250, by: rated, ["with_networks": "49"]),
            floor("7.8", 400, by: rated, ["with_networks": "213"]),
            floor("7.8", 500, by: voted, ["first_air_date.lte": "2010-12-31"]),
        ].map { p in { [tmdb] in try await tmdb.discover("tv", p) } }
        let pool = Array((await firstPages(asks)).interleaved(24).prefix(240))
        let hour = clock.wall().hour
        let part = (5..<12).contains(hour) ? 0 : (12..<17).contains(hour) ? 1 : (17..<22).contains(hour) ? 2 : 3
        var chance = Chance.Numbers(UInt32(clock.dayOfYear * 4 + part))
        return Array(chance.shuffled(pool).prefix(6))
    }

    /// The Kids page: the only shelves a kid profile has, whichever page it asks for. The child's
    /// own Continue Watching goes over it, through `gate`.
    public func kids() -> RowsLoader { kids(only: nil) }

    private func kids(only kind: String?) -> RowsLoader {
        let age = viewer.kidAge ?? Viewer.defaultKidAge
        let rows = kidRows(age).filter { kind == nil || $0.kind == kind }.map { r in
            RowSpec("kids-" + r.title.lowercased().split(separator: " ").joined(separator: "-"), r.title) { [self] in try await kidPage(r.kind, r.query, $0) }
        }
        let fallback = [("cinemeta-animation", "Animated Movies", "Animation"), ("cinemeta-family", "Family Movies", "Family")].map { key, title, genre in
            RowSpec(key, title, pages: false) { [self] _ in try await kidTop(genre) }
        }
        let noShows = kind == "tv"
        return RowsLoader(
            tmdb.hasKey ? rows : [], rules: RowRules(most: 120), fallback: noShows ? [] : fallback,
            hero: { [self] in
                guard tmdb.hasKey, !noShows else { return [] }
                let lists = await firstPages(kidHeroLists(age).map { q in { [self] in try await kidTitles("movie", q, 1) } })
                return daily(lists.flatMap { $0 }.distinct, 10, SeenTitles())
            },
            // Nothing here says what a title is rated, so the big picture keeps to ones people know.
            fallbackHero: { [self] in
                noShows ? [] : Array(try await kidTop("Animation").filter { $0.background != nil && ($0.imdbRating.flatMap(Num.double) ?? 0) >= 6 }.prefix(5))
            })
    }

    private func kidTop(_ genre: String) async throws -> [Meta] {
        kidCinemeta(try await cinemeta.top("movie", genre: genre), yearNow: clock.wall().year).filter { $0.poster != nil }
    }

    private func kidTitles(_ kind: String, _ query: String, _ page: Int) async throws -> [BrowseTitle] {
        let today = clock.utcDate()
        let params = Dictionary(query.split(on: "&").filter { !$0.isEmpty }.map { ($0.substringBefore("="), $0.removePrefix($0.substringBefore("=") + "=")) }) { $1 }
        return try await tmdb.discover(kind, params, page: page).filter { t in
            !t.adult && !(t.releaseDate.map { today.isBefore($0.take(10)) } ?? false)
        }
    }

    private func kidPage(_ kind: String, _ query: String, _ page: Int) async throws -> [Meta] { try await kidTitles(kind, query, page).cards }
}

extension Array where Element == Meta {
    /// Each title once.
    var distinct: [Meta] { var seen = Set<String>(); return filter { seen.insert($0.id).inserted } }
}

extension Array where Element == [Meta] {
    /// The first of each list, then the second of each, as far as the `depth`th; each title once.
    func interleaved(_ depth: Int) -> [Meta] {
        let most = Swift.min(depth, map(\.count).max() ?? 0)
        return (0..<most).flatMap { i in compactMap { $0.indices.contains(i) ? $0[i] : nil } }.distinct
    }
}
