import Foundation

// What Trakt and Simkl have for Home (trakt/home-rails.ts, simkl/home-rails.ts), the titles they have as saved
// (watchlist-sync.tsx), and putting one on or off their lists along with Harbor's own (watchlist.ts).

/// A title as a tracker names it.
public struct ListedTitle: Hashable, Sendable {
    public var name: String
    public var isMovie: Bool
    public var year: Int?
    public var imdb: String?
    public var tmdb: Int?
    public var mal: Int?
    public var kitsu: Int?
    public var poster: String?
    /// When it was put there.
    public var date: Int?

    public init(name: String, isMovie: Bool, year: Int? = nil, imdb: String? = nil, tmdb: Int? = nil, mal: Int? = nil, kitsu: Int? = nil, poster: String? = nil, date: Int? = nil) {
        self.name = name; self.isMovie = isMovie; self.year = year; self.imdb = imdb; self.tmdb = tmdb; self.mal = mal; self.kitsu = kitsu; self.poster = poster; self.date = date
    }

    /// Trakt's own shape: its name, year and numbers.
    init?(trakt o: JSON.Object?, isMovie: Bool, date: String? = nil) {
        guard let o, let name = o.content("title") else { return nil }
        let ids = o.object("ids")
        self.init(name: name, isMovie: isMovie, year: o.int("year"), imdb: Self.imdb(ids?.content("imdb")), tmdb: ids?.int("tmdb"), date: date.flatMap(ISODate.instantMs))
    }

    static func imdb(_ s: String?) -> String? { s.flatMap { $0.wholeMatch(of: /tt\d+/) != nil ? $0 : nil } }

    var tmdbId: String? { tmdb.map { "tmdb:\(isMovie ? "movie" : "tv"):\($0)" } }
    /// Every id it is known by here.
    public var ids: [String] { [imdb, tmdbId, mal.map { "mal:\($0)" }, kitsu.map { "kitsu:\($0)" }].compactMap { $0 } }
    public var id: String? { ids.first }
    public var isAnime: Bool { mal != nil || kitsu != nil }

    /// As it stands, without asking anyone; nil when nothing could be opened with it.
    public var meta: Meta? {
        guard let id else { return nil }
        return Meta(id: id, type: isMovie ? "movie" : "series", name: name, poster: poster ?? imdb.map { "https://images.metahub.space/poster/small/\($0)/img" }, releaseInfo: year.map(String.init), imdbId: imdb)
    }

    /// As My Library sorts and groups it.
    public var saved: LibraryEntry? {
        guard let meta else { return nil }
        var e = LibraryEntry(LibItem(id: meta.id, name: name, type: meta.type, poster: meta.poster), ids: ids, date: date, watched: false, point: nil)
        e.year = year
        return e
    }

    static func once(_ all: [ListedTitle]) -> [ListedTitle] {
        var seen = Set<String>()
        return all.filter { t in t.id.map { seen.insert($0).inserted } ?? false }
    }
}

extension LibraryEntry {
    /// The profile's own with what a tracker has beside it, the newest first; a title in both is the profile's.
    public static func beside(_ own: [LibraryEntry], _ others: [LibraryEntry]) -> [LibraryEntry] {
        var known = Set(own.flatMap(\.ids))
        let more = others.filter { e in
            guard known.isDisjoint(with: e.ids) else { return false }
            known.formUnion(e.ids)
            return true
        }
        return more.isEmpty ? own : (own + more).stableSorted { $0.date ?? 0 > $1.date ?? 0 }
    }
}

/// A row for Home. Its name is in English.
public struct TrackerShelf: Hashable, Sendable {
    public var key: String
    public var name: String
    public var isMovies: Bool
    public var items: [Meta]
}

/// Which of Simkl's rows Settings ask for.
public struct SimklShelves: Hashable, Sendable {
    public var on, upNext, trending: Bool
    public var moviesPlanned, showsWatching, showsPlanned, animeWatching, animePlanned: Bool

    public static let fields: Set<String> = ["simklHomeRailsEnabled", "simklUpNextRailEnabled", "simklTrendingRailEnabled", "simklGranularFilters"]

