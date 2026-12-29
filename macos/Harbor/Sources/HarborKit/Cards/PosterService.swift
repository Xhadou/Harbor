import Foundation

/// Posters from a service that draws scores on them (lib/providers/rpdb.ts): RPDB with a key, Better
/// Posters, PostersPlus, or an address of one's own with {imdbId}, {tmdbId}, {type}, {lang} in it.
public struct PosterService: Hashable, Sendable {
    public var key: String
    public var base: String
    /// The code its labels are asked in; empty leaves it to the service.
    public var language: String

    /// Nil where neither a key nor an address is set.
    public init?(key: String?, base: String?, language: String = "") {
        self.key = key?.trimmed ?? ""
        var b = base?.trimmed ?? ""
        while b.hasSuffix("/") { b.removeLast() }
        self.base = b; self.language = language
        if self.key.isEmpty && b.isEmpty { return nil }
    }

    public struct Ids: Hashable, Sendable {
        public var imdb: String?, tmdb: String?, tvdb: String?, series: Bool
        public init(_ id: String, series: Bool, imdb: String? = nil) {
            self.series = series
            self.imdb = id.hasPrefix("tt") ? id : imdb
            tmdb = id.wholeMatch(of: /tmdb:(?:(?:movie|tv):)?(\d+)/).map { String($0.1) }
            tvdb = id.wholeMatch(of: /tvdb:(\d+)/).map { String($0.1) }
        }
        var kind: String { series ? "series" : "movie" }
    }

    /// Better Posters and most templates know a title by IMDb's id alone.
    public func needsImdb(_ i: Ids) -> Bool { i.imdb == nil && poster(i) == nil }

    /// Nil where the service has no address for this title.
    public func poster(_ i: Ids) -> String? {
        let host = base.lowercased()
        if base.contains("{") { return filled(i) }
        if base.isEmpty { return rated("https://api.ratingposterdb.com", i) }
        if host.contains("ratingposterdb.com") { return rated(base, i) }
        if host.contains("btttr.cc") { return i.imdb.map { lang("\(base)/poster/imdb/poster-default/\($0).jpg") } }
        if host.contains("pictorium") { return nil }
        if host.contains("postersplus") || host.contains("elfhosted") {
            guard let imdb = i.imdb, let tmdb = i.tmdb else { return nil }
            let root = host.hasSuffix("/poster") ? String(base.dropLast(7)) : base
            return lang("\(root)/poster?tmdb_id=\(tmdb)&imdb_id=\(imdb)&type=\(i.kind)")
        }
        return rated(base, i)
    }

    private func rated(_ root: String, _ i: Ids) -> String? {
        guard !key.isEmpty else { return nil }
        let path = if let t = i.imdb { "imdb/poster-default/\(t)" } else if let t = i.tmdb { "tmdb/poster-default/\(i.kind)-\(t)" } else if let t = i.tvdb { "tvdb/poster-default/series-\(t)" } else { nil as String? }
        return path.map { lang("\(root)/\(key)/\($0).jpg?fallback=true") }
    }

    private func filled(_ i: Ids) -> String? {
        var out = base
        let own = out.contains("{lang}")
        for (token, value) in [("{shape}", "poster"), ("{lang}", language.nilIfBlank), ("{imdbId}", i.imdb), ("{imdb_id}", i.imdb), ("{tmdbId}", i.tmdb), ("{tmdb_id}", i.tmdb), ("{tmdb_id|imdb_id}", i.tmdb ?? i.imdb),
                               ("{type}", i.kind), ("{mediaType}", i.kind), ("{id}", i.imdb ?? i.tmdb.map { "\(i.kind)-\($0)" })] as [(String, String?)] where out.contains(token) {
            guard let value else { return nil }
            out = out.replacingOccurrences(of: token, with: value)
        }
        let l = out.lowercased()
        let speaks = ["pictorium", "postersplus", "/api/poster/", "btttr.cc"].contains(where: l.contains) || (l.contains("/poster?") && (l.contains("?tmdb_id=") || l.contains("&tmdb_id=")))
        return !own && speaks ? lang(out) : out
    }

    private func lang(_ url: String) -> String {
        guard !language.isEmpty else { return url }
        if let r = url.range(of: "[?&]lang=[^&#]*", options: [.regularExpression, .caseInsensitive]) { return url.replacingCharacters(in: r, with: "\(url[r.lowerBound])lang=\(language)") }
        return "\(url)\(url.contains("?") ? "&" : "?")lang=\(language)"
    }
}
