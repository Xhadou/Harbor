import Foundation

/// What Trakt and Simkl say comes out (trakt/calendar.ts, simkl/calendar.ts, calendar-sources.ts).
/// Only reads. A session is handed in ready to use; the tokens go in headers and nowhere else.
struct TrackerCalendar: Sendable {
    let browsing: Browsing
    let trakt: TrackerSession?
    let simkl: TrackerSession?
    let version: String

    var hasTrakt: Bool { trakt != nil }

    // MARK: Trakt

    private func trakt(_ path: String, signedIn: Bool = true) async throws -> [JSON.Object] {
        var headers = ["Content-Type": "application/json", "trakt-api-version": "2", "trakt-api-key": traktClientId]
        if signedIn {
            guard let trakt else { throw BrowseFailure.refused(401) }
            headers["Authorization"] = "Bearer \(trakt.access)"
        }
        let r = try await browsing.http.send(HTTPRequest("GET", "https://api.trakt.tv\(path)", headers: headers))
        guard r.ok, let list = r.json?.array else { throw BrowseFailure.refused(r.status) }
        return list.compactMap(\.object)
    }

    /// The watchlist, to go with the library; none without a sign-in, or when it can't be had.
    func traktWatchlist() async -> [ReleaseCalendar.Saved] {
        guard hasTrakt else { return [] }
        return ((try? await trakt("/sync/watchlist?sort_by=added&sort_how=desc")) ?? []).compactMap { r in
            let movie = r.content("type") == "movie"
            guard movie || r.content("type") == "show", let t = r.object(movie ? "movie" : "show"), let id = Self.id(t.object("ids"), movie: movie) else { return nil }
            return ReleaseCalendar.Saved(id: id, movie: movie, name: t.content("title") ?? "", mtime: r.content("listed_at").flatMap(ISODate.instantMs) ?? 0, temp: false)
        }
    }

    private static func id(_ ids: JSON.Object?, movie: Bool) -> String? {
        ids?.content("imdb") ?? ids?.int("tmdb").map { "tmdb:\(movie ? "movie" : "tv"):\($0)" }
    }

    /// The viewer's own shows and films. Trakt looks ahead only, and no further than half a year.
    func traktCalendar(_ year: Int, _ month: Int) async throws -> [Release] {
        guard hasTrakt else { throw BrowseFailure.refused(401) }
        let clock = browsing.clock, now = clock.wall()
        let ahead = (year - now.year) * 12 + month - now.month
        guard (0...6).contains(ahead) else { return [] }
        let span = "\(clock.utcDate())/\((ahead + 1) * 31)", prefix = "\(pad(year, 4))-\(pad(month, 2))-"
        let found = try await ReleaseCalendar.gathered([
            { try await self.trakt("/calendars/my/shows/\(span)").compactMap { r -> Release? in
                guard let when = clock.release(r.content("first_aired")), when.date.startsWith(prefix), let e = r.object("episode"), let s = e.int("season"), let n = e.int("number"), let show = r.object("show") else { return nil }
                return Self.release(show, movie: false, when).map { var x = $0; x.episode = SeasonEpisode(season: s, episode: n); x.episodeTitle = e.content("title"); return x }
            } },
            { try await self.trakt("/calendars/my/movies/\(span)").compactMap { r in
                guard let when = clock.release(r.content("released")), when.date.startsWith(prefix), let film = r.object("movie") else { return nil }
                return Self.release(film, movie: true, when)
            } },
        ] as [@Sendable () async throws -> [Release]])
        return await dressed(found)
    }

    func anticipated(_ prefix: String) async throws -> [Release] {
        func list(_ kind: String, _ date: String) -> @Sendable () async throws -> [Release] {
            { try await self.trakt("/\(kind)s/anticipated?extended=full&limit=100", signedIn: false).compactMap { r in
                guard let t = r.object(kind), let d = t.content(date)?.take(10), d.startsWith(prefix) else { return nil }
                return Self.release(t, movie: kind == "movie", (d, nil)).map { var x = $0; x.premiere = kind == "show"; x.title.description = t.content("overview"); return x }
            } }
        }
        return await dressed(try await ReleaseCalendar.gathered([list("show", "first_aired"), list("movie", "released")]), anime: false)
    }

    private static func release(_ t: JSON.Object, movie: Bool, _ when: (date: String, at: Int?)) -> Release? {
        guard let id = id(t.object("ids"), movie: movie), let name = t.content("title") else { return nil }
        return Release(title: Meta(id: id, type: movie ? "movie" : "series", name: name, releaseInfo: t.content("year"), imdbId: id.startsWith("tt") ? id : nil), date: when.date, at: when.at, isAnime: false)
    }