    public init(settings: JSON.Object?) {
        func flag(_ k: String) -> Bool { settings?.bool(k) ?? false }
        on = flag("simklHomeRailsEnabled"); upNext = flag("simklUpNextRailEnabled"); trending = flag("simklTrendingRailEnabled")
        let lists = settings?.object("simklGranularFilters")
        func wants(_ kind: String, _ list: String) -> Bool { lists?.object(kind)?.bool(list) ?? true }
        moviesPlanned = wants("movies", "plantowatch")
        showsWatching = wants("shows", "watching"); showsPlanned = wants("shows", "plantowatch")
        animeWatching = wants("anime", "watching"); animePlanned = wants("anime", "plantowatch")
    }
}

/// Simkl's day, open to all: what is trending, and what airs in the month ahead. Kept a while, as neither changes by the minute.
public actor SimklToday {
    private let trackers: Trackers
    private let now: @Sendable () -> Int
    private var kept: [String: (at: Int, page: JSON)] = [:]

    public init(_ trackers: Trackers, now: @escaping @Sendable () -> Int = nowMs) { self.trackers = trackers; self.now = now }

    public func clear() { kept = [:] }

    private func page(_ path: String, minutes: Int) async -> JSON? {
        if let k = kept[path], now() - k.at < minutes * 60_000 { return k.page }
        guard let p = await trackers.simklOpen(path) else { return kept[path]?.page }
        kept[path] = (now(), p)
        return p
    }

    func trending() async -> [ListedTitle] { Self.trending(await page("/discover/trending/today_100.json", minutes: 60)) }

    func airing() async -> [JSON] { [await page("/calendar/v2/tv.json", minutes: 30), await page("/calendar/v2/anime.json", minutes: 30)].compactMap { $0 } }

    /// A show, a film and an anime in turn.
    static func trending(_ page: JSON?) -> [ListedTitle] {
        let lists = ["tv", "movies", "anime"].map { k in (k, page?[k].array ?? []) }
        return (0..<(lists.map(\.1.count).max() ?? 0)).flatMap { i in
            lists.compactMap { kind, list -> ListedTitle? in
                guard i < list.count, let o = list[i].object, let name = o.content("title") else { return nil }
                let ids = o.object("ids"), film = kind == "movies" || kind == "anime" && o.content("anime_type") == "movie"
                return ListedTitle(name: name, isMovie: film, year: o.content("release_date").flatMap { $0.split(separator: "/").last.flatMap { Int($0) } }, imdb: ListedTitle.imdb(ids?.content("imdb")), tmdb: ids?.int("tmdb"),
                                   mal: kind == "anime" ? ids?.int("mal") : nil, kitsu: kind == "anime" ? ids?.int("kitsu") : nil, poster: o.content("poster").map(SimklCache.picture))
            }
        }
    }
}

extension SimklCache {
    static func picture(_ p: String) -> String { "https://simkl.in/posters/\(p)_m.jpg" }

    /// Newest on the list first.
    private func listed(_ status: String, _ fits: (Item) -> Bool) -> [Item] {
        items.sorted { $0.key < $1.key }.map(\.value).filter { $0.status == status && fits($0) }.stableSorted { ($0.added ?? "") > ($1.added ?? "") }
    }

    func films(_ status: String) -> [ListedTitle] { listed(status) { $0.isMovie && !$0.isAnime }.map(\.listed) }
    func shows(_ status: String) -> [ListedTitle] { listed(status) { $0.kind == "show" }.map(\.listed) }
    /// An anime's seasons stand as one.
    func anime(_ status: String) -> [Meta] { Self.franchises(listed(status, \.isAnime)).stableSorted { $0.date ?? 0 > $1.date ?? 0 }.map(\.meta) }

