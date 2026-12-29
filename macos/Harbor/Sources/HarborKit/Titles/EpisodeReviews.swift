import Foundation

// What people wrote of one episode, on IMDb with a score out of ten and on Trakt (episode-reviews.ts).

public struct EpisodeReview: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable { case imdb, trakt }
    public var id: String
    public var source: Source
    public var name: String
    public var picture: String?
    public var stars: Int?
    public var at = 0
    public var likes = 0
    public var title = ""
    public var text: CommentText
    public var spoiler = false
    public var link: String
}

public enum ReviewOrder: String, CaseIterable, Sendable {
    case liked, recent, highest, lowest, longest

    var imdb: String {
        switch self {
        case .liked, .longest: "{by:HELPFULNESS_SCORE, order:DESC}"
        case .recent: "{by:SUBMISSION_DATE, order:DESC}"
        case .highest: "{by:USER_RATING, order:DESC}"
        case .lowest: "{by:USER_RATING, order:ASC}"
        }
    }

    var trakt: String {
        switch self {
        case .liked, .longest: "likes"
        case .recent: "newest"
        case .highest: "highest"
        case .lowest: "lowest"
        }
    }

    public func sorted(_ all: [EpisodeReview]) -> [EpisodeReview] {
        all.stableSorted { a, b in
            switch self {
            case .liked: a.likes > b.likes
            case .recent: a.at > b.at
            case .highest: (a.stars ?? -1) > (b.stars ?? -1)
            case .lowest: (a.stars ?? 11) < (b.stars ?? 11)
            case .longest: a.text.plain.length > b.text.plain.length
            }
        }
    }
}

