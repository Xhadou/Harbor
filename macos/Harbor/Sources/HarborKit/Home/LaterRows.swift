import Foundation

// Home's rows beside the curated and the addons' ones: anime (home-rows.ts `buildAnimeHomeRows`),
// and a language's own cinema where the app speaks Arabic or Russian (lib/arabic, lib/russian).
// Each is shown whole, whatever other rows show.

extension Browsing {
    /// What MyAnimeList has on now, newest, best liked and to come; none where anime is hidden.
    public func homeAnime() -> [RowSpec] {
        guard !options.hideAnime, !viewer.isKid else { return [] }
        return [
            ("anime-airing", trKey("Trending Anime"), "/top/anime?filter=airing"),
            ("anime-new", trKey("New Anime Releases"), "/anime?order_by=start_date&sort=desc&status=airing&min_score=6"),
            ("anime-popular", trKey("Popular Anime"), "/top/anime?filter=bypopularity"),
            ("anime-upcoming", trKey("Upcoming Anime"), "/seasons/upcoming"),
        ].map { key, title, path in
            RowSpec(key, title, own: true, pages: false) { [animeCatalogs] _ in
                var seen = Set<String>(), out: [Meta] = []
                for page in 1...3 {
                    for var m in (try? await animeCatalogs.list(path, page: page)) ?? [] where seen.insert(m.id).inserted {
                        m.name = Anime.franchiseName(m.name)
                        out.append(m)
                    }
                    try Task.checkCancellation()
                }
                return out.count < 6 ? [] : Array(out.prefix(60))
            }
        }
    }

    /// `language` is the one the app speaks.
    public func homeLanguageRows(_ language: String) -> [RowSpec] {
        guard tmdb.hasKey, !viewer.isKid else { return [] }
        return switch language { case "ar": arabicRows; case "ru": russianRows; default: [] }
    }

    private func own(_ key: String, _ title: String, _ kind: String, _ tag: String, _ language: String, _ more: [String: String] = [:]) -> RowSpec {
        RowSpec(key, title, own: true) { [tmdb, options] page in
            var p = ["with_original_language": language, "sort_by": "popularity.desc"].merging(more) { $1 }
            if options.language.isEmpty { p["language"] = tag }
            return try await tmdb.discover(kind, p, page: page).cards
        }
    }

    /// A fixed canon, each looked up by its English name.
    private func canon(_ key: String, _ title: String, _ films: [(String, Int)]) -> RowSpec {
        RowSpec(key, title, own: true, pages: false) { [tmdb] page in
            guard page == 1 else { return [] }
            return await withTaskGroup(of: (Int, Meta?).self) { group in
                for (i, f) in films.enumerated() { group.addTask { (i, try? await tmdb.film(f.0, year: f.1)) } }
                var out = [Meta?](repeating: nil, count: films.count), seen = Set<String>()
                for await (i, m) in group { out[i] = m }
                return out.compactMap { $0 }.filter { seen.insert($0.id).inserted }
            }
        }
    }

    private func date(yearsAgo: Int = 0, monthsAgo: Int = 0) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let then = utc.date(byAdding: DateComponents(year: -yearsAgo, month: -monthsAgo), to: Date(timeIntervalSince1970: Double(clock.now()) / 1000)) ?? .now
        return ISODate.instantText(Int(then.timeIntervalSince1970 * 1000)).take(10)
    }

    private var arabicRows: [RowSpec] {
        func row(_ id: String, _ title: String, _ kind: String, _ more: [String: String] = [:]) -> RowSpec { own("arabic-\(id)", title, kind, "ar-SA", "ar", more) }
        return [
            row("ramadan", trKey("arabic.row.ramadan"), "tv", ["first_air_date_year": "2026"]),
            row("drama", trKey("arabic.row.drama"), "tv", ["with_genres": "18"]),
            row("movies", trKey("arabic.row.movies"), "movie"),
            canon("arabic-classics", trKey("arabic.row.classics"), [
                ("Cairo Station", 1958), ("The Land", 1969), ("The Beginning and the End", 1960), ("The Night of Counting the Years", 1969), ("The Nightingale's Prayer", 1959),
                ("Struggle in the Valley", 1954), ("Cairo 30", 1966), ("The Sin", 1965), ("The Yacoubian Building", 2006), ("The Blue Elephant", 2014),
            ]),
            row("khaleeji", trKey("arabic.row.khaleeji"), "tv", ["with_origin_country": "SA|AE|KW|QA|BH|OM"]),
            row("comedy", trKey("arabic.row.comedy"), "movie", ["with_genres": "35"]),
            row("trending", trKey("arabic.row.trending"), "movie", ["vote_count.gte": "50", "primary_release_date.gte": date(monthsAgo: 18)]),
        ]
    }

    private var russianRows: [RowSpec] {
        func row(_ id: String, _ title: String, _ kind: String, _ more: [String: String] = [:]) -> RowSpec { own("russian-\(id)", title, kind, "ru-RU", "ru", more) }
        let rows = [
            row("modern-series", trKey("Modern Russian Series"), "tv", ["first_air_date.gte": date(yearsAgo: 8)]),
            row("movies", trKey("Russian Movies"), "movie"),
            row("soviet", trKey("Soviet Classics"), "movie", ["primary_release_date.lte": "1991-12-31", "vote_count.gte": "40", "sort_by": "vote_average.desc"]),
            row("drama", trKey("Russian Drama"), "tv", ["with_genres": "18"]),
            row("animation", trKey("Russian Animation"), "movie", ["with_genres": "16"]),
            row("trending", trKey("Trending in Russian"), "movie", ["vote_count.gte": "50", "primary_release_date.gte": date(monthsAgo: 18)]),
        ]
        // What Russian television shows over the holidays, from mid-December to Old New Year.
        let now = clock.wall()
        guard now.month == 12 && now.day >= 10 || now.month == 1 && now.day <= 14 else { return rows }
        return [canon("russian-new-year", trKey("New Year Classics"), [
            ("The Irony of Fate", 1975), ("Carnival Night", 1956), ("Gentlemen of Fortune", 1971), ("Ivan Vasilievich Changes Profession", 1973), ("Charodei", 1982),
            ("Morozko", 1964), ("The Diamond Arm", 1969), ("Office Romance", 1977), ("Moscow Does Not Believe in Tears", 1980),
        ])] + rows
    }
}

extension TmdbBrowse {
    /// tmdb-catalogs.ts `tmdbSearchMovie`: the first film by that name and year.
    func film(_ name: String, year: Int) async throws -> Meta? {
        try await titles("search/movie", kind: "movie", ["query": name, "include_adult": "false", "year": String(year)]).first?.meta
    }
}
