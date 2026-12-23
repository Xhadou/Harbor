import Foundation

/// Titles one by one, each to be opened, saved, put off or refused (views/queue.tsx, feed/pool.ts).
public struct QueueItem: Hashable, Sendable, Identifiable {
    public var meta: Meta
    /// Why it is there: "Hidden Gem", "From the 90s", "Drama".
    public var tag: String
    var lane: String
    public var id: String { meta.id }
}

/// What a profile put off for two weeks or never wants to see again (feed/skipped.ts).
public struct QueueChoices: Sendable {
    private static let rest = 14 * dayLength
    private let store: Store
    private let clock: BrowseClock
    private let skipped: String
    private let refused: String

    public init(_ store: Store, profile: String, clock: BrowseClock = BrowseClock()) {
        self.store = store; self.clock = clock
        skipped = "harbor.feed.skipped.\(profile)"
        refused = "harbor.feed.blocked.\(profile)"
    }

    private var until: JSON.Object { store.string(skipped).flatMap { (try? JSON(parsing: $0))?.object } ?? JSON.Object() }
    private var blocked: [String] { store.string(refused).flatMap { (try? JSON(parsing: $0))?.array?.compactMap(\.text) } ?? [] }

    public func skip(_ id: String) {
        let now = clock.now()
        var o = until.reduce(into: JSON.Object()) { if ($1.value.looseInt ?? 0) > now { $0[$1.key] = $1.value } }
        o[id.lowercased()] = JSON(now + Self.rest)
        store.set(JSON.object(o).serialized, for: skipped)
    }

    public func refuse(_ id: String) {
        guard !blocked.contains(id.lowercased()) else { return }
        store.set(JSON.array((blocked + [id.lowercased()]).map(JSON.string)).serialized, for: refused)
    }

    public func left(_ items: [QueueItem]) -> [QueueItem] {
        let now = clock.now(), no = Set(blocked), later = until
        return items.filter { !no.contains($0.id.lowercased()) && (later[$0.id.lowercased()]?.looseInt ?? 0) <= now }
    }
}

extension Browsing {
    private static let decades = [("70s", 1970), ("80s", 1980), ("90s", 1990), ("2000s", 2000), ("2010s", 2010)]
    private static let cinemas = [
        ("fr", "French Cinema"), ("ja", "Japanese Cinema"), ("ko", "Korean Cinema"), ("es", "Spanish-Language"), ("it", "Italian Cinema"), ("de", "German Cinema"), ("sv", "Swedish Cinema"),
        ("da", "Danish Cinema"), ("zh", "Chinese Cinema"), ("hi", "Indian Cinema"), ("pt", "Portuguese-Language"), ("ru", "Russian Cinema"),
    ]
    public static let queueTags = ["Trending", "Top Rated", "Hidden Gem", "Acclaimed", "Cult Classic", "Series"] + cinemas.map(\.1) + decades.map { "From the \($0.0)" }

    private static func best(_ score: String, _ votes: String, _ more: [String: String]) -> [String: String] {
        ["vote_average.gte": score, "vote_count.gte": votes, "with_runtime.gte": "70", "sort_by": "vote_average.desc"].merging(more) { $1 }
    }