    /// The shows on the list with an episode from today to a month ahead, the soonest first (home-rails/up-next.ts).
    func upNext(_ pages: [JSON], now: Int, today: Int) -> [ListedTitle] {
        func book(_ id: (Item) -> String?) -> [String: String] { Dictionary(items.sorted { $0.key < $1.key }.compactMap { k, i in id(i).map { ($0, k) } }) { a, _ in a } }
        let imdb = book(\.imdb), tmdb = book { $0.isMovie ? nil : $0.tmdb.map(String.init) }, mal = book { $0.mal.map(String.init) }, kitsu = book { $0.kitsu.map(String.init) }
        var airing: [(at: Int, item: String)] = []
        for page in pages {
            let shows = page["metadata"]?.object
            for e in page["calendar"]?.array ?? [] {
                guard let n = e["simkl_id"].looseInt, n > 0, let show = shows?.object(String(n)), let at = e["date"].content.flatMap(ISODate.instantMs), at >= today, at <= now + 30 * 86_400_000 else { continue }
                let ids = show.object("ids"), number = String(n)
                let mine = items[number] != nil ? number : ids?.content("imdb").flatMap { imdb[$0] } ?? ids?.content("tmdb").flatMap { tmdb[$0] } ?? ids?.content("mal").flatMap { mal[$0] } ?? ids?.content("kitsu").flatMap { kitsu[$0] }
                guard let mine, let i = items[mine], !i.isMovie, i.status == "watching" || i.status == "plantowatch" else { continue }
                airing.append((at, mine))
            }
        }
        var seen = Set<String>()
        return airing.stableSorted { $0.at < $1.at }.filter { seen.insert($0.item).inserted }.map { items[$0.item]!.listed }
    }
}

extension SimklCache.Item {
    var listed: ListedTitle {
        ListedTitle(name: title, isMovie: isMovie, year: year, imdb: imdb, tmdb: tmdb, mal: isAnime ? mal : nil, kitsu: isAnime ? kitsu : nil, poster: poster.map(SimklCache.picture), date: added.flatMap(ISODate.instantMs))
    }
}

extension Browsing {
    /// The titles with their pictures (trakt/hydrate.ts): TMDB's, or Cinemeta's without a key. An anime
    /// keeps the tracker's own. One without a poster is left out.
    func dressed(_ list: [ListedTitle]) async -> [Meta] {
        var out = [Meta?](repeating: nil, count: list.count)
        for start in stride(from: 0, to: list.count, by: 8) {
            await withTaskGroup(of: (Int, Meta?).self) { g in
                for i in start..<min(start + 8, list.count) { g.addTask { (i, await self.dressed(list[i])) } }
                for await (i, m) in g { out[i] = m }
            }
        }
        return out.compactMap { $0 }.filter { $0.poster != nil }
    }

    private func dressed(_ t: ListedTitle) async -> Meta? {
        guard var m = t.meta else { return nil }
        if t.isAnime, t.poster != nil { return m }
        if tmdb.hasKey, let n = t.tmdb, let o = try? await tmdb.get("\(t.isMovie ? "movie" : "tv")/\(n)", [:]), let found = Tmdb.titleMeta(.object(o), t.isMovie ? "movie" : "tv"), let poster = found.poster {
            m.poster = poster; m.background = found.background; m.description = found.description; m.imdbRating = found.imdbRating
            m.releaseInfo = found.releaseInfo ?? m.releaseInfo
            return m
        }
        if let imdb = t.imdb, let full = try? await AddonClient(http: http).meta(at: Stremio.cinemeta, type: m.type, id: imdb), full.poster != nil { return full }
        return m
    }
}

extension TrackerLists {
    static let perShelf = 24

    // MARK: Trakt

    /// The watchlist, newest first.
    public func traktWatchlist() async throws -> [ListedTitle] {
        (try await ask(.trakt, "GET", "/sync/watchlist?sort_by=added&sort_how=desc")?.array ?? []).compactMap { r in
            let movie = r["type"].content == "movie"
            guard movie || r["type"].content == "show" else { return nil }
            return ListedTitle(trakt: r[movie ? "movie" : "show"].object, isMovie: movie, date: r["listed_at"].content)
        }
    }

