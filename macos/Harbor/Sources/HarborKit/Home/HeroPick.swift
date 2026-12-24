import Foundation

// What fills Home's big picture, and what is said there of a title (views/home.tsx `heroSlides`,
// home-rows.ts `heroRows`, lib/hero-facts.ts, components/hero.tsx).

/// The first title of each list that `may` stand there, then each list's next, until there are enough.
public func heroTurns<T>(_ lists: [[T]], most: Int = 4, id: (T) -> String, may: (T) -> Bool = { _ in true }) -> [T] {
    var seen = Set<String>(), left = lists.map { $0[...] }, out: [T] = []
    while out.count < most, left.contains(where: { !$0.isEmpty }) {
        for i in left.indices where out.count < most {
            while let t = left[i].popFirst() {
                if may(t), seen.insert(id(t)).inserted { out.append(t); break }
            }
        }
    }
    return out
}

/// When, how long and what kind, in that order. Scores are not of this kind and stand beside the line.
public func heroFacts(when: String?, length: String?, genres: [String]) -> [String] {
    let kinds = genres.compactMap(\.trimmed.nilIfBlank).prefix(2).joined(separator: ", ")
    return [when?.trimmed, length?.trimmed, kinds].compactMap { $0?.nilIfBlank }
}

/// A list of what is watched most, and a title's place in it.
public struct HeroPlace: Hashable, Sendable, Identifiable {
    public enum List: String, CaseIterable, Sendable { case tmdb = "TMDB", trakt = "Trakt", simkl = "Simkl", cinemeta = "Cinemeta" }
    public var list: List
    public var number: Int
    public var id: List { list }
}

/// Today's lists, best first, by the ids each gives its titles.
public struct HeroPlaces: Sendable {
    var films: [HeroPlace.List: [String]] = [:]
    var shows: [HeroPlace.List: [String]] = [:]

    /// Where a title stands, known by any of `ids`.
    public func of(_ ids: Set<String>, movie: Bool) -> [HeroPlace] {
        HeroPlace.List.allCases.compactMap { l in
            (movie ? films : shows)[l]?.firstIndex(where: ids.contains).map { HeroPlace(list: l, number: $0 + 1) }
        }
    }

    /// The place that is said over the title: the chosen source's own, else the first list that has it.
    /// Past the twentieth it says nothing.
    public static func first(_ places: [HeroPlace], feed: HeroFeed) -> HeroPlace? {
        let own: HeroPlace.List = feed == .trakt ? .trakt : feed == .simkl ? .simkl : .tmdb
        return ([places.first { $0.list == own }].compactMap { $0 } + places).first { $0.number <= 20 }
    }
}

extension Browsing {
    /// The lists a feed's titles are taken from by turns; empty where they can't be had, which leaves Home's own rows.
    public func heroLists(_ feed: HeroFeed, profile: String, trackers: Trackers, outside: HTTPClient) async -> [[Meta]] {
        switch feed {
        case .classic: return []
        case .trending:
            guard tmdb.hasKey else {
                let asked: [(type: String, genre: String?)] = [("movie", nil), ("series", nil), ("movie", "Drama"), ("movie", "Comedy")]
                return await inOrder(asked) { [self] a in shown((try? await cinemeta.top(a.type, genre: a.genre)) ?? []) }
            }
            return await inOrder(Array(0..<4)) { [self] i in
                let found = switch i {
                case 0: try? await tmdb.trending("movie")
                case 1: try? await tmdb.trending("tv")
                case 2: try? await tmdb.movies("now_playing")
                default: try? await tmdb.shows("on_the_air")
                }
                return (found ?? []).filter { t in
                    !t.adult && t.meta.background != nil && (options.homeLanguages.isEmpty || t.language.map(options.homeLanguages.contains) != false)
                }.map(\.meta)
            }
        case .trakt, .simkl:
            let l = await tracked(feed == .trakt ? .trakt : .simkl, profile: profile, trackers: trackers, outside: outside)
            return [l.films, l.shows]
        }
    }

    private func inOrder<A: Sendable>(_ asked: [A], _ ask: @escaping @Sendable (A) async -> [Meta]) async -> [[Meta]] {
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, a) in asked.enumerated() { group.addTask { (i, await ask(a)) } }
            var out = [[Meta]](repeating: [], count: asked.count)
            for await (i, l) in group { out[i] = l }
            return out
        }
    }

    private func tracked(_ list: HeroPlace.List, profile: String, trackers: Trackers, outside: HTTPClient) async -> (films: [Meta], shows: [Meta]) {
        if list == .trakt {
            async let films = try? trackers.ask(profile, .trakt, "GET", "/movies/trending?extended=full&limit=20")
            async let shows = try? trackers.ask(profile, .trakt, "GET", "/shows/trending?extended=full&limit=20")
            return await (Self.trakt(films ?? nil, "movie"), Self.trakt(shows ?? nil, "show"))
        }
        let app = "client_id=\(simklClientId)&app-name=harbor&app-version=1"
        guard let r = try? await outside.send(HTTPRequest("GET", "https://data.simkl.in/discover/trending/today_100.json?\(app)", headers: ["User-Agent": "Harbor"])),
              r.ok, let o = r.json?.object else { return ([], []) }
        return (Self.simkl(o.array("movies"), "movie"), Self.simkl(o.array("tv"), "series"))
    }

    /// Today's lists of what is watched most, from every source that answers.
    public func heroPlaces(profile: String, trackers: Trackers, outside: HTTPClient) async -> HeroPlaces {
        async let filmsDay = tmdb.hasKey ? try? tmdb.trending("movie", today: true) : nil
        async let showsDay = tmdb.hasKey ? try? tmdb.trending("tv", today: true) : nil
        async let trakt = tracked(.trakt, profile: profile, trackers: trackers, outside: outside)
        async let simkl = tracked(.simkl, profile: profile, trackers: trackers, outside: outside)
        async let topFilms = try? cinemeta.top("movie"), topShows = try? cinemeta.top("series")
        let (f, s, t, k) = await (filmsDay, showsDay, trakt, simkl)
        return await HeroPlaces(films: [.tmdb: (f ?? []).map(\.meta.id), .trakt: t.films.map(\.id), .simkl: k.films.map(\.id), .cinemeta: (topFilms ?? []).map(\.id)],
                                shows: [.tmdb: (s ?? []).map(\.meta.id), .trakt: t.shows.map(\.id), .simkl: k.shows.map(\.id), .cinemeta: (topShows ?? []).map(\.id)])
    }
}

/// The big picture under the pointer (hero-carousel.tsx): dragged past its first or last title it
/// follows less and less; let go, it goes on when it was taken far enough or thrown.
public enum HeroDrag {
    static let budge = 6.0, snap = 0.18, flick = 450.0

    public static func isDrag(_ x: Double) -> Bool { abs(x) > budge }

    public static func place(_ x: Double, width: Double, first: Bool, last: Bool) -> Double {
        (first && x > 0) || (last && x < 0) ? (x < 0 ? -1 : 1) * band(abs(x), width) : x
    }

    /// -1 for the one before, 1 for the next, 0 to stay. `speed` is in points a second.
    public static func lands(_ x: Double, speed: Double, width: Double, first: Bool, last: Bool) -> Int {
        if !last, x < -width * snap || speed < -flick { return 1 }
        if !first, x > width * snap || speed > flick { return -1 }
        return 0
    }

    static func band(_ x: Double, _ width: Double, _ c: Double = 0.55) -> Double { (1 - 1 / (x / width / c + 1)) * width * c }
}
