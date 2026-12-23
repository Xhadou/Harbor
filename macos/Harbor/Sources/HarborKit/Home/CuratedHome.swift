import Foundation

// Home's own rows (views/home/home-rows.ts): TMDB's lists with a key, Cinemeta's without one. The
// addons' catalogues follow; one that only repeats a row Home already has is left out.

extension Browsing {
    /// By the released app's row keys, so an arrangement made there holds here.
    public func homeRows() -> [RowSpec] {
        guard tmdb.hasKey else {
            return [("cinemeta-top-movies", trKey("Popular Movies"), "movie"), ("cinemeta-top-series", trKey("Popular Series"), "series")].map { key, name, type in
                RowSpec(key, name, pages: false) { [self] in $0 == 1 ? shown(try await cinemeta.top(type)) : [] }
            } + [("Drama", trKey("Top Drama")), ("Comedy", trKey("Top Comedy")), ("Action", trKey("Top Action")), ("Sci-Fi", trKey("Top Sci-Fi")), ("Thriller", trKey("Top Thriller")), ("Animation", trKey("Top Animation"))].map { genre, name in
                RowSpec("cinemeta-genre-movie-" + genre.lowercased().filter(\.isLetter), name, pages: false) { [self] in $0 == 1 ? shown(try await cinemeta.top("movie", genre: genre)) : [] }
            }
        }
        return [
            row("tmdb-trending-movies", trKey("Trending This Week")) { [tmdb] in try await tmdb.trending("movie", page: $0) },
            row("tmdb-now-playing", trKey("In Theaters Now")) { [tmdb] in try await tmdb.movies("now_playing", page: $0) },
            row("tmdb-popular-movies", trKey("Popular Movies")) { [tmdb] in try await tmdb.movies("popular", page: $0) },
            row("tmdb-trending-tv", trKey("Trending Series")) { [tmdb] in try await tmdb.trending("tv", page: $0) },
            row("tmdb-on-the-air", trKey("On The Air")) { [tmdb] in try await tmdb.shows("on_the_air", page: $0) },
            row("tmdb-popular-tv", trKey("Popular Series")) { [tmdb] in try await tmdb.shows("popular", page: $0) },
            row("tmdb-top-rated-tv", trKey("Top Rated Series")) { [tmdb] in try await tmdb.shows("top_rated", page: $0) },
            row("tmdb-top-rated-movies", trKey("Top Rated Movies")) { [tmdb] in try await tmdb.movies("top_rated", page: $0) },
        ]
    }

    /// Each row's first titles, in the rows' order; one that couldn't be had is empty.
    public func firstTitles(_ rows: [RowSpec]) async -> [[Meta]] {
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, r) in rows.enumerated() { group.addTask { (i, (try? await r.fetch(1)) ?? []) } }
            var out = [[Meta]](repeating: [], count: rows.count)
            for await (i, list) in group { out[i] = list }
            return out
        }
    }
}

public enum CuratedHome {
    /// These stand whole whatever other rows show.
    public static let repeating: Set<String> = ["tmdb-now-playing", "tmdb-on-the-air"]
    /// Given a TorBox key, Torrentio adds the user's own TorBox torrents as a catalogue: a list of
    /// downloads, not something to browse.
    public static let leftOut: Set<String> = ["torrentio-torbox-torrents"]
    /// The words that belong to every catalogue's name and tell none apart (addons.ts `normalizeName`).
    private static let common: Set<String> = ["movies", "movie", "series", "shows", "show", "tv"]

    static func plain(_ name: String) -> String {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init), own = words.filter { !common.contains($0) }
        return (own.isEmpty ? words : own).joined(separator: " ")
    }

    /// Which addon catalogues show: not one named like a row Home has already, nor the same list twice.
    public static func fresh(_ catalogues: [(key: String, name: String, type: String)], beside rows: [(name: String, type: String)]) -> Set<String> {
        var taken = Set(rows.map { "\($0.type)|\(plain($0.name))" })
        return Set(catalogues.filter { taken.insert("\($0.type)|\(plain($0.name))").inserted }.map(\.key))
    }

    /// Later rows without what earlier ones show; one left with fewer than four is no row at all.
    /// `whole` is given back untouched, though what it shows counts as shown.
    public static func apart<T>(_ rows: [T], id: (T) -> [String], whole: (T) -> Bool, keep: (T, Set<String>) -> T) -> [T] {
        var seen = Set<String>()
        return rows.compactMap { r in
            let ids = Array(id(r).prefix(20))
            guard !whole(r) else { seen.formUnion(ids); return r }
            let mine = ids.filter { !seen.contains($0) }
            guard mine.count >= 4 else { return nil }
            defer { seen.formUnion(mine) }
            return mine.count == ids.count ? r : keep(r, seen)
        }
    }
}
