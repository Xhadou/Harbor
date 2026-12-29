import Foundation

/// One list shown as a grid, page after page: a row's "See all", an addon's catalogue, a studio's
/// titles (grid.tsx, brand-browse.tsx). Each title shows once.
public actor TitleGrid {
    public struct Shown: Hashable, Sendable {
        public var items: [Meta] = []
        public var loading = false
        /// The end of the list was reached.
        public var done = false
        /// The last page asked for didn't come; `more()` asks for it again.
        public var failure: BrowseFailure?
    }

    public private(set) var shown = Shown()
    private let fetch: @Sendable (Int, Int) async throws -> [Meta]
    private let fullPage: Int
    private let most: Int
    private var page = 0
    private var raw = 0
    private var idle = 0

    /// `fetch` gets the page, from 1, and how many titles came before it (an addon's `skip`). A
    /// page shorter than `fullPage` is the last.
    public init(fullPage: Int = 1, most: Int = .max, fetch: @escaping @Sendable (_ page: Int, _ before: Int) async throws -> [Meta]) {
        self.fullPage = fullPage; self.most = most; self.fetch = fetch
    }

    /// The next page, or the first. One call at a time does the work; the others return what is there.
    @discardableResult
    public func more() async -> Shown {
        guard !shown.loading, !shown.done else { return shown }
        shown.loading = true
        defer { shown.loading = false }
        do {
            let got = try await fetch(page + 1, raw)
            try Task.checkCancellation()
            page += 1
            raw += got.count
            shown.failure = nil
            var ids = Set(shown.items.map(\.id))
            let fresh = got.filter { $0.poster != nil && ids.insert($0.id).inserted }
            shown.items = Array((shown.items + fresh).prefix(most))
            // An addon that ignores `skip` sends its first page for ever.
            idle = fresh.isEmpty ? idle + 1 : 0
            shown.done = got.count < fullPage || shown.items.count >= most || idle >= 2
        } catch is CancellationError {
        } catch { shown.failure = .of(error) }
        var now = shown
        now.loading = false
        return now
    }
}

/// What a title's page leads to: everything of a genre, a year, a studio (filter/rails-config.ts).
public enum TitleFilter: Hashable, Sendable {
    case genre(id: Int, name: String)
    case year(Int)
    /// About so many minutes.
    case runtime(Int)
    case studio(id: Int, name: String)
    case network(id: Int, name: String)
    case country(iso: String, name: String)
    case language(iso: String, name: String)

    /// The filter as TMDB's discover takes it.
    func params(_ kind: String) -> [String: String] {
        switch self {
        case .genre(let id, _): ["with_genres": String(id)]
        case .year(let y): [kind == "movie" ? "primary_release_year" : "first_air_date_year": String(y)]
        case .runtime(let minutes):
            { r in ["with_runtime.gte": String(r.0), "with_runtime.lte": String(r.1)] }(Self.runtimes(minutes))
        case .studio(let id, _): ["with_companies": String(id)]
        case .network(let id, _): ["with_networks": String(id)]
        case .country(let iso, _): ["with_origin_country": iso]
        case .language(let iso, _): ["with_original_language": iso]
        }
    }
}

extension TitleFilter {
    /// The lengths that count as about so many minutes.
    public static func runtimes(_ minutes: Int) -> (Int, Int) {
        minutes <= 80 ? (60, 90) : minutes <= 110 ? (80, 120) : minutes <= 140 ? (110, 150) : minutes <= 180 ? (140, 200) : (180, 360)
    }
}

public enum TitleSort: String, CaseIterable, Sendable {
    case popular, rated, newest, oldest

    public var label: String {
        switch self { case .popular: "Popular"; case .rated: "Top rated"; case .newest: "Newest"; case .oldest: "Oldest" }
    }

