import Foundation

/// One of the titles a studio's, a network's or a country's facts are taken from.
public struct AroundTitle: Hashable, Sendable {
    public var meta: Meta
    public var number: Int
    public var imdb: String?
    public var year: Int?
    public var rating: Double?
    public var votes = 0
    /// In dollars.
    public var revenue = 0
    public var episodes = 0
    public var seasons = 0
    public var onAir = false
    public var saga: Saga?
}

/// Someone who is in several of them.
public struct AroundPerson: Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let photo: String?
    /// What they do behind the camera: "Director".
    public let job: String?
    public var titles = 1
    var weight = 0
}

/// Who a studio or a network is.
public struct AroundDetails: Hashable, Sendable {
    public var country: String?
    public var headquarters: String?
    public var homepage: String?
    /// The company it belongs to, a studio.
    public var parent: TitleFilter?
}

/// tmdb-brands.ts `BrandStats`: told from its best known, best earning and first titles, as TMDB
/// has no such facts of its own.
public struct AroundFacts: Hashable, Sendable {
    public var first: AroundTitle?
    /// The titles looked at.
    public var titles: [AroundTitle] = []
    public var grossing: [AroundTitle] = []
    public var longest: [AroundTitle] = []
    public var acclaimed: AroundTitle?
    public var sagas: [Saga] = []
    public var faces: [AroundPerson] = []
    public var makers: [AroundPerson] = []
    /// The three it makes most, those the app has a page for.
    public var genres: [String] = []

    public var gross: Int { grossing.reduce(0) { $0 + $1.revenue } }
    public var onAir: Int { titles.count(where: \.onAir) }

    /// The decades since the first title, the oldest first; none for less than two.
    public func decades(now year: Int) -> [Int] {
        guard let from = first?.year.map({ $0 / 10 * 10 }), from < year / 10 * 10 else { return [] }
        return Array(stride(from: from, through: year / 10 * 10, by: 10))
    }

    static let sample = 16

    init(titles: [AroundTitle], credits: [JSON.Object], genres: [[Int]], first: Int?, isMovie: Bool) {
        self.titles = titles
        self.first = first.flatMap { n in titles.first { $0.number == n } }
        grossing = Array(titles.filter { $0.revenue > 0 }.stableSorted { $0.revenue > $1.revenue }.prefix(Self.sample))
        longest = isMovie ? [] : Array(titles.filter { $0.episodes > 0 }.stableSorted { $0.episodes > $1.episodes }.prefix(12))
        acclaimed = titles.filter { $0.rating != nil && $0.votes >= 500 }.stableSorted { $0.rating ?? 0 > $1.rating ?? 0 }.first

        var found: [Saga] = []
        for s in titles.compactMap(\.saga) {
            if let i = found.firstIndex(where: { $0.id == s.id }) { found[i].count = (found[i].count ?? 0) + 1 } else { found.append(Saga(id: s.id, name: s.name, backdrop: s.backdrop, count: 1)) }
        }
        // How many of these titles are in one orders them, and isn't how many films it has.
        sagas = found.stableSorted { $0.count ?? 0 > $1.count ?? 0 }.map { Saga(id: $0.id, name: $0.name, backdrop: $0.backdrop) }

        var often: [(id: Int, n: Int)] = []
        for g in genres.joined() { if let i = often.firstIndex(where: { $0.id == g }) { often[i].n += 1 } else { often.append((g, 1)) } }
        self.genres = Genres.names(often.stableSorted { $0.n > $1.n }.prefix(3).map(\.id), isMovie ? "movie" : "tv")

        var cast = Tally(), crew = Tally()
        for c in credits {
            for p in (c.array("cast") ?? []).prefix(8).compactMap(\.object) { cast.add(p, job: nil, weight: max(1, 8 - (p.int("order") ?? 8))) }
            for p in (c.array("crew") ?? []).compactMap(\.object) {
                let job = p.content("job") ?? p.array("jobs")?.first?.object?.content("job") ?? ""
                guard ["Director", "Creator", "Series Director"].contains(job) || !isMovie && job == "Writer" else { continue }
                crew.add(p, job: job, weight: job == "Director" || job == "Creator" ? 3 : 1)
            }
        }
        faces = cast.ranked; makers = crew.ranked
    }

    init() {}

    private struct Tally {
        var people: [AroundPerson] = []
        var at: [Int: Int] = [:]

