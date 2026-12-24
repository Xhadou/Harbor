import Foundation

/// A genre as the search page opens it (empty-state.tsx): films and shows together, one kind of them, or
/// what one streaming service has. Without a TMDB key it is Cinemeta's lists.
public actor GenreMix {
    public enum Part: Hashable, Sendable { case all, films, shows, service(String) }

    public struct Shown: Hashable, Sendable {
        public var items: [Meta] = []
        public var done = false
        public var failure: BrowseFailure?
    }

    private static let mostPages = 25
    private let browsing: Browsing
    private let genre: String
    private let service: StreamingService?
    private let film: Int?, show: Int?
    private var filmsDone: Bool, showsDone: Bool
    private var page = 0
    private var shown = Shown()
    private var seen = Set<String>()

    init(_ browsing: Browsing, _ genre: String, _ part: Part) {
        self.browsing = browsing; self.genre = genre
        service = if case .service(let key) = part { StreamingService.all.first { $0.key == key } } else { nil }
        let key = browsing.tmdb.hasKey, film = Genres.movieId(genre), show = Genres.tvId(genre)
        self.film = film; self.show = show
        filmsDone = part == .shows || (key && film == nil)
        showsDone = part == .films || (key && show == nil)
    }

    /// Everything so far with another page of each, a film and a show in turn. A page that fails is asked again the next time.
    public func more() async -> Shown {
        guard !shown.done else { return shown }
        let n = page + 1
        async let f = filmsDone ? nil : ask("movie", film, n), s = showsDone ? nil : ask("tv", show, n)
        let (films, shows) = await (f, s)
        shown.failure = nil
        for r in [films, shows] { if case .failure(let e)? = r { shown.failure = .of(e) } }
        guard shown.failure == nil else { return shown }
        page = n
        let a = (try? films?.get()) ?? [], b = (try? shows?.get()) ?? []
        for i in 0..<max(a.count, b.count) {
            for m in [i < a.count ? a[i] : nil, i < b.count ? b[i] : nil].compactMap({ $0 }) where m.poster != nil && seen.insert(m.id).inserted { shown.items.append(m) }
        }
        if a.isEmpty { filmsDone = true }
        if b.isEmpty { showsDone = true }
        shown.done = filmsDone && showsDone || page >= Self.mostPages
        return shown
    }

    private func ask(_ kind: String, _ id: Int?, _ n: Int) async -> Result<[Meta], Error>? {
        do {
            guard browsing.tmdb.hasKey else { return .success(browsing.shown(try await browsing.cinemeta.top(kind == "movie" ? "movie" : "series", genre: genre, skip: (n - 1) * 100))) }
            var p = ["with_genres": String(id ?? 0), "sort_by": "popularity.desc", "vote_count.gte": kind == "movie" ? "200" : "100"]
            if let service {
                p["with_watch_providers"] = service.ids
                p["watch_region"] = browsing.options.region.isEmpty ? "US" : browsing.options.region
                p["with_watch_monetization_types"] = "flatrate|free|ads"
            }
            return .success(try await browsing.tmdb.discover(kind, p, page: n).cards)
        } catch { return .failure(error) }
    }
}

extension Browsing {
    public func mix(_ genre: String, _ part: GenreMix.Part) -> GenreMix { GenreMix(self, genre, part) }
}