    /// Trakt's rows; one with fewer than four titles isn't worth its place.
    public func traktShelves(_ b: Browsing, watchlist: [ListedTitle]) async -> [TrackerShelf] {
        let clock = b.clock
        func plain(_ path: String, movie: Bool, _ key: String? = nil) async -> [ListedTitle] {
            ((try? await ask(.trakt, "GET", path))?.array ?? []).compactMap { ListedTitle(trakt: key == nil ? $0.object : $0[key!].object, isMovie: movie) }
        }
        async let upcoming = plain("/calendars/my/shows/\(clock.utcDate())/14", movie: false, "show")
        async let films = plain("/recommendations/movies?limit=40&ignore_collected=true", movie: true)
        async let shows = plain("/recommendations/shows?limit=40&ignore_collected=true", movie: false)
        let lists: [(String, String, Bool, [ListedTitle])] = await [
            ("trakt-watchlist", trKey("Your Trakt Watchlist"), watchlist.first?.isMovie ?? true, watchlist), ("trakt-upcoming", trKey("Up Next on Trakt"), false, ListedTitle.once(upcoming)),
            ("trakt-recs-movies", trKey("Trakt Recommends: Movies"), true, films), ("trakt-recs-shows", trKey("Trakt Recommends: Series"), false, shows),
        ]
        var out: [TrackerShelf] = []
        for (key, name, films, list) in lists {
            let items = await b.dressed(Array(list.prefix(Self.perShelf)))
            if items.count >= 4 { out.append(TrackerShelf(key: key, name: name, isMovies: films, items: items)) }
        }
        return out
    }

    // MARK: Simkl

    /// Simkl's rows, as Settings ask for them.
    public func simklShelves(_ b: Browsing, _ want: SimklShelves, today: SimklToday) async throws -> [TrackerShelf] {
        guard want.on else { return [] }
        let cache = try await simklItems()
        var out: [TrackerShelf] = []
        func add(_ key: String, _ name: String, films: Bool = false, least: Int = 1, _ items: [Meta]) {
            if items.count >= least { out.append(TrackerShelf(key: key, name: name, isMovies: films, items: items)) }
        }
        func some(_ list: [ListedTitle]) async -> [Meta] { await b.dressed(Array(list.prefix(Self.perShelf))) }
        func some(_ list: [Meta]) -> [Meta] { Array(list.filter { $0.poster != nil }.prefix(Self.perShelf)) }
        if want.showsWatching { add("simkl-watching-shows", trKey("Watching TV Shows on Simkl"), await some(cache.shows("watching"))) }
        if want.animeWatching { add("simkl-watching-anime", trKey("Watching Anime on Simkl"), some(cache.anime("watching"))) }
        if want.moviesPlanned { add("simkl-plantowatch-movies", trKey("Plan to Watch Movies on Simkl"), films: true, await some(cache.films("plantowatch"))) }
        if want.showsPlanned { add("simkl-plantowatch-shows", trKey("Plan to Watch TV Shows on Simkl"), await some(cache.shows("plantowatch"))) }
        if want.animePlanned { add("simkl-plantowatch-anime", trKey("Plan to Watch Anime on Simkl"), some(cache.anime("plantowatch"))) }
        if want.upNext {
            let now = nowMs(), day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: Double(now) / 1000))
            add("simkl-upcoming", trKey("Up Next on Simkl"), await some(cache.upNext(await today.airing(), now: now, today: Int(day.timeIntervalSince1970 * 1000))))
        }
        if want.trending {
            let list = await today.trending()
            add("simkl-trending", trKey("Simkl Trending Today"), films: list.first?.isMovie ?? false, least: 4, await some(list))
        }
        return out
    }

    /// What Simkl has as planned.
    public func simklPlanned() async throws -> [ListedTitle] {
        try await simklItems().items.values.filter { $0.status == "plantowatch" }.map(\.listed)
    }

    /// Simkl's list is asked for whole next time.
    public func forgetSimkl(_ name: String?) { store.remove("simkl.\(profile).\(name ?? "")") }

    // MARK: Saving

    /// Puts a title on Trakt's watchlist and Simkl's plan to watch, or takes it off both. One that Simkl has
    /// further along stays as it is there: taking it off would forget what was watched of it.
    public func save(_ ids: TrackedIds, _ on: Bool) async {
        async let trakt: Void = saveOnTrakt(ids, on)
        async let simkl: Void = saveOnSimkl(ids, on)
        _ = await (trakt, simkl)
    }

    private func saveOnTrakt(_ ids: TrackedIds, _ on: Bool) async {
        guard await connected(.trakt), let there = ids.trakt else { return }
        _ = try? await ask(.trakt, "POST", on ? "/sync/watchlist" : "/sync/watchlist/remove", json: [ids.isMovie ? "movies" : "shows": [["ids": .object(there)]]])
    }

    private func saveOnSimkl(_ ids: TrackedIds, _ on: Bool) async {
        guard await connected(.simkl), let there = ids.simkl, let all = try? await simklItems() else { return }
        let status = all.status(ids), bucket = ids.isMovie ? "movies" : "shows"
        if on, status == nil {
            _ = try? await ask(.simkl, "POST", "/sync/add-to-list", json: ["to": "plantowatch", bucket: [["to": "plantowatch", "ids": .object(there)]]])
        } else if !on, status == .planned {
            _ = try? await ask(.simkl, "POST", "/sync/history/remove", json: .object([bucket: [["ids": .object(there)]]]))
        }
    }

    // MARK: Moving the whole list

    /// Sends the list to Trakt, a hundred at a time. Throws only when nothing got there.
    public func export(_ plan: WatchlistMove) async throws -> Int {
        var sent = 0, first: Error?
        for (kind, list) in [("movies", plan.films), ("shows", plan.shows)] {
            for start in stride(from: 0, to: list.count, by: 100) {
                do {
                    let r = try await ask(.trakt, "POST", "/sync/watchlist", json: .object([kind: .array(list[start..<min(start + 100, list.count)].map { ["ids": .object($0)] })]))
                    for part in ["added", "existing"] { for k in ["movies", "shows"] { sent += r?[part]?[k]?.looseInt ?? 0 } }
                } catch { first = first ?? error }
            }
        }
        if sent == 0, let first { throw first }
        return sent
    }
}