        mutating func add(_ p: JSON.Object, job: String?, weight: Int) {
            guard let id = p.int("id"), let name = p.content("name") else { return }
            if let i = at[id] { people[i].titles += 1; people[i].weight += weight; return }
            at[id] = people.count
            people.append(AroundPerson(id: id, name: name, photo: p.content("profile_path").map { tmdbImage($0, "w185") }, job: job, weight: weight))
        }

        /// In two titles at least, unless there are hardly any people at all.
        var ranked: [AroundPerson] {
            Array(people.filter { $0.titles >= 2 || people.count < 6 }.stableSorted { ($0.titles, $0.weight) > ($1.titles, $1.weight) }.prefix(12))
        }
    }
}

private extension Sequence {
    /// Only the first of those that share a key.
    func once<K: Hashable>(_ key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }
}

extension TitleFilter {
    /// A studio, a network or a country: what has facts of its own.
    public var hasFacts: Bool { switch self { case .studio, .network, .country: true; default: false } }
}

extension Browsing {
    /// Nil for a country, and where TMDB doesn't answer.
    public func details(of f: TitleFilter) async -> AroundDetails? {
        guard !viewer.isKid else { return nil }
        let path: String
        switch f { case .studio(let id, _): path = "company/\(id)"; case .network(let id, _): path = "network/\(id)"; default: return nil }
        guard let o = try? await tmdb.get(path) else { return nil }
        let parent = o.object("parent_company").flatMap { p in p.int("id").flatMap { id in p.content("name").map { TitleFilter.studio(id: id, name: $0) } } }
        return AroundDetails(country: o.content("origin_country"), headquarters: o.content("headquarters")?.nilIfBlank, homepage: o.content("homepage")?.nilIfBlank, parent: parent)
    }

    /// `kind` is "movie" or "tv". Nil where TMDB has none of its titles.
    public func facts(of f: TitleFilter, kind: String) async -> AroundFacts? {
        guard !viewer.isKid, f.hasFacts, tmdb.hasKey else { return nil }
        let movie = kind == "movie", base = f.params(kind)
        func list(_ sort: String, _ votes: Int) async -> [BrowseTitle] {
            (try? await tmdb.discover(kind, base.merging(["sort_by": sort, "vote_count.gte": String(votes)]) { $1 })) ?? []
        }
        async let popular = list("popularity.desc", 50)
        async let earning = movie ? list("revenue.desc", 100) : []
        async let oldest = list((movie ? "primary_release_date" : "first_air_date") + ".asc", 20)
        let (p, e, o) = await (popular, earning, oldest)
        let wanted = (p.prefix(AroundFacts.sample) + e.prefix(AroundFacts.sample) + o.prefix(1)).filter { !$0.adult }.once(\.number)
        guard !wanted.isEmpty else { return nil }
        let more = ["append_to_response": movie ? "credits,external_ids" : "aggregate_credits,external_ids"]
        let got = await withTaskGroup(of: (Int, JSON.Object?).self) { group in
            for (i, t) in wanted.enumerated() { group.addTask { [tmdb] in (i, try? await tmdb.get("\(kind)/\(t.number)", more)) } }
            var all: [Int: JSON.Object] = [:]
            for await (i, d) in group { all[i] = d }
            return all
        }
        if Task.isCancelled || got.isEmpty { return nil }
        let known = wanted.indices.compactMap { i in got[i].map { (wanted[i], $0) } }
        return AroundFacts(titles: known.map { Self.around($0, $1) }, credits: known.map { $1.object(movie ? "credits" : "aggregate_credits") ?? [:] },
                           genres: known.map { ($1.array("genres") ?? []).compactMap { $0["id"]?.looseInt } }, first: o.first?.number, isMovie: movie)
    }

    private static func around(_ t: BrowseTitle, _ d: JSON.Object) -> AroundTitle {
        let score = d.double("vote_average") ?? 0
        let saga = d.object("belongs_to_collection").flatMap { c in c.int("id").flatMap { id in c.content("name").map { Saga(id: id, name: $0, backdrop: c.content("backdrop_path").map { tmdbImage($0, "w780") }) } } }
        return AroundTitle(
            meta: t.meta, number: t.number, imdb: d.content("imdb_id") ?? d.object("external_ids")?.content("imdb_id"),
            year: (d.content("release_date") ?? d.content("first_air_date"))?.take(4).toInt.flatMap { $0 > 1880 ? $0 : nil }, rating: score > 0 ? (score * 10).rounded() / 10 : nil,
            votes: d.int("vote_count") ?? 0, revenue: d.int("revenue") ?? 0, episodes: d.int("number_of_episodes") ?? 0, seasons: d.int("number_of_seasons") ?? 0,
            onAir: d.content("status") == "Returning Series", saga: saga)
    }

