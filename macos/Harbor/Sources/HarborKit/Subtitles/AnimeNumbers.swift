import Foundation

/// How subtitle sites know an anime's episode (anime-numbering.ts). Its own entry counts from one in each
/// cour; the sites go by IMDb, and by the running number for a show that never stopped.
public struct AnimeNumbers: Hashable, Sendable {
    public var imdb: String?
    /// Nil for a show counted through.
    public var season: Int?
    public var episode: Int?

    public init(imdb: String? = nil, season: Int? = nil, episode: Int? = nil) { self.imdb = imdb; self.season = season; self.episode = episode }

    /// "kitsu:7442:5" → ("kitsu", 7442).
    static func entry(_ id: String) -> (site: String, number: Int)? {
        let p = id.split(on: ":")
        guard p.count > 1, ["kitsu", "mal", "anilist", "anidb"].contains(p[0]), let n = Int(p[1]) else { return nil }
        return (p[0], n)
    }

    /// From AniZip's page of the entry. An entry over two seasons or more is one long run.
    static func read(_ page: JSON.Object, episode: Int?) -> AnimeNumbers {
        var out = AnimeNumbers(imdb: page.object("mappings")?.content("imdb_id").flatMap { $0.hasPrefix("tt") ? $0 : nil })
        guard let episode, episode > 0, let all = page.object("episodes") else { return out }
        func whole(_ o: JSON.Object?, _ k: String) -> Int? { o?.int(k).flatMap { $0 > 0 ? $0 : nil } }
        let seasons = Set(all.compactMap { whole($0.value.object, "seasonNumber") })
        if seasons.count >= 2 { out.episode = episode; return out }
        if let e = all[String(episode)]?.object, let s = whole(e, "seasonNumber"), let n = whole(e, "episodeNumber") { out.season = s; out.episode = n }
        return out
    }
}

/// Looks them up, once for each entry.
public actor AnimeNumberBook {
    public static let shared = AnimeNumberBook()
    private var pages: [String: JSON.Object] = [:]

    /// Nil for what isn't one of an anime site's own entries, and where nothing is known of it.
    public func find(_ videoId: String, episode: Int?, http: HTTPClient) async -> AnimeNumbers? {
        guard let e = AnimeNumbers.entry(videoId) else { return nil }
        let key = "\(e.site)_id=\(e.number)"
        if pages[key] == nil {
            guard let page = try? await http.getObject("https://api.ani.zip/mappings?\(key)") else { return nil }
            if pages.count > 200 { pages.removeAll() }
            pages[key] = page
        }
        let n = AnimeNumbers.read(pages[key]!, episode: episode)
        return n == AnimeNumbers() ? nil : n
    }
}