/// What of the profile's library can go to Trakt (trakt/watchlist-sync.ts `planExport`).
public struct WatchlistMove: Hashable, Sendable {
    public var films: [JSON.Object] = [], shows: [JSON.Object] = []
    public var anime = 0
    public var count: Int { films.count + shows.count }

    public init(_ items: [(id: String, type: String)]) {
        var seen = Set<String>()
        for i in items where !i.id.isEmpty && seen.insert(i.id).inserted {
            if i.id.wholeMatch(of: /(kitsu|mal|anilist|anidb):.*/) != nil { anime += 1; continue }
            let parts = i.id.split(on: ":"), ids: JSON.Object
            if i.id.wholeMatch(of: /tt\d+/) != nil { ids = ["imdb": .string(i.id)] } else if parts[0] == "tmdb", parts.count > 2, let n = Int(parts[2]) { ids = ["tmdb": JSON(n)] } else { continue }
            if ["series", "tv", "channel"].contains(i.type) { shows.append(ids) } else { films.append(ids) }
        }
    }

    /// Why Trakt wouldn't; `n` is the number the words may ask for.
    public static func words(_ e: Error) -> (text: String, n: Int) {
        guard case BrowseFailure.refused(let status) = e else { return (trKey("Couldn't reach Trakt. Check your connection and try again."), 0) }
        switch status {
        case 401: return (trKey("Trakt sign-in expired. Reconnect Trakt in settings and try again."), status)
        case 403, 423: return (trKey("Trakt rejected the request (account locked or permission denied)."), status)
        case 420: return (trKey("Trakt account limit reached. Upgrade to Trakt VIP or trim your watchlist."), status)
        case 429: return (trKey("Trakt is rate-limiting. Wait a minute and try again."), status)
        case 500...: return (trKey("Trakt is having server trouble (HTTP {n}). Try again shortly."), status)
        default: return (trKey("Trakt rejected the request (HTTP {n})."), status)
        }
    }
}
