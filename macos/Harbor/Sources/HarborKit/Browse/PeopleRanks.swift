import Foundation

/// The lists the People page switches between, as Harbor's service publishes them every week
/// (service/scripts/rankings-lib.mjs, people-source-switch.tsx).
public enum PeopleSource: String, CaseIterable, Sendable {
    case trending, tmdb, consensus

    public var label: String {
        switch self {
        case .trending: "Trending"
        case .tmdb: "Top on TMDB"
        case .consensus: "Consensus"
        }
    }

    public var about: String {
        switch self {
        case .trending: "People from the week's hottest titles, weighted by what is being talked about."
        case .tmdb: "Steady popularity across TMDB right now."
        case .consensus: "A blend of the sources above by percentile. Degrades gracefully when one is missing."
        }
    }
}

public enum PeopleDepartment: String, CaseIterable, Sendable {
    case acting = "Acting", directing = "Directing", production = "Production", writing = "Writing"

    /// The tab, and one of its people.
    public var label: String { one + "s" }
    public var one: String {
        switch self {
        case .acting: "Actor"
        case .directing: "Director"
        case .production: "Producer"
        case .writing: "Writer"
        }
    }
}

/// Someone in one of the lists (harbor-rank.ts `PersonRankEntry`).
public struct RankedPerson: Hashable, Sendable, Identifiable {
    /// Against last week's list; nil on the list itself means there was none to compare with.
    public enum Movement: Hashable, Sendable { case new, moved(Int) }

    public var id: Int
    public var rank: Int
    public var name: String
    public var photo: String?
    public var department: PeopleDepartment
    public var knownFor: [Meta]
    /// Up is positive.
    public var movement: Movement?
    /// The lists a blended place came from.
    public var blend: [PeopleSource] = []
    public var country: String?
    var genres: [String] = []
    var genreScores: [String: Double]?

    /// As the service writes it.
    init?(_ e: JSON, place: Int, _ department: PeopleDepartment) {
        guard let o = e.object, let id = o.int("id"), let name = o.content("name") else { return nil }
        self.id = id; self.name = name; self.department = department
        rank = o.int("rank") ?? place
        photo = o.content("profilePath").map { tmdbImage($0, "w342") }
        let known: [Meta] = (o.array("knownFor") ?? []).compactMap { k in
            Self.work(k, title: k["title"].content, kind: k["mediaType"].content, poster: k["posterPath"].content, year: k["releaseInfo"].content)
        }
        knownFor = Self.once(known)
        if let by = o.int("delta") { movement = .moved(by) } else if o["delta"]?.isNull == true { movement = .new }
        blend = (o.strings("blendSources") ?? []).compactMap(PeopleSource.init)
        country = o.content("country")
        genres = o.strings("genres") ?? []
        genreScores = o.object("genreScores").map { s in Dictionary(s.map { ($0, $1.looseDouble ?? 0) }) { $1 } }
    }

    /// As TMDB's own list gives them (rankings.tsx): nobody without a well-known work, or with an adult one.
    init?(tmdb e: JSON) {
        guard let o = e.object, let id = o.int("id"), let name = o.content("name"), o.bool("adult") != true,
              let department = o.content("known_for_department").flatMap(PeopleDepartment.init) else { return nil }
        let works = o.array("known_for") ?? []
        guard !works.contains(where: { $0["adult"].looseBool == true }), works.contains(where: { ($0["vote_count"].looseInt ?? 0) >= 200 }) else { return nil }
        self.id = id; self.name = name; self.department = department
        rank = 0
        photo = o.content("profile_path").map { tmdbImage($0, "w342") }
        let known: [Meta] = works.compactMap { k in
            Self.work(
                k, title: k["title"].content ?? k["name"].content, kind: k["media_type"].content, poster: k["poster_path"].content,
                year: (k["release_date"].content ?? k["first_air_date"].content)?.take(4))
        }
        knownFor = Self.once(known)
    }

    /// A list may name a work twice, once for each thing they did on it.
    private static func once(_ all: [Meta]) -> [Meta] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    private static func work(_ e: JSON, title: String?, kind: String?, poster: String?, year: String?) -> Meta? {
        guard let id = e["id"].looseInt, let title, let kind, kind == "movie" || kind == "tv" else { return nil }
        return Meta(id: "tmdb:\(kind):\(id)", type: kind == "movie" ? "movie" : "series", name: title, poster: poster.map { tmdbImage($0, "w342") }, releaseInfo: year)
    }
}

/// What the People page's bar cuts a list down to (people.tsx).
public struct PeopleFilter: Hashable, Sendable {
    public var text: String
    /// "Science Fiction": one of `genres`.
    public var genre: String?
    /// A country's code, as in `PeopleManifest.countries`: where they were born.
    public var country: String?

    public init(text: String = "", genre: String? = nil, country: String? = nil) { self.text = text; self.genre = genre; self.country = country }

    public static let genres = [
        "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Music", "Mystery",
        "Romance", "Science Fiction", "Thriller", "War", "Western",
    ]

    public var isEmpty: Bool { text.isBlank && genre == nil && country == nil }

    /// Those that fit, numbered again from 1.
    public func callAsFunction(_ people: [RankedPerson]) -> [RankedPerson] {
        if isEmpty { return people }
        let q = text.trimmed.lowercased()
        func score(_ p: RankedPerson) -> Double { genre.flatMap { p.genreScores?[$0] } ?? 0 }
        var out = people.filter { p in
            if !q.isEmpty, !p.name.lowercased().contains(q) { return false }
            if let country, p.country != country { return false }
            guard let genre else { return true }
            return p.genreScores == nil ? p.genres.contains(genre) : score(p) > 0
        }
        if genre != nil { out = out.stableSorted { score($0) > score($1) } }
        for i in out.indices { out[i].rank = i + 1 }
        return out
    }
}

/// The parts a long list is divided into (people-tier-band.tsx).
public enum PeopleBand: String, CaseIterable, Sendable {
    case ten = "Top 10", twentyFive = "11-25", fifty = "26-50", hundred = "51-100", rest = "101+"

    public init(rank: Int) {
        self = switch rank {
        case ...10: .ten
        case ...25: .twentyFive
        case ...50: .fifty
        case ...100: .hundred
        default: .rest
        }
    }
}

/// What the service says it has.
public struct PeopleManifest: Hashable, Sendable {
    public struct Country: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
    }

    public var sources: [PeopleSource]
    public var countries: [Country]

    init?(_ json: JSON?) {
        guard let o = json?.object, let sources = o.strings("sources"), o.array("departments") != nil else { return nil }
        self.sources = sources.compactMap(PeopleSource.init)
        countries = (o.array("countries") ?? []).compactMap { c in c["iso"].content.flatMap { iso in c["name"].content.map { Country(id: iso, name: $0) } } }
    }
}

public struct PeopleList: Hashable, Sendable {
    /// Where it came from: the service, a copy kept from before (it couldn't be reached), or
    /// TMDB asked directly.
    public enum Origin: Sendable { case service, kept, tmdb }
    public var people: [RankedPerson]
    public var origin: Origin
}
