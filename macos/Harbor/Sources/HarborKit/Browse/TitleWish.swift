import Foundation

/// What a list is narrowed to, whatever else it is a list of: the phone's filter.
public struct TitleWish: Hashable, Sendable {
    /// "movie" and "tv".
    public var kinds: [String]
    /// By its English name; a kind TMDB has no such genre for is left out.
    public var genre: String?
    /// Its first year.
    public var decade: Int?
    /// What it has in the profile's country.
    public var service: StreamingService?
    public var sort: TitleSort
    public var anime: Bool

    public init(kinds: [String] = ["movie", "tv"], genre: String? = nil, decade: Int? = nil, service: StreamingService? = nil, sort: TitleSort = .popular, anime: Bool = false) {
        self.kinds = kinds; self.genre = genre; self.decade = decade; self.service = service; self.sort = sort; self.anime = anime
    }

    /// As TMDB's discover takes it, for films or for shows; nil where there can be none.
    func params(_ kind: String, of filter: TitleFilter?, region: String) -> [String: String]? {
        let date = kind == "movie" ? "primary_release_date" : "first_air_date"
        var p = (filter?.params(kind) ?? [:]).merging(sort.params(kind)) { $1 }
        var genres = [p["with_genres"], anime ? "16" : nil].compactMap { $0 }
        if let genre {
            guard let id = kind == "movie" ? Genres.movieId(genre) : Genres.tvId(genre) else { return nil }
            genres.append(String(id))
        }
        if !genres.isEmpty { p["with_genres"] = genres.joined(separator: ",") }
        if anime { p["with_original_language"] = "ja" }
        if let decade { p[date + ".gte"] = "\(decade)-01-01"; p[date + ".lte"] = "\(decade + 9)-12-31" }
        if let service {
            p["with_watch_providers"] = service.ids
            p["watch_region"] = region.isEmpty ? "US" : region
            p["with_watch_monetization_types"] = "flatrate|free|ads"
        }
        return p
    }
}

extension Browsing {
    /// All that fits the wish, of a studio, a year, a country or of everything there is; films and shows by turns
    /// where both are wanted. Without a key a genre alone can be asked for, from Cinemeta.
    public func grid(_ wish: TitleWish, of filter: TitleFilter? = nil) -> TitleGrid {
        if viewer.isKid { return TitleGrid { _, _ in [] } }
        if !tmdb.hasKey {
            guard let kind = wish.kinds.first, let genre = wish.genre else { return TitleGrid { _, _ in throw BrowseFailure.noKey } }
            return TitleGrid(fullPage: 100, most: 600) { [self] _, before in shown(try await cinemeta.top(kind == "movie" ? "movie" : "series", genre: genre, skip: before)) }
        }
        let region = options.region, asked = wish.kinds.compactMap { k in wish.params(k, of: filter, region: region).map { (k, $0) } }
        return TitleGrid { [tmdb] page, _ in
            var lists: [[Meta]] = []
            for (kind, params) in asked { lists.append(try await tmdb.discover(kind, params, page: page).cards) }
            return (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { $0.indices.contains(i) ? $0[i] : nil } }
        }
    }
}
