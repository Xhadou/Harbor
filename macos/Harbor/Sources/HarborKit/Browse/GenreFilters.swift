import Foundation

/// What a genre's list over the film can be narrowed to (cast-modal/genre-filter-model.tsx).
public struct GenreFilters: Hashable, Sendable {
    public enum Order: String, CaseIterable, Sendable {
        case popularity, rating, newest
        public var label: String { switch self { case .popularity: trKey("Most popular"); case .rating: trKey("Top rated"); case .newest: trKey("Newest") } }
    }

    public var from: Int?
    public var to: Int?
    /// IMDb's score, at least.
    public var rating: Double?
    public var votes: Int?
    public var language: String?
    public var country: String?
    public var order: Order?

    public init() {}

    public var active: Bool { self != GenreFilters() }

    public static let ratings = [6, 7, 7.5, 8, 8.5]
    public static let votes = [100, 500, 1000, 5000, 10000]
    public static let languages = Genres.languages.map(\.code)

    /// TMDB's scores run lower than IMDb's: what it is asked for so that little of what was meant is missing.
    private static let asked: [Double: (score: String, votes: Int)] = [6: ("5.0", 100), 7: ("6.0", 200), 7.5: ("6.4", 300), 8: ("6.8", 400), 8.5: ("7.2", 600)]

    /// As TMDB's discover takes it. `today` is "2026-12-23".
    public func params(genre: Int, kind: String, today: String) -> [String: String] {
        let date = kind == "movie" ? "primary_release_date" : "first_air_date"
        let floor = rating.flatMap { Self.asked[$0] }
        var p = [
            "with_genres": String(genre),
            "sort_by": order == .rating ? "vote_average.desc" : order == .newest ? date + ".desc" : "popularity.desc",
            "vote_count.gte": String(max(votes ?? 0, floor?.votes ?? 0, 40)),
        ]
        p["vote_average.gte"] = floor?.score
        p[date + ".gte"] = from.map { "\($0)-01-01" }
        let last = to.map { "\($0)-12-31" }
        p[date + ".lte"] = order == .newest ? min(last ?? today, today) : last
        p["with_original_language"] = language
        p["with_origin_country"] = country
        return p
    }
}

extension Browsing {
    /// A genre's films or shows as `filters` narrow them. Unfiltered it starts on one of TMDB's first three
    /// pages, so that it isn't the same list each time. `score` is a title's IMDb score where it is known.
    public func grid(genre: Int, name: String, kind: String, filters: GenreFilters, first: Int? = nil, score: @escaping @Sendable (Meta) async -> Double?) -> TitleGrid {
        guard tmdb.hasKey, !viewer.isKid else { return grid(by: .genre(id: genre, name: name), kind: kind) }
        let params = filters.params(genre: genre, kind: kind, today: clock.utcDate(0))
        let reached = Locked((filters.active ? 1 : first ?? Int.random(in: 1...3)) - 1)
        return TitleGrid { [tmdb] _, _ in
            // On to the page that has something: one of only low scores isn't the end of the list.
            while true {
                let page = reached.withLock { $0 } + 1
                let got = page > 500 ? [] : try await tmdb.discover(kind, params, page: page).cards
                try Task.checkCancellation()
                let good = await kept(got, least: filters.rating, score)
                reached.withLock { $0 = page }
                if got.isEmpty || !good.isEmpty { return good }
            }
        }
    }

    /// Without those known to score less. One nobody can say the score of stays: TMDB's own already passed.
    private func kept(_ titles: [Meta], least: Double?, _ score: @escaping @Sendable (Meta) async -> Double?) async -> [Meta] {
        guard let least else { return titles }
        let low = await withTaskGroup(of: String?.self) { group in
            for m in titles { group.addTask { await score(m).map { $0 < least } == true ? m.id : nil } }
            return await group.reduce(into: Set<String>()) { if let id = $1 { $0.insert(id) } }
        }
        return titles.filter { !low.contains($0.id) }
    }

    /// The score IMDb gives a title of a list: OMDb's where there is a key, else Cinemeta's.
    public func listedScore(_ m: Meta, omdbKey: String?) async -> Double? {
        let movie = m.type == "movie"
        var imdb = m.imdbId ?? m.id
        if !imdb.startsWith("tt") {
            guard let (kind, n) = Tmdb.tmdbId(m.id), let found = try? await tmdb.get("\(kind)/\(n)/external_ids").content("imdb_id"), found.startsWith("tt") else { return nil }
            imdb = found
        }
        if omdbKey?.trimmed.nilIfBlank != nil, let v = await Ratings.fetch(http, imdb: imdb, movie: movie, omdbKey: omdbKey, mdblistKey: nil)?.imdb.flatMap(Double.init) { return v }
        let r = try? await http.send(HTTPRequest("GET", "\(Stremio.cinemeta)/meta/\(movie ? "movie" : "series")/\(imdb).json"))
        return r?.json?.object?.object("meta")?.content("imdbRating").flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
    }
}