    /// The day's queue: a little of everything, mixed. Later pages carry it on.
    public func queue(page: Int = 1) async -> [QueueItem] {
        guard !viewer.isKid else { return [] }
        typealias Lane = (tag: String, lane: String, ask: @Sendable () async throws -> [Meta])
        var lanes: [Lane] = []
        let seed = clock.dailySeed + (page > 1 ? page : 0)
        if tmdb.hasKey {
            func list(_ tag: String, _ lane: String, _ ask: @escaping @Sendable () async throws -> [BrowseTitle]) { lanes.append((tag, lane, { try await ask().cards })) }
            func films(_ tag: String, _ lane: String, _ p: [String: String], page: Int = 1) { list(tag, lane) { [tmdb] in try await tmdb.discover("movie", p, page: page) } }
            let first = page == 1
            for p in first ? [1, 2] : [page] { list("Trending", "trending_movies") { [tmdb] in try await tmdb.trending("movie", page: p) } }
            list("Trending", "trending_series") { [tmdb] in try await tmdb.trending("tv", page: page) }
            for p in first ? [1, 2, 3] : [page + 2] { list("Top Rated", "top_rated_movies") { [tmdb] in try await tmdb.movies("top_rated", page: p) } }
            list("Trending", "popular_movies") { [tmdb] in try await tmdb.movies("popular", page: page) }
            for p in first ? [1, 2] : [page + 2] { list("Series", "top_rated_series") { [tmdb] in try await tmdb.shows("top_rated", page: p) } }
            if first {
                for p in [1, 2] { films("Hidden Gem", "hidden_gems", Self.best("7.2", "300", ["vote_count.lte": "3500"]), page: p) }
                films("Acclaimed", "acclaimed", Self.best("8.0", "1000", [:]))
                films("Cult Classic", "cult_classics", Self.best("7.4", "300", ["primary_release_date.lte": "1999-12-31", "vote_count.lte": "5000"]))
                for (code, name) in Chance.pick(Self.cinemas, 2, seed: seed + 2) { films(name, "lang_\(code)", Self.best("6.8", "100", ["with_original_language": code])) }
            }
            for g in Chance.pick(Genres.movie, first ? 4 : 3, seed: seed) { films(g.name, "genre_\(g.name)", Self.best("6.8", "200", ["with_genres": String(g.id)]), page: page) }
            for (name, from) in Chance.pick(Self.decades, first ? 3 : 2, seed: seed + 1) {
                films("From the \(name)", "decade_\(name)", Self.best("7.0", "200", ["primary_release_date.gte": "\(from)-01-01", "primary_release_date.lte": "\(from + 9)-12-31"]), page: page)
            }
        } else if page == 1 {
            lanes.append(("Trending", "movies", { [self] in shown(try await cinemeta.top("movie")) }))
            lanes.append(("Series", "series", { [self] in shown(try await cinemeta.top("series")) }))
            for g in ["Drama", "Comedy", "Action", "Crime", "Sci-Fi", "Thriller"] { lanes.append((g, g, { [self] in shown(try await cinemeta.top("movie", genre: g)) })) }
        }
        let asked = lanes
        let answers = await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, l) in asked.enumerated() { group.addTask { (i, (try? await l.ask()) ?? []) } }
            var out = [[Meta]](repeating: [], count: asked.count)
            for await (i, m) in group { out[i] = m }
            return out
        }
        var seen = Set<String>()
        let all = zip(asked, answers).flatMap { l, metas in metas.filter { $0.poster != nil && seen.insert($0.id).inserted }.map { QueueItem(meta: $0, tag: l.tag, lane: l.lane) } }
        // One of each kind in turn.
        var queues: [String: ArraySlice<QueueItem>] = [:], order: [String] = []
        for i in Chance.pick(all, all.count, seed: seed) { if queues[i.lane] == nil { order.append(i.lane) }; queues[i.lane, default: []].append(i) }
        var out: [QueueItem] = []
        while out.count < all.count { for l in order { if let n = queues[l]?.popFirst() { out.append(n) } } }
        return out
    }

    /// Today's film for Discover (sections.ts `fetchCriticsPickList`, discover.tsx `criticsPick`):
    /// another each day, not one that was seen or is in the big picture.
    public func criticsPick(seen: SeenTitles = SeenTitles(), not shown: Set<String> = []) async -> Meta? { await criticsPicks(seen: seen, not: shown).first }

    /// The day's, and those that take its place once it was watched.
    public func criticsPicks(seen: SeenTitles = SeenTitles(), not shown: Set<String> = []) async -> [Meta] {
        guard tmdb.hasKey, !viewer.isKid else { return [] }
        let day = clock.dayOfYear
        let asks: [[String: String]] = [
            ["vote_average.gte": "8.0", "vote_count.gte": "5000", "sort_by": "vote_average.desc"],
            ["vote_average.gte": "7.6", "vote_count.gte": "1500", "primary_release_date.gte": "2018-01-01", "sort_by": "vote_average.desc"],
            ["vote_average.gte": "7.5", "vote_count.gte": "1200", "sort_by": "vote_count.desc"],
            ["vote_average.gte": "7.5", "vote_count.gte": "800", "primary_release_date.lte": "1999-12-31", "sort_by": "vote_average.desc"],
        ]
        let lists = await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, p) in asks.enumerated() { group.addTask { [tmdb] in (i, ((try? await tmdb.discover("movie", p, page: (day + i) % 5 + 1)) ?? []).cards) } }
            var out = [[Meta]](repeating: [], count: asks.count)
            for await (i, m) in group { out[i] = m }
            return out
        }
        var had = Set<String>(), all: [Meta] = []
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for l in lists where i < l.count && had.insert(l[i].id).inserted && !seen.has(l[i]) && !shown.contains(l[i].id) { all.append(l[i]) }
        }
        let whole = all.filter { $0.background != nil && $0.description?.nilIfBlank != nil }
        return whole.isEmpty ? all : Array(whole[(day % whole.count)...] + whole[..<(day % whole.count)])
    }
}