public actor EpisodeReviews {
    public struct Page: Sendable {
        public var reviews: [EpisodeReview] = []
        public var failed: Set<EpisodeReview.Source> = []
        /// Which of the two have more.
        public var more: Set<EpisodeReview.Source> = []
    }

    static let size = 25
    private let http: HTTPClient
    private let trakt: TraktComments?
    private let show: String
    private let at: SeasonEpisode
    private var episode: String?
    private var order = ReviewOrder.liked
    /// Where each goes on; nil once it has given all it has.
    private var imdbNext: String? = ""
    private var traktNext: Int? = 1

    /// Nil where the show has no number at IMDb.
    public init?(_ http: HTTPClient, trakt: TraktComments?, show: String, at: SeasonEpisode, episode: String? = nil) {
        guard show.wholeMatch(of: /tt\d+/) != nil, (0...100_000).contains(at.season), (1...100_000).contains(at.episode) else { return nil }
        self.http = http; self.trakt = trakt; self.show = show; self.at = at
        self.episode = episode.flatMap { $0.wholeMatch(of: /tt\d+/) != nil ? $0 : nil }
    }

    public func first(_ order: ReviewOrder) async -> Page { self.order = order; imdbNext = ""; traktNext = 1; return await next() }

    /// The next of each. Neither can sort by length, so for the longest both are read to their end.
    public func next() async -> Page {
        var out = await step()
        while order == .longest, out.failed.isEmpty, !out.more.isEmpty, !Task.isCancelled {
            let p = await step()
            out.reviews += p.reviews; out.failed = p.failed; out.more = p.more
        }
        var seen = Set<String>()
        out.reviews = out.reviews.filter { !$0.text.plain.isBlank && seen.insert($0.id).inserted }
        return out
    }

    private func step() async -> Page {
        let turn = order
        async let one = imdbPage(turn)
        async let two = traktPage(turn)
        let (a, b) = await (one, two)
        var out = Page()
        if let a { out.reviews += a } else { out.failed.insert(.imdb) }
        if let b { out.reviews += b } else { out.failed.insert(.trakt) }
        if imdbNext != nil { out.more.insert(.imdb) }
        if traktNext != nil { out.more.insert(.trakt) }
        return out
    }

    private func traktPage(_ order: ReviewOrder) async -> [EpisodeReview]? {
        guard let trakt, let page = traktNext else { traktNext = nil; return [] }
        guard let got = try? await trakt.list(order.trakt, page: page, size: Self.size) else { return nil }
        traktNext = got.count < Self.size ? nil : page + 1
        return got.map { c in
            EpisodeReview(id: "trakt:\(c.id)", source: .trakt, name: c.name, picture: c.picture, stars: c.stars, at: c.at, likes: c.likes, text: c.text, spoiler: c.spoiler, link: "https://trakt.tv/comments/\(c.id)")
        }
    }

    // MARK: IMDb

    /// Nil when it didn't answer. What goes into the question is checked first: numbers, and marks IMDb gave.
    private func ask(_ query: String) async -> JSON.Object? {
        let r = await within(12_000) { [http] in
            try await http.send(HTTPRequest("POST", "https://api.graphql.imdb.com/", headers: ["Content-Type": "application/json", "x-imdb-client-name": "harbor"], body: JSON.object(["query": .string(query)]).data))
        }
        guard let r, r.ok else { return nil }
        return r.json?["data"]?.object
    }

    private static func mark(_ s: String?) -> String? { s.flatMap { !$0.isEmpty && $0.wholeMatch(of: /[\w+\/=\-]+/) != nil ? $0 : nil } }

    /// The episode's own number, from the season's list. `known` is false when IMDb didn't answer.
    private func find() async -> (id: String?, known: Bool) {
        if let episode { return (episode, true) }
        var after = ""
        for _ in 0..<8 {
            guard let data = await ask("{ title(id:\"\(show)\"){ episodes{ episodes(first:250\(after), filter:{includeSeasons:[\"\(at.season)\"]}){ pageInfo{hasNextPage endCursor} edges{ node{ id series{ displayableEpisodeNumber{ episodeNumber{text} } } } } } } } }") else { return (nil, false) }
            guard let list = data["title"]?["episodes"]?["episodes"]?.object else { return (nil, true) }
            for e in list.array("edges") ?? [] {
                if let n = e["node"], n["series"]?["displayableEpisodeNumber"]?["episodeNumber"]?["text"]?.text == String(at.episode), let id = n["id"]?.content, id.wholeMatch(of: /tt\d+/) != nil { episode = id; return (id, true) }
            }
            guard list["pageInfo"]?["hasNextPage"]?.bool == true, let end = Self.mark(list["pageInfo"]?["endCursor"]?.text) else { break }
            after = ", after:\"\(end)\""
        }
        return (nil, true)
    }

    private func imdbPage(_ order: ReviewOrder) async -> [EpisodeReview]? {
        guard let from = imdbNext else { return [] }
        let there = await find()
        guard there.known else { return nil }
        guard let id = there.id else { imdbNext = nil; return [] }
        guard let data = await ask("{ title(id:\"\(id)\"){ reviews(first:\(Self.size)\(from.isEmpty ? "" : ", after:\"\(from)\""), sort:\(order.imdb)){ pageInfo{hasNextPage endCursor} edges{ node{ id author{nickName} authorRating summary{originalText} text{originalText{plainText}} submissionDate helpfulness{upVotes} spoiler } } } } }") else { return nil }
        let list = data["title"]?["reviews"]?.object
        imdbNext = list?["pageInfo"]?["hasNextPage"]?.bool == true ? Self.mark(list?["pageInfo"]?["endCursor"]?.text) : nil
        return (list?.array("edges") ?? []).compactMap { e in
            guard let n = e["node"]?.object, let id = n.content("id"), id.wholeMatch(of: /\w+/) != nil else { return nil }
            return EpisodeReview(id: "imdb:\(id)", source: .imdb, name: n.object("author")?.content("nickName") ?? "IMDb", stars: n.int("authorRating"),
                                 at: n.content("submissionDate").map { ISODate.instantMs($0) ?? ISODate.dateMs($0.take(10)) ?? 0 } ?? 0, likes: n["helpfulness"]?["upVotes"]?.looseInt ?? 0,
                                 title: n["summary"]?["originalText"]?.content?.trimmed ?? "", text: CommentText(plain: n["text"]?["originalText"]?["plainText"]?.content ?? ""),
                                 spoiler: n["spoiler"]?.bool ?? false, link: "https://www.imdb.com/review/\(id)/")
        }
    }

    /// Of those who gave one.
    public static func average(_ all: [EpisodeReview]) -> Double? {
        let s = all.compactMap(\.stars)
        return s.isEmpty ? nil : Double(s.reduce(0, +)) / Double(s.count)
    }
}
