import Foundation

/// One of the scores on a title's first line (hero-ratings.tsx).
public struct TitleScore: Hashable, Sendable, Identifiable {
    /// In the order they stand.
    public enum Source: String, CaseIterable, Sendable {
        case mal, imdb, tmdb, rt, audience, letterboxd, metacritic, trakt, simkl, mdblist

        private var stem: String {
            switch self {
            case .mal: "Mal"
            case .imdb: "Imdb"
            case .tmdb: "Tmdb"
            case .rt: "Rt"
            case .audience: "Popcorn"
            case .letterboxd: "Letterboxd"
            case .metacritic: "Metacritic"
            case .trakt: "Trakt"
            case .simkl: "Simkl"
            case .mdblist: "Mdblist"
            }
        }
        /// The settings that have it on cards, and on title pages.
        public var cardField: String { "show\(stem)Badge" }
        public var pageField: String { self == .audience ? "showRtAudienceDetail" : "show\(stem)Detail" }
        /// The key its score on cards is asked for with.
        public var needs: String? {
            switch self {
            case .imdb, .tmdb: "tmdbKey"
            case .rt: "omdbKey"
            case .audience, .metacritic, .letterboxd, .mdblist, .trakt: "mdblistKey"
            case .simkl, .mal: nil
            }
        }
    }

    public var source: Source
    public var text: String
    public var number: Double
    /// Its page there.
    public var opens: String?
    public var id: String { source.rawValue }

    public init(_ source: Source, _ text: String, number: Double, opens: String? = nil) {
        self.source = source; self.text = text; self.number = number; self.opens = opens
    }

    /// Sixty of a hundred is where Rotten Tomatoes calls it fresh.
    public var isFresh: Bool { number >= 60 }
    public enum Band: Sendable { case good, fair, poor }
    public var band: Band { number >= 61 ? .good : number >= 40 ? .fair : .poor }

    /// Which scores a page would rather show, the first ones first: for an anime those of the people
    /// who watch anime, for a film the critics', and for a series the audience's, as few critics follow one.
    public static func order(movie: Bool, anime: Bool) -> [Source] {
        if anime { return [.mal, .imdb, .rt, .simkl, .trakt, .audience, .metacritic, .letterboxd, .tmdb, .mdblist] }
        return movie ? [.imdb, .rt, .letterboxd, .metacritic, .tmdb, .trakt, .audience, .simkl, .mdblist, .mal]
            : [.imdb, .rt, .tmdb, .trakt, .metacritic, .audience, .simkl, .letterboxd, .mdblist, .mal]
    }

    /// The first two a title has of those the profile shows on title pages; three for an anime.
    public static func line(head: HeadScores, ratings r: TitleRatings?, tmdb: Double? = nil, imdb id: String?, movie: Bool, anime: Bool, settings: JSON.Object?) -> [TitleScore] {
        guard settings?["showDetailRatings"]?.bool != false else { return [] }
        let tt = id.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        func at(_ page: (String) -> String) -> String? { tt.map(page) }
        func whole(_ v: Double) -> String { String(Int(v.rounded())) }
        let all = order(movie: movie, anime: anime).lazy.compactMap { s -> TitleScore? in
            guard settings?[s.pageField]?.bool != false else { return nil }
            switch s {
            case .mal: return anime ? head.mal.map { TitleScore(s, $0, number: Double($0) ?? 0) } : nil
            case .imdb: return head.imdb.map { TitleScore(s, $0, number: Double($0) ?? 0, opens: at { "https://www.imdb.com/title/\($0)/" }) }
            case .tmdb: return anime ? nil : tmdb.flatMap { $0 > 0 ? TitleScore(s, Num.oneDecimal($0), number: $0) : nil }
            case .rt: return head.rt.map { TitleScore(s, "\($0)%", number: Double($0)) }
            case .audience: return r?.rtAudience.map { TitleScore(s, "\($0)%", number: Double($0)) }
            case .letterboxd: return r?.letterboxd.map { TitleScore(s, Num.oneDecimal($0), number: $0, opens: at { "https://letterboxd.com/imdb/\($0)/" }) }
            case .metacritic: return r?.metacritic.map { TitleScore(s, String($0), number: Double($0)) }
            case .trakt: return r?.trakt.map { TitleScore(s, "\($0)%", number: Double($0), opens: at { "https://trakt.tv/search/imdb/\($0)" }) }
            case .simkl: return r?.simkl.map { TitleScore(s, Num.oneDecimal($0), number: $0, opens: at { "https://api.simkl.com/redirect?to=simkl&imdb=\($0)" }) }
            case .mdblist: return r?.mdblist.map { TitleScore(s, whole($0), number: $0, opens: at { "https://mdblist.com/\(movie ? "movie" : "show")/\($0)" }) }
            }
        }
        return Array(all.prefix(anime ? 3 : 2))
    }
}

extension Browsing {
    /// An anime's own scores: MyAnimeList's, and IMDb's by Harbor's service where OMDb gave none.
    public func animeScores(of m: Meta, facts: TitleFacts?, imdb: String?, service: String) async -> AnimeScores {
        async let theirs: String? = {
            guard let id = await animeIds(m, facts)?.mal else { return nil }
            for base in [Anime.base, Anime.fallback] {
                if let body = try? await http.getObject("\(base)/anime/\(id)"), let s = Anime.score(body) { return s }
            }
            return nil
        }()
        var backup: String?
        if let imdb, imdb.wholeMatch(of: /tt\d+/) != nil { backup = (try? await http.getObject("\(service)/api/imdb/title/\(imdb)")).flatMap(Ratings.backupImdb) }
        return AnimeScores(mal: await theirs, imdb: backup)
    }
}

extension Ratings {
    /// Simkl's own, which Harbor's service knows (simkl/ratings.ts).
    public static func simkl(_ http: HTTPClient, imdb: String, service: String) async -> Double? {
        guard imdb.wholeMatch(of: /tt\d+/) != nil, let o = try? await http.getObject("\(service)/api/simkl/ratings?ids=imdb%3A\(imdb)") else { return nil }
        return o["ratings"]?["imdb:\(imdb)"]?["rating"]?.double.flatMap { $0 > 0 ? $0 : nil }
    }
}
