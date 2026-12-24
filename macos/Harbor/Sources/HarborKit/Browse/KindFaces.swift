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
    /// change from one day to the next. None for a child, whose shelves have titles of their own.
    public func known(for kind: TitleKind) async throws -> [Meta] {
        if viewer.isKid { return [] }
        func most(_ type: String, _ p: [String: String]) async throws -> [Meta] {
            try await tmdb.discover(type, p.merging(["sort_by": "vote_count.desc", "vote_count.gte": "20"]) { $1 }).cards
        }
        switch kind {
        case .blackAndWhite: return BlackAndWhite.films.films
        case .genre(let name):
            guard let id = Genres.movieId(name) else { return [] }
            let all = tmdb.hasKey ? try await most("movie", ["with_genres": String(id)]) : shown(try await cinemeta.top("movie", genre: name))
            return all.stableSorted { a, b in a.genres.first == name && b.genres.first != name }
        case .languages(let l): return tmdb.hasKey ? try await most("movie", ["with_original_language": l]) : []
        case .decade(let y): return tmdb.hasKey ? try await most("movie", ["primary_release_date.gte": "\(y)-01-01", "primary_release_date.lte": "\(y + 9)-12-31"]) : []
        case .anime:
            return tmdb.hasKey ? try await most("tv", ["with_genres": "16", "with_original_language": "ja"]) : try await animeCatalogs.list("/top/anime?filter=bypopularity").filter { $0.background != nil }
        }
    }
}
