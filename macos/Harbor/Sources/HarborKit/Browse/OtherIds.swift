import Foundation

extension Browsing {
    /// The id the addons know a card's title by: the IMDb id of a `tmdb:` one, the Kitsu entry of a
    /// `mal:` or `anilist:` one. Nil where there is none or it couldn't be found out.
    public func addonId(of id: String) async -> String? {
        if let t = Tmdb.tmdbId(id) {
            return try? await tmdb.get("\(t.kind)/\(t.id)/external_ids")["imdb_id"]?.text.flatMap { $0.startsWith("tt") ? $0 : nil }
        }
        for (prefix, source) in [("mal:", "myanimelist"), ("anilist:", "anilist")] where id.startsWith(prefix) {
            guard let n = Int(id.dropFirst(prefix.count)) else { return nil }
            let o = try? await http.getObject("https://relations.yuna.moe/api/ids?source=\(source)&id=\(n)")
            return o.flatMap(Anime.kitsuOf).map { "kitsu:\($0)" }
        }
        return nil
    }

    /// The title TMDB has under an IMDb id, for its number and its year. Throws when it couldn't be asked.
    public func title(imdb: String, type: String) async throws -> BrowseTitle? {
        let kind = type == "movie" ? "movie" : "tv"
        let found = try await tmdb.get("find/\(imdb.substringBefore(":"))", ["external_source": "imdb_id"])
        return found.array("\(kind)_results")?.first.flatMap { BrowseTitle($0, kind: kind, options: options) }
    }

    /// The film series a film is part of, oldest first; nil for a show, and without a key.
    public func series(of m: Meta) async -> TmdbCollection? {
        guard tmdb.hasKey, m.type == "movie" else { return nil }
        var number = Tmdb.tmdbId(m.id)?.id
        if number == nil { number = try? await title(imdb: m.imdbId ?? m.id, type: m.type)?.number.description }
        guard let number, let id = try? await tmdb.get("movie/\(number)", [:])["belongs_to_collection"]?.object?.int("id") else { return nil }
        return try? await saga(id)
    }
}
