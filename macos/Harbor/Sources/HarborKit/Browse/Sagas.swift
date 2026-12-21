import Foundation

/// A film collection of TMDB's, as a card.
public struct Saga: Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public var backdrop: String?
    /// How many films it has, where that is known.
    public var count: Int?

    public init(id: Int, name: String, backdrop: String? = nil, count: Int? = nil) { self.id = id; self.name = name; self.backdrop = backdrop; self.count = count }
}

/// What the page of TMDB's collections shows (collections.tsx).
public enum SagaView: Hashable, Sendable {
    case all
    /// One of `collectionCategories`.
    case category(String)
    /// Two letters or more; fewer is `all`.
    case search(String)
}

/// The film collections TMDB knows, more at a time as the page is scrolled. Make another for
/// another category or query, and cancel the task that waits for this one: a search asks nothing
/// until the typing has paused.
public actor SagaFeed {
    public struct Shown: Hashable, Sendable {
        /// Harbor's own choice, first on the page; none in a search.
        public var picked: [Saga] = []
        public var found: [Saga] = []
        public var loading = false
        public var done = false
        /// The last pull didn't come; `more()` asks for it again.
        public var failure: BrowseFailure?
    }

    public private(set) var shown: Shown
    private let browsing: Browsing
    private let query: String
    private let category: String?
    private let search: Bool
    private var page = 0
    private var seen = Set<Int>()

    private static let feed = "collection"
    private static let pagesAPull = 4
    private static let enough = 6

    init(_ browsing: Browsing, _ view: SagaView) {
        self.browsing = browsing
        var typed: String?, category: String?
        switch view {
        case .all: break
        case .category(let c): category = c
        case .search(let q): typed = q.trimmed.utf16.count >= 2 ? q.trimmed : nil
        }
        query = typed ?? Self.feed
        search = typed != nil
        self.category = category
        var shown = Shown()
        shown.done = browsing.viewer.isKid
        if typed == nil, !shown.done {
            shown.picked = collectionsCatalog.filter { c in category.map(c.cats.contains) ?? true }.map { Saga(id: $0.id, name: $0.name) }
        }
        self.shown = shown
    }

    /// The next ones. One call at a time does the work.
    @discardableResult
    public func more() async -> Shown {
        guard !shown.loading, !shown.done else { return shown }
        shown.loading = true
        defer { shown.loading = false }
        do {
            if search, page == 0 { try await browsing.sleep(350) }
            if let category { try await pull(category) } else { _ = try await next { add($0) } }
            shown.failure = nil
        } catch is CancellationError {
        } catch { shown.failure = .of(error) }
        var now = shown
        now.loading = false
        return now
    }

    /// One page of the search, given to `take`; false at the end.
    private func next(_ take: ([Saga]) async throws -> Void) async throws -> Bool {
        let o = try await browsing.tmdb.get("search/collection", ["query": query, "page": String(page + 1)])
        try Task.checkCancellation()
        let hits = (o.array("results") ?? []).compactMap { e -> Saga? in
            guard let r = e.object, let id = r.int("id"), let name = r.content("name") else { return nil }
            return Saga(id: id, name: Self.plain(name), backdrop: Browsing.backdrop(r))
        }
        try await take(hits)
        page += 1
        if hits.isEmpty || page >= min(o.int("total_pages") ?? 0, 500) { shown.done = true }
        return !shown.done
    }

    private func add(_ hits: [Saga]) {
        shown.found += hits.filter { seen.insert($0.id).inserted && (search || !Self.picked.contains($0.name.lowercased())) }
    }

    /// A category is found by looking into each collection: pages are read until there are enough.
    private func pull(_ category: String) async throws {
        var got = 0
        for _ in 0..<Self.pagesAPull where got < Self.enough {
            let again = try await next { hits in
                let fresh = hits.filter { !seen.contains($0.id) }
                let whole = await withTaskGroup(of: (Int, SagaFacts?).self) { group in
                    for (i, h) in fresh.enumerated() { group.addTask { [browsing] in (i, try? await browsing.facts(h.id)) } }
                    var out = [SagaFacts?](repeating: nil, count: fresh.count)
                    for await (i, f) in group { out[i] = f }
                    return out
                }
                try Task.checkCancellation()
                for (h, f) in zip(fresh, whole) {
                    guard let f else { continue }
                    seen.insert(h.id)
                    if Self.picked.contains(h.name.lowercased()) || !f.fits(category) { continue }
                    shown.found.append(Saga(id: h.id, name: h.name, backdrop: f.saga.backdrop ?? h.backdrop, count: f.saga.parts.count))
                    got += 1
                }
            }
            if !again { return }
        }
    }

    private static let picked = Set(collectionsCatalog.map { $0.name.lowercased() })

    /// "Alien Collection" is "Alien" on its card.
    static func plain(_ name: String) -> String {
        let cut = name.replacing(#/(?i)\s*(?:-|:)?\s*(?:the\s+)?collection$/#, with: "").trimmed
        return cut.isEmpty ? name : cut
    }
}

/// A collection with what its films are, for telling its category (use-category-feed.ts).
struct SagaFacts: Sendable {
    var saga: TmdbCollection
    var genres: [Int: Int]

    private static let categoryGenres = ["Action": 28, "Adventure": 12, "Sci-Fi": 878, "Fantasy": 14, "Animation": 16, "Horror": 27, "Comedy": 35, "Crime": 80]

    func fits(_ category: String) -> Bool {
        let total = saga.parts.count
        if total < 2 { return false }
        func n(_ id: Int) -> Int { genres[id] ?? 0 }
        switch category {
        case "Sagas": return total >= 4
        case "Superheroes":
            return n(28) + n(878) + n(14) >= (total + 1) / 2
                && "\(saga.name) \(saga.overview ?? "")".contains(#/(?i)(marvel|dc\b|batman|superman|spider|x-men|avengers|hulk|thor|captain america|justice league|super.?hero)/#)
        default: return Self.categoryGenres[category].map { n($0) >= max(2, Int((Double(total) * 0.4).rounded(.up))) } ?? false
        }
    }
}

extension Browsing {
    /// TMDB's collections. A kid profile has no such page.
    public func sagas(_ view: SagaView = .all) -> SagaFeed { SagaFeed(self, view) }

    /// A collection's films, oldest first, as this viewer may see them. `name` finds the one a
    /// card means when TMDB moved it to another number.
    public func saga(_ id: Int, name: String? = nil) async throws -> TmdbCollection? {
        var found: TmdbCollection?
        do { found = try await facts(id).saga } catch BrowseFailure.refused(404) {}
        if found == nil, let name, let other = try await sagaId(name), other != id { found = try await facts(other).saga }
        guard var c = found else { return nil }
        c.parts = await gate.allowed(c.parts)
        return viewer.isKid && c.parts.isEmpty ? nil : c
    }

    /// The collection a name means: the same name, one that goes on from it, or the first found.
    func sagaId(_ name: String) async throws -> Int? {
        let hits = (try await tmdb.get("search/collection", ["query": name]).array("results") ?? []).compactMap(\.object)
        let want = Self.sagaName(name)
        let hit = hits.first { Self.sagaName($0.content("name") ?? "") == want } ?? hits.first { Self.sameSaga($0.content("name") ?? "", name) } ?? hits.first
        return hit?.int("id")
    }

    func facts(_ id: Int) async throws -> SagaFacts {
        let params = options.translateTitles ? [:] : ["language": "en-US"]
        let o = try await tmdb.get("collection/\(id)", params)
        let parts = try await tmdb.read(o.array("parts") ?? [], path: "collection/\(id)", kind: { _ in "movie" }, params: params, list: "parts")
            .filter { !($0.adult && options.hideAdult) }
        var genres: [Int: Int] = [:]
        for g in parts.flatMap(\.genreIds) { genres[g, default: 0] += 1 }
        return SagaFacts(
            saga: TmdbCollection(
                id: id, name: o.content("name") ?? "", overview: o.content("overview"), poster: o.content("poster_path").map { tmdbImage($0, "w342") },
                backdrop: Self.backdrop(o), parts: parts.stableSorted { ($0.releaseDate ?? "zzz").isBefore($1.releaseDate ?? "zzz") }.map(\.meta)),
            genres: genres)
    }

    static func backdrop(_ o: JSON.Object) -> String? { o.content("backdrop_path").map { tmdbImage($0, "w1280") } }

    static func sagaName(_ s: String) -> String {
        s.lowercased().replacing(#/\b(?:collection|trilogy|saga|series|anthology|the|007)\b/#, with: " ").replacing(#/[^a-z0-9]+/#, with: " ").trimmed
    }

    static func sameSaga(_ a: String, _ b: String) -> Bool {
        let (a, b) = (sagaName(a), sagaName(b))
        if a.isEmpty || b.isEmpty { return false }
        return a == b || a.startsWith(b + " ") || b.startsWith(a + " ")
    }
}