    /// The order, and the votes a title needs to be in it.
    func params(_ kind: String) -> [String: String] {
        let date = kind == "movie" ? "primary_release_date" : "first_air_date"
        return switch self {
        case .popular: ["sort_by": "popularity.desc", "vote_count.gte": "20"]
        case .rated: ["sort_by": "vote_average.desc", "vote_count.gte": "200"]
        case .newest: ["sort_by": date + ".desc", "vote_count.gte": "5"]
        case .oldest: ["sort_by": date + ".asc", "vote_count.gte": "5"]
        }
    }
}

extension Browsing {
    /// The page of a genre, a year, a studio: its rows. `kind` is "movie" or "tv". Without a TMDB
    /// key only a genre has something to show, from Cinemeta.
    public func titles(by filter: TitleFilter, kind: String) -> RowsLoader {
        if viewer.isKid { return kids() }
        let rows = filterRows(filter, kind)
        var fallback: [RowSpec] = []
        if case .genre(_, let name) = filter {
            fallback = [cinemetaRow("cinemeta-genre", "Top \(name)", kind == "movie" ? "movie" : "series", genre: name)]
        }
        if !tmdb.hasKey, fallback.isEmpty { fallback = [RowSpec("none", "") { _ in throw BrowseFailure.noKey }] }
        return RowsLoader(tmdb.hasKey ? rows : [], rules: RowRules(least: 1, most: .max, fullPage: 1, mostPages: 30, fill: 12), fallback: fallback)
    }

    /// Everything the filter covers, one grid, sorted, and narrowed to a genre or a decade ("1990").
    public func grid(by filter: TitleFilter, kind: String, sort: TitleSort = .popular, genre: Int? = nil, decade: Int? = nil) -> TitleGrid {
        if viewer.isKid { return TitleGrid { _, _ in [] } }
        if !tmdb.hasKey {
            guard case .genre(_, let name) = filter else { return TitleGrid { _, _ in throw BrowseFailure.noKey } }
            return TitleGrid(fullPage: 100, most: 600) { [self] _, before in shown(try await cinemeta.top(kind == "movie" ? "movie" : "series", genre: name, skip: before)) }
        }
        let date = kind == "movie" ? "primary_release_date" : "first_air_date"
        var p = filter.params(kind).merging(sort.params(kind)) { $1 }
        if let genre { p["with_genres"] = [p["with_genres"], String(genre)].compactMap { $0 }.joined(separator: ",") }
        if let decade { p[date + ".gte"] = "\(decade)-01-01"; p[date + ".lte"] = "\(decade + 9)-12-31" }
        let params = p
        // A page is full by what TMDB sent, so what is left out of one doesn't end the list.
        return TitleGrid { [tmdb] page, _ in try await tmdb.discover(kind, params, page: page).cards }
    }

    /// What people watch this week, as far as the profile may see it.
    public func trending(_ kind: String) async throws -> [Meta] { await gate.allowed(shown(try await tmdb.trending(kind).cards)) }

    /// A row's titles as a grid of its own ("See all").
    public func grid(of row: RowSpec) -> TitleGrid { TitleGrid { page, _ in page == 1 || row.pages ? try await row.fetch(page) : [] } }

