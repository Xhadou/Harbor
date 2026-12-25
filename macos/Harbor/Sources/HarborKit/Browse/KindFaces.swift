/// A kind of title to be shown by one of its own.
public enum TitleKind: Hashable, Sendable {
    case genre(String)
    /// In these languages, by TMDB's letters: "hi", or "ta|te".
    case languages(String)
    /// Its first year.
    case decade(Int)
    case anime, blackAndWhite
}

extension Browsing {
    /// The best known titles of a kind, those it is foremost before those it is also. By votes, which hardly
    /// change from one day to the next. `as`: "movie" or "tv". None for a child, whose shelves have titles of their own.
    public func known(for kind: TitleKind, as type: String = "movie") async throws -> [Meta] {
        if viewer.isKid { return [] }
        let movie = type == "movie", date = movie ? "primary_release_date" : "first_air_date"
        func most(_ type: String, _ p: [String: String]) async throws -> [Meta] {
            try await tmdb.discover(type, p.merging(["sort_by": "vote_count.desc", "vote_count.gte": "20"]) { $1 }).cards
        }
        switch kind {
        case .blackAndWhite: return movie ? BlackAndWhite.films.films : []
        case .genre(let name):
            guard let id = movie ? Genres.movieId(name) : Genres.tvId(name) else { return [] }
            let all = tmdb.hasKey ? try await most(type, ["with_genres": String(id)]) : shown(try await cinemeta.top(movie ? "movie" : "series", genre: name))
            // Shows have some genres under other names.
            let own = Genres.name(name, as: type)
            return all.stableSorted { a, b in a.genres.first == own && b.genres.first != own }
        case .languages(let l): return tmdb.hasKey ? try await most(type, ["with_original_language": l]) : []
        case .decade(let y): return tmdb.hasKey ? try await most(type, [date + ".gte": "\(y)-01-01", date + ".lte": "\(y + 9)-12-31"]) : []
        case .anime:
            return tmdb.hasKey ? try await most("tv", ["with_genres": "16", "with_original_language": "ja"]) : try await animeCatalogs.list("/top/anime?filter=bypopularity").filter { $0.background != nil }
        }
    }
}
