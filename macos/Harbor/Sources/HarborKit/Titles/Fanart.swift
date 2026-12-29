import Foundation

/// What fanart.tv has of a title (fanart.ts).
public struct FanartPictures: Hashable, Sendable {
    public var logo: String?
    public var poster: String?
    public var backdrops: [String] = []
    public var seasonPosters: [Int: String] = [:]
    public var backdrop: String? { backdrops.first }
    public var isEmpty: Bool { logo == nil && poster == nil && backdrops.isEmpty && seasonPosters.isEmpty }

    public init() {}

    public init(_ o: JSON.Object, movie: Bool) {
        func first(_ keys: String...) -> String? { keys.lazy.compactMap { Self.ranked(o[$0]).first?.url }.first }
        logo = movie ? first("hdmovielogo", "movielogo") : first("hdtvlogo", "clearlogo")
        poster = first(movie ? "movieposter" : "tvposter")
        backdrops = Self.ranked(o[movie ? "moviebackground" : "showbackground"]).map(\.url)
        for p in Self.ranked(o["seasonposter"]) { if let n = p.season, seasonPosters[n] == nil { seasonPosters[n] = p.url } }
    }

    /// English first, then those without words, the best liked of each before the rest.
    private static func ranked(_ v: JSON?) -> [(url: String, season: Int?)] {
        (v?.array ?? []).compactMap(\.object).compactMap { o -> (url: String, season: Int?, tongue: Int, likes: Int)? in
            guard let url = o.content("url") else { return nil }
            let tongue = switch o.content("lang") { case "en": 2; case "00": 1; default: 0 }
            return (url.replacingOccurrences(of: "http://", with: "https://"), o.int("season").flatMap { $0 >= 0 ? $0 : nil }, tongue, o.int("likes") ?? 0)
        }
        .stableSorted { ($0.tongue, $0.likes) > ($1.tongue, $1.likes) }
        .map { ($0.url, $0.season) }
    }
}

/// fanart.tv, asked with the profile's own key. An answer is kept for six hours.
public actor Fanart {
    private let http: HTTPClient
    private let key: String
    private let clock: @Sendable () -> Int
    private var kept: [String: (at: Int, art: FanartPictures)] = [:]

    public init?(http: HTTPClient, key: String?, clock: @escaping @Sendable () -> Int = { nowMs() }) {
        guard let key = key?.trimmed.nilIfEmpty else { return nil }
        self.http = http; self.key = key; self.clock = clock
    }

    /// A film goes by TMDB's number or IMDb's, a show by TheTVDB's.
    public func pictures(movie: Bool, id: String) async -> FanartPictures? {
        let path = "\(movie ? "movies" : "tv")/\(id)"
        if let k = kept[path], clock() - k.at < 6 * 3_600_000 { return k.art }
        let r = await within(8_000) { [http, key] in try await http.send(HTTPRequest("GET", "https://webservice.fanart.tv/v3/\(path)?api_key=\(key.queryEncoded)")) }
        // It has nothing of many titles, and says so with a 404: that is an answer too.
        guard let r, r.ok || r.status == 404 else { return nil }
        let art = r.ok ? r.json?.object.map { FanartPictures($0, movie: movie) } ?? FanartPictures() : FanartPictures()
        if kept.count > 200 { kept = [:] }
        kept[path] = (clock(), art)
        return art
    }
}

extension Browsing {
    /// What fanart.tv has of `m`, whose number at TMDB is `known` where it was found already.
    public func fanart(of m: Meta, tmdb known: String?, from fanart: Fanart) async -> FanartPictures? {
        let own = m.imdbId ?? m.id, imdb = own.startsWith("tt") ? own.substringBefore(":") : nil
        let number = (known.flatMap(Tmdb.tmdbId) ?? Tmdb.tmdbId(m.id)).flatMap { $0.kind == (m.type == "movie" ? "movie" : "tv") ? $0.id : nil }
        if m.type == "movie" {
            guard let id = number ?? imdb else { return nil }
            return await fanart.pictures(movie: true, id: "\(id)")
        }
        guard let id = await theTvdb(m, tmdb: number.map { "\($0)" }, imdb: imdb) else { return nil }
        return await fanart.pictures(movie: false, id: "\(id)")
    }

    /// A show's number at TheTVDB: an anime's from the list that joins them, else what TMDB says.
    private func theTvdb(_ m: Meta, tmdb number: String?, imdb: String?) async -> Int? {
        if let k = ["kitsu", "mal", "anilist"].first(where: { m.id.startsWith("\($0):") }) {
            let n = m.id.dropFirst(k.count + 1).prefix { $0.isNumber }
            return (try? await http.getObject("https://api.ani.zip/mappings?\(k)_id=\(n)"))?.object("mappings")?.int("thetvdb_id").flatMap { $0 > 0 ? $0 : nil }
        }
        var number = number
        if number == nil, tmdb.hasKey, let imdb { number = (try? await title(imdb: imdb, type: m.type))?.number.description }
        guard let number, tmdb.hasKey else { return nil }
        return (try? await tmdb.get("tv/\(number)/external_ids"))?.int("tvdb_id").flatMap { $0 > 0 ? $0 : nil }
    }
}