    private func filterRows(_ f: TitleFilter, _ kind: String) -> [RowSpec] {
        let base = f.params(kind)
        func dates(_ kind: String) -> String { kind == "movie" ? "primary_release_date" : "first_air_date" }
        func add(
            _ key: String, _ title: String, _ kicker: String, _ votes: Int?, by sort: String = "popularity.desc", _ more: [String: String] = [:],
            kind other: String? = nil, repeats: Bool = false
        ) -> RowSpec {
            var p = base.merging(more) { $1 }
            p["sort_by"] = sort
            p["vote_count.gte"] = votes.map(String.init)
            let params = p, kind = other ?? kind
            return RowSpec(key, title, kicker: kicker, repeats: repeats) { [tmdb] in try await tmdb.discover(kind, params, page: $0).cards }
        }
        let best = "vote_average.desc"
        func gems(_ kicker: String, _ votes: Int) -> RowSpec { add("gems", "Hidden gems", kicker, votes, by: best, ["vote_count.lte": "1500", "vote_average.gte": "7"]) }
        let since2020 = [dates(kind) + ".gte": "2020-01-01"]
        switch f {
        case .year:
            return [
                add("trending", "Most popular", "What people watched most", 50), add("top", "Highest rated", "Critics + audiences", 300, by: best),
                gems("Loved, just not loud about it", 60),
            ]
        case .runtime:
            return [
                add("popular", "Popular", "What people are watching", 200), add("rated", "Highest rated", "Time well spent", 500, by: best),
                add("recent", "Recent picks", "Last few years", 200, since2020),
            ]
        case .studio(_, let name):
            return [
                add("popular", "Most popular", "Biggest hits from \(name)", 100), add("rated", "Highest rated", "Critic and audience favorites", 500, by: best),
                add("recent", "Recent releases", "Fresh from the studio", 30, since2020), gems("Loved, just quieter", 80),
            ]
        case .country(_, let name):
            return [
                add("popular", "Most popular", "From \(name)", 100), add("rated", "Highest rated", "Acclaimed across critics and audiences", 500, by: best),
                gems("Smaller releases worth surfacing", 60),
            ]
        case .network(_, let name):
            return [
                add("popular", "Most popular", "On \(name)", 50), add("rated", "Highest rated", "Network's best", 200, by: best),
                add("classics", "All-time classics", "The shows that made the network", 300, by: best, ["first_air_date.lte": "2012-12-31"]),
                add("recent", "Currently airing", "What's new on the network", 10, ["first_air_date.gte": clock.utcDate(-365)]),
            ]
        case .language(_, let name):
            let films = [("Action", 28), ("Comedy", 35), ("Drama", 18), ("Thriller", 53), ("Romance", 10749), ("Horror", 27), ("Crime", 80), ("Sci-Fi", 878), ("Adventure", 12), ("Mystery", 9648), ("Fantasy", 14), ("Animation", 16), ("Family", 10751), ("Documentary", 99), ("History", 36), ("Music", 10402), ("War", 10752)]
            let series = [("Drama", 18), ("Comedy", 35), ("Crime", 80), ("Action & Adventure", 10759), ("Mystery", 9648), ("Sci-Fi & Fantasy", 10765), ("Animation", 16), ("Documentary", 99), ("Family", 10751), ("Reality", 10764)]
            let decades = [("2020s", 2020), ("2010s", 2010), ("2000s", 2000), ("The 90s", 1990), ("The 80s", 1980)]
            let lately = clock.utcDate(-730)
            var rows = [
                add("pop-movies", "Popular \(name) Movies", "Most watched right now", 40, kind: "movie"),
                add("pop-series", "Popular \(name) Series", "Trending shows", 25, kind: "tv"),
                add("top-movies", "Top Rated \(name) Movies", "Critic and audience favorites", 120, by: best, kind: "movie"),
                add("top-series", "Top Rated \(name) Series", "Acclaimed shows", 80, by: best, kind: "tv"),
                add("new-movies", "New \(name) Movies", "Fresh releases", 10, ["primary_release_date.gte": lately], kind: "movie"),
                add("new-series", "New \(name) Series", "Just premiered", 8, ["first_air_date.gte": lately], kind: "tv"),
            ]
            rows += films.map { add("mg-\($0.1)", "\(name) \($0.0)", "Movies", 20, ["with_genres": String($0.1)], kind: "movie", repeats: true) }
            rows += series.map { add("tg-\($0.1)", "\(name) \($0.0)", "Series", 12, ["with_genres": String($0.1)], kind: "tv", repeats: true) }
            rows += decades.map { label, from in
                add("dec-\(from)", "\(name) Movies: \(label)", "By the decade", 20, by: best, ["primary_release_date.gte": "\(from)-01-01", "primary_release_date.lte": "\(from + 9)-12-31"], kind: "movie", repeats: true)
            }
            return rows + [add("gems", "Hidden \(name) Gems", "Loved, lesser known", 30, by: best, ["vote_count.lte": "1500", "vote_average.gte": "6.5"], kind: "movie", repeats: true)]
        case .genre(let id, let name):
            // Documentaries get a fifth of the votes other films do.
            func votes(_ n: Int) -> Int { id == 99 ? max(10, Num.javaRound(Double(n) * 0.2)) : n }
            let lately = clock.utcDate(-5 * 365)
            var rows = [
                add("trending", "Trending in \(name)", "What's hot right now", votes(50)), add("top", "Top Rated \(name)", "All-time bests", votes(400), by: best),
            ] + peopleRows(name, id: id) + [add("recent", "Recent \(name)", "Last 5 years", votes(150), [dates(kind) + ".gte": lately])]
            let tvToMovie = [10759: 28, 10765: 878, 10768: 10752]
            let other = kind == "movie" ? "tv" : "movie"
            if let twin = kind == "movie" ? Genres.movieToTv[id] : tvToMovie[id] ?? (Genres.movieToTv[id] == id ? id : nil) {
                let word = other == "tv" ? "Series" : "Movies", g = ["with_genres": String(twin)]
                rows += [
                    add("companion-trending", "Trending \(name) \(word)", "What's hot right now", votes(40), g, kind: other),
                    add("companion-top", "Top Rated \(name) \(word)", "Critics + audiences", votes(200), by: best, g, kind: other),
                    add("companion-recent", "Recent \(name) \(word)", "Last 5 years", votes(80), g.merging([dates(other) + ".gte": lately]) { $1 }, kind: other),
                ]
            }
            if kind == "movie", id != 99 { rows.append(add("documentaries", "\(name) Documentaries", "True stories", 10, by: best, ["with_genres": "\(id),99"])) }
            rows += topicRows(name, kind: kind)
            let decades: [(String, String, String, String?, String, Int)] = [
                ("decade-2010s", "The 2010s in \(name)", "Defining moments", "2010-01-01", "2019-12-31", 300), ("decade-2000s", "2000s \(name)", "Millennium picks", "2000-01-01", "2009-12-31", 250),
                ("decade-90s", "90s \(name)", "VHS-era classics", "1990-01-01", "1999-12-31", 200), ("decade-80s", "80s \(name)", "Golden-era cuts", "1980-01-01", "1989-12-31", 150),
                ("decade-70s", "70s \(name)", "New Hollywood", "1970-01-01", "1979-12-31", 100), ("decade-60s", "60s \(name)", "Golden Years", "1960-01-01", "1969-12-31", 50),
                ("decade-50s", "Best of the 50s \(name)", "Classic Hollywood", "1950-01-01", "1959-12-31", 30), ("decade-pre50", "Pre-1950 \(name)", "The originals", nil, "1949-12-31", 20),
            ]
            for (key, title, kicker, from, to, n) in decades {
                var p = [dates(kind) + ".lte": to]
                p[dates(kind) + ".gte"] = from
                rows.append(add(key, title, kicker, votes(n), by: best, p))
            }
            return rows + [
                add("gems", "Hidden \(name) Gems", "Quiet favorites", votes(40), by: best, ["vote_count.lte": "2500", "vote_average.gte": "6.5"], repeats: true),
                add("international", "International \(name)", "Beyond Hollywood", 30, by: best, ["with_original_language": "fr|ja|ko|es|it|de|zh|ru|hi|pt|sv|da|no|fi|pl|tr"], repeats: true),
                add("japanese", "Japanese \(name)", "From Japan", nil, ["with_original_language": "ja"], repeats: true),
                add("korean", "Korean \(name)", "From Korea", nil, ["with_original_language": "ko"], repeats: true),
            ]
        }
    }
}