/// What is said of a film, by TMDB's reviewers, and who made it (tmdb-critic.ts, tmdb-images).
public struct CriticFacts: Hashable, Sendable {
    public struct Review: Hashable, Sendable {
        public var author: String
        /// Of ten.
        public var rating: Double?
        public var text: String
        public var url: String?

        /// critics-pick/utils.ts `excerptReview`: to the end of a sentence, where there is one.
        public var excerpt: String {
            guard text.count > 320 else { return text }
            let head = text.prefix(320)
            if let dot = head.range(of: ". ", options: .backwards), head.distance(from: head.startIndex, to: dot.lowerBound) > 160 { return String(head[..<dot.lowerBound]) + "." }
            return (head.lastIndex(of: " ").map { String(head[..<$0]) } ?? String(head)) + "…"
        }
    }
    public struct Person: Hashable, Sendable { public var id: Int; public var name: String; public var photo: String?; public var part: String? }

    public var tagline: String?
    public var overview: String?
    public var reviews: [Review]
    public var cast: [Person]
    public var director: Person?
    /// Everyone a review may name: the cast, and those behind the film whose work reviews speak of.
    public var people: [Person] = []
    public var stills: [String]

    init(_ o: JSON.Object) {
        func person(_ p: JSON.Object, _ part: String) -> Person? {
            guard let id = p.int("id"), let name = p.content("name") else { return nil }
            return Person(id: id, name: name, photo: p.content("profile_path").map { tmdbImage($0, "w185") }, part: p.content(part))
        }
        tagline = o.content("tagline")?.nilIfBlank?.trimmed
        overview = o.content("overview")?.nilIfBlank?.trimmed
        var authors = Set<String>()
        reviews = Array((o["reviews"]?["results"]?.array ?? []).compactMap { e -> Review? in
            guard let r = e.object, let text = r.content("content")?.trimmed, text.count >= 120 else { return nil }
            let author = r.object("author_details")?.content("username") ?? r.content("author") ?? "Anonymous"
            guard authors.insert(author.lowercased()).inserted else { return nil }
            return Review(author: author, rating: r.object("author_details")?.double("rating"), text: text, url: r.content("url"))
        }.prefix(6)).stableSorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
        cast = (o["credits"]?["cast"]?.array ?? []).prefix(20).compactMap { $0.object.flatMap { person($0, "character") } }
        director = (o["credits"]?["crew"]?.array ?? []).lazy.compactMap(\.object).first { $0.content("job") == "Director" }.flatMap { person($0, "job") }
        let known: Set = ["Director", "Producer", "Executive Producer", "Screenplay", "Writer", "Story", "Original Music Composer", "Director of Photography"]
        var had = Set<Int>()
        people = (cast + (o["credits"]?["crew"]?.array ?? []).compactMap(\.object).filter { known.contains($0.content("job") ?? "") }.compactMap { person($0, "job") }).filter { had.insert($0.id).inserted }
        stills = (o["images"]?["backdrops"]?.array ?? []).compactMap { $0["file_path"]?.content.map { tmdbImage($0, "w780") } }
    }
}

extension Browsing {
    public func criticFacts(_ m: Meta) async -> CriticFacts? {
        guard m.id.hasPrefix("tmdb:movie:"), !viewer.isKid else { return nil }
        let id = m.id.dropFirst("tmdb:movie:".count)
        return (try? await tmdb.get("movie/\(id)", ["append_to_response": "credits,reviews,images", "include_image_language": "null"])).map(CriticFacts.init)
    }
}
