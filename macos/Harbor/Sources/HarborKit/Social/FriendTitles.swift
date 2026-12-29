import Foundation

extension Browsing {
    public struct FriendTitle: Hashable, Sendable {
        public var name: String?
        public var poster: String?
        public init(name: String? = nil, poster: String? = nil) { self.name = name; self.poster = poster }
    }

    /// The id to look a title of someone's page up by: an episode stands for its show, and what TMDB
    /// doesn't have (a manga, an anime counted another way) stays as it was told (profile-title-meta.ts).
    public static func friendTitle(_ id: String?, kind: String? = nil) -> String? {
        guard let id, kind.map({ $0.isEmpty || ["movie", "series", "tv", "anime"].contains($0) }) ?? true else { return nil }
        if let m = id.wholeMatch(of: /tmdb:(movie|tv|series):([0-9]+)/) { return "tmdb:\(m.output.1 == "series" ? "tv" : m.output.1):\(m.output.2)" }
        return id.wholeMatch(of: /(?:imdb:)?(tt[0-9]+)(?::[0-9]+:[0-9]+)?/).map { String($0.output.1) }
    }

    /// A title somebody's page tells of, in this viewer's language and with their poster of it: what the
    /// page holds is as its owner saw it. Nil where TMDB can't say.
    public func friendTitle(_ id: String) async -> FriendTitle? {
        guard tmdb.hasKey, let (kind, number) = await friendNumber(id) else { return nil }
        guard let o = try? await tmdb.get("\(kind)/\(number)", ["append_to_response": "translations,images", "include_image_language": Self.everyLanguage(options.art)]) else { return nil }
        let (key, first) = kind == "movie" ? ("title", "original_title") : ("name", "original_name")
        let original = o.content(first), local = o.content(key)
        var name = options.translateTitles ? local ?? original : original ?? local
        if BrowseTitle.untranslated(o, kind, options) {
            let english = (o.object("translations")?.array("translations") ?? []).first { $0["iso_639_1"]?.text == "en" }
            name = english?["data"]?.object?.content(key)?.trimmed.nilIfBlank ?? name
        }
        let poster = options.art.best(o.object("images")?.array("posters"), original: o.content("original_language")) ?? o.content("poster_path")
        return FriendTitle(name: name?.trimmed.nilIfBlank, poster: poster.map { tmdbImage($0, "w342") })
    }

    /// The page doesn't say what an IMDb id is: a film where TMDB has one under it.
    private func friendNumber(_ id: String) async -> (String, String)? {
        if let t = Tmdb.tmdbId(id) { return (t.kind, t.id) }
        guard let found = try? await tmdb.get("find/\(id)", ["external_source": "imdb_id"]) else { return nil }
        for (list, kind) in [("movie_results", "movie"), ("tv_results", "tv")] { if let n = found[list]?[0]?["id"]?.text { return (kind, n) } }
        return nil
    }
}

/// "3h ago" (profile-bits.tsx).
public func timeAgo(_ at: Int, now: Int) -> (words: String, n: Int) {
    let s = max(1, (now - at) / 1000), m = s / 60, h = m / 60, d = h / 24, mo = d / 30
    if s < 60 { return (trKey("just now"), 0) }
    if m < 60 { return (trKey("{n}m ago"), m) }
    if h < 24 { return (trKey("{n}h ago"), h) }
    if d < 30 { return (trKey("{n}d ago"), d) }
    return mo < 12 ? (trKey("{n}mo ago"), mo) : (trKey("{n}y ago"), mo / 12)
}