    // MARK: - A country's canon

    /// wikidata-canon.ts: the country's films or shows with the most articles about them, the most
    /// written about first. None for less than eight.
    public func canon(of iso: String, kind: String, over outside: HTTPClient? = nil) async -> [Meta] {
        guard !viewer.isKid, let name = GenreBook.countries[iso.uppercased()] else { return [] }
        let query = Self.canonQuery(name, kind).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let r = await within(20_000) { [http = outside ?? http] in try await http.send(HTTPRequest("GET", "https://query.wikidata.org/sparql?format=json&query=\(query)", headers: ["Accept": "application/sparql-results+json"])) }
        guard let r, r.ok, let j = r.json else { return [] }
        let all = Self.canon(j, kind)
        return all.count < 8 ? [] : all
    }

    static func canonQuery(_ country: String, _ kind: String) -> String {
        let tv = kind == "tv"
        return """
        SELECT ?w ?wl (MIN(?y) AS ?year) (SAMPLE(?id) AS ?imdb) (SAMPLE(?s) AS ?reach) WHERE {
          ?w \(tv ? "wdt:P31/wdt:P279* wd:Q5398426" : "wdt:P31 wd:Q11424") ; wdt:P495 wd:\(country) ; wikibase:sitelinks ?s . FILTER(?s >= 5)
          ?w wdt:P345 ?id
          OPTIONAL { ?w \(tv ? "wdt:P580" : "wdt:P577") ?d BIND(YEAR(?d) AS ?y) }
          ?w rdfs:label ?wl FILTER(LANG(?wl)="en")
        } GROUP BY ?w ?wl ORDER BY DESC(?reach) LIMIT 120
        """
    }

    static func canon(_ j: JSON, _ kind: String) -> [Meta] {
        (j["results"]?["bindings"]?.array ?? []).compactMap { r -> Meta? in
            guard let id = r["imdb"]?["value"]?.content, id.hasPrefix("tt"), let name = r["wl"]?["value"]?.content else { return nil }
            let year = r["year"]?["value"]?.content?.toInt.flatMap { $0 > 1880 ? $0 : nil }
            return Meta(id: id, type: kind == "tv" ? "series" : "movie", name: name, poster: "https://images.metahub.space/poster/small/\(id)/img",
                        background: CuratedList.backdrop(id), releaseInfo: year.map(String.init))
        }.once(\.id)
    }

    // MARK: - A genre's people and subjects

    /// Six of the people the genre is known for, others each day (genre-spotlights.ts), a row of
    /// what they did in it for each.
    func peopleRows(_ genre: String, id: Int) -> [RowSpec] {
        var all = (GenreBook.people[genre] ?? []).map(GenrePerson.init)
        if all.count > 6 {
            var draw = Chance.Numbers(UInt32(truncatingIfNeeded: clock.dayIndex), genre)
            all = Array(draw.shuffled(all).prefix(6))
        }
        return all.map { p in
            RowSpec("\(GenrePerson.row)\(p.name)", "\(p.name)'s \(p.what)", kicker: "Spotlight", pages: false) { [self] _ in try await titles(of: p, genre: id) }
        }
    }

    public func person(for p: GenrePerson) async throws -> PersonHit? { try await person(named: p.query, role: p.craft) }

    func titles(of p: GenrePerson, genre: Int) async throws -> [Meta] {
        guard let hit = try await person(for: p) else { return [] }
        let raw = try await tmdb.get("person/\(hit.id)", ["append_to_response": "combined_credits,external_ids"])
        func credits(_ list: String) -> [PersonCredit] { (raw["combined_credits"]?[list]?.array ?? []).compactMap { PersonCredit($0, options: options) } }
        return p.best(cast: p.craft == .actor || p.presents ? credits("cast") : [], crew: p.craft == .actor ? [] : credits("crew"), genre: genre).cards
    }