    /// With the pictures and the words Cinemeta has: Trakt gives none.
    private func dressed(_ list: [Release], anime: Bool = true) async -> [Release] {
        let ids = Array(Set(list.map(\.title).filter { $0.id.startsWith("tt") }))
        let gate = RequestGate(6), cinemeta = browsing.cinemeta
        let found = await withTaskGroup(of: (String, JSON.Object?).self) { group in
            for t in ids { group.addTask { (t.id, try? await gate.run { try await cinemeta.whole(t.type, t.id) }) } }
            return await group.reduce(into: [String: JSON.Object]()) { if let o = $1.1 { $0[$1.0] = o } }
        }
        return list.map { r in
            guard let o = found[r.title.id] else { return r }
            var r = r
            r.title.poster = o.content("poster"); r.title.background = o.content("background"); r.title.imdbRating = o.content("imdbRating")
            r.title.description = o.content("description") ?? r.title.description
            if anime { r.isAnime = ReleaseCalendar.animated(o) }
            if r.title.poster == nil, let e = r.episode {
                r.title.poster = (o.array("videos") ?? []).first { $0["season"].looseInt == e.season && ($0["episode"].looseInt ?? $0["number"].looseInt) == e.episode }?["thumbnail"]?.content
            }
            return r
        }
    }

    // MARK: Simkl

    private var app: String { "client_id=\(simklClientId)&app-name=harbor&app-version=\(version.queryEncoded)" }

    /// What is being watched and planned, for its dates to be looked up.
    func simklLists() async throws -> [ReleaseCalendar.Saved] {
        guard let simkl else { throw BrowseFailure.refused(401) }
        let headers = ["simkl-api-key": simklClientId, "User-Agent": "Harbor/\(version)", "Authorization": "Bearer \(simkl.access)"]
        func list(_ status: String) -> @Sendable () async throws -> [ReleaseCalendar.Saved] {
            {
                let r = try await browsing.http.send(HTTPRequest("GET", "https://api.simkl.com/sync/all-items/all/\(status)?extended=full&\(app)", headers: headers))
                guard r.ok, let j = r.json else { throw BrowseFailure.refused(r.status) }
                // An empty list comes as `null`.
                return [("movies", "movie"), ("shows", "show"), ("anime", "show")].flatMap { list, kind in
                    (j[list]?.array ?? []).compactMap { e in
                        guard let t = e[kind]?.object, let ids = t.object("ids"), let id = Self.id(ids, movie: kind == "movie") ?? ids.int("mal").map({ "mal:\($0)" }) else { return nil }
                        return ReleaseCalendar.Saved(id: id, movie: kind == "movie", name: t.content("title") ?? "", mtime: 0, temp: false)
                    }
                }
            }
        }
        return try await ReleaseCalendar.gathered([list("plantowatch"), list("watching")])
    }

    /// Simkl's month of premieres, open to all.
    func premieres(_ year: Int, _ month: Int) async throws -> [Release] {
        func list(_ name: String, movie: Bool, anime: Bool) -> @Sendable () async throws -> [Release] {
            {
                let r = try await browsing.http.send(HTTPRequest("GET", "https://data.simkl.in/calendar/v2/\(year)/\(month)/\(name).json?\(app)", headers: ["User-Agent": "harbor/\(version)"]))
                guard r.ok, let o = r.json?.object, let shows = o.object("metadata") else { throw BrowseFailure.refused(r.status) }
                return (o.array("calendar") ?? []).compactMap { e in
                    guard let e = e.object, let n = e.int("simkl_id"), let t = shows.object(String(n)), let name = t.content("title"), let d = e.content("date")?.take(10), ISODate.dateMs(d) != nil else { return nil }
                    let ids = t.object("ids"), number = e.object("episode"), rating = t.object("ratings")?.object("simkl")?.double("rating") ?? 0
                    var m = Meta(id: Self.id(ids, movie: movie) ?? "simkl:\(n)", type: movie ? "movie" : "series", name: name, imdbRating: rating > 0 ? Num.oneDecimal(rating) : nil, imdbId: ids?.content("imdb"))
                    m.poster = t.content("poster").map { "https://wsrv.nl/?url=https://simkl.in/posters/\($0)_m.webp&q=90" }
                    var x = Release(title: m, date: d, isAnime: anime)
                    if !movie, let s = number?.int("season"), let n = number?.int("episode") { x.episode = SeasonEpisode(season: s, episode: n) }
                    return x
                }
            }
        }
        return try await ReleaseCalendar.gathered([list("tv", movie: false, anime: false), list("anime", movie: false, anime: true), list("movie_release", movie: true, anime: false)])
    }
}