    /// Subjects within the genre: "Spaghetti Westerns" (genre-topics.ts), by TMDB's keywords.
    func topicRows(_ genre: String, kind: String) -> [RowSpec] {
        (GenreBook.topics[genre] ?? []).map { t in
            let words = KeywordIds()
            return RowSpec("topic-\(t.id)", t.title, kicker: t.kicker) { [tmdb] page in
                let ids = await words.of(t.keywords, tmdb)
                if ids.isEmpty { return [] }
                var p = ["sort_by": "vote_average.desc", "vote_count.gte": String(t.votes), "with_keywords": ids.map(String.init).joined(separator: "|")]
                p["with_genres"] = t.genres
                return try await tmdb.discover(kind, p, page: page).cards
            }
        }
    }
}

/// The numbers TMDB has its keywords by, looked up once for a row.
private actor KeywordIds {
    private var asked: Task<[Int], Never>?

    func of(_ names: [String], _ tmdb: TmdbBrowse) async -> [Int] {
        if let asked { return await asked.value }
        let task = Task {
            await withTaskGroup(of: (Int, Int?).self) { group in
                for (i, n) in names.enumerated() {
                    group.addTask {
                        let found = (try? await tmdb.get("search/keyword", ["query": n]))?.array("results") ?? []
                        return (i, (found.first { $0["name"]?.content?.trimmed.lowercased() == n } ?? found.first)?["id"]?.looseInt)
                    }
                }
                var all: [Int: Int] = [:]
                for await (i, n) in group { all[i] = n }
                return names.indices.compactMap { all[$0] }
            }
        }
        asked = task
        let ids = await task.value
        if ids.isEmpty { asked = nil }
        return ids
    }
}

/// Someone a genre is known for, from a line of `GenreBook.people`.
public struct GenrePerson: Hashable, Sendable {
    /// How the row's key starts; the name follows.
    public static let row = "spotlight-"

    public let name: String
    public let what: String
    let craft: AwardWinner.Role
    /// Shown as themselves, which else doesn't count.
    let presents: Bool
    let related: [Int]
    let query: String

    init(_ line: String) {
        let p = line.components(separatedBy: "|")
        func at(_ i: Int) -> String { i < p.count ? p[i] : "" }
        name = at(0); what = at(1); craft = at(2) == "d" ? .director : at(2) == "w" ? .writer : .actor
        presents = at(3) == "p"; related = at(4).split(separator: ",").compactMap { Int($0) }; query = at(5).nilIfBlank ?? at(0)
    }

    /// Whom a row of the genre's page is about: some are known for other things in other genres.
    public static func inRow(_ key: String, of genre: String) -> GenrePerson? {
        guard key.hasPrefix(row) else { return nil }
        return (GenreBook.people[genre] ?? []).lazy.map(GenrePerson.init).first { $0.name == key.dropFirst(row.count) }
    }

    private static func same(_ genre: Int) -> [Int] { [genre, Genres.movieToTv[genre]].compactMap { $0 } + Genres.movieToTv.filter { $0.value == genre }.keys }

    /// spotlight-section.tsx `spotlightCredits`: what they did in the genre, the best first, each
    /// title a little up or down so that the best known isn't always at the front.
    func best(cast: [PersonCredit], crew: [PersonCredit], genre: Int) -> [BrowseTitle] {
        let jobs: Set<String> = craft == .director ? ["Director"] : ["Writer", "Screenplay", "Story", "Teleplay"]
        let pool = craft == .actor ? cast.filter { presents || !Self.passing($0) } : crew.filter { jobs.contains($0.job ?? "") }
        let counts = Set(([genre] + related).flatMap(Self.same))
        func weight(_ t: BrowseTitle) -> Double { t.score * log2(2 + Double(t.votes)) * (0.7 + Double(Chance.hash("\(name):\(t.number)")) / 4_294_967_295 * 0.6) }
        return pool.filter { c in (presents || !c.isShow || (c.episodes ?? 0) >= 2) && c.title.genreIds.contains(where: counts.contains) }
            .map(\.title).once(\.number).stableSorted { weight($0) > weight($1) }
    }

    /// As themselves, unnamed or from old footage.
    private static func passing(_ c: PersonCredit) -> Bool {
        let part = (c.character ?? "").lowercased().trimmed
        return ["(uncredited)", "archive footage", "archival footage"].contains(where: part.contains) || ["self", "himself", "herself", "themselves"].contains(part)
            || ["self ", "himself ", "herself "].contains(where: part.hasPrefix)
    }
}
