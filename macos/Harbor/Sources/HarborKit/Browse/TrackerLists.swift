import Foundation

// A profile's lists on Trakt, Simkl, MyAnimeList and AniList, as My Library shows and changes
// them (library/trakt-tab.tsx, simkl-tab.tsx, mal-tab.tsx, anilist-tab.tsx and lib/*/lists.ts).

/// How far the viewer is with a title, in the words the four services share.
public enum TrackedStatus: String, CaseIterable, Sendable {
    case watching, planned, completed, rewatching, paused, dropped

    public var label: String {
        switch self {
        case .watching: "Watching"
        case .planned: "Plan to Watch"
        case .completed: "Completed"
        case .rewatching: "Rewatching"
        case .paused: "On Hold"
        case .dropped: "Dropped"
        }
    }

    var aniList: String {
        switch self {
        case .watching: "CURRENT"
        case .planned: "PLANNING"
        case .completed: "COMPLETED"
        case .rewatching: "REPEATING"
        case .paused: "PAUSED"
        case .dropped: "DROPPED"
        }
    }

    /// MyAnimeList marks a rewatch apart from the status.
    var mal: String? {
        switch self {
        case .watching: "watching"
        case .planned: "plan_to_watch"
        case .completed: "completed"
        case .rewatching: nil
        case .paused: "on_hold"
        case .dropped: "dropped"
        }
    }

    var simkl: String? {
        switch self {
        case .watching: "watching"
        case .planned: "plantowatch"
        case .completed: "completed"
        case .rewatching: nil
        case .paused: "hold"
        case .dropped: "dropped"
        }
    }

    /// What a title can be set to there.
    public static func choices(_ t: Tracker) -> [TrackedStatus] { t == .mal ? allCases.filter { $0.mal != nil } : allCases }
    /// The page's sections (RAIL_ORDER): a rewatch stands with what is being watched.
    public static let sections: [TrackedStatus] = [.watching, .planned, .completed, .paused, .dropped]
    public var section: TrackedStatus { self == .rewatching ? .watching : self }
}

/// A title on one of the lists.
public struct TrackedTitle: Hashable, Sendable, Identifiable {
    public var meta: Meta
    /// When it was put there or watched, where the service says.
    public var date: Int?
    public var status: TrackedStatus?
    /// Every status its seasons have, for an anime listed season by season.
    public var statuses: Set<TrackedStatus> = []
    public var progress = 0
    public var total: Int?
    /// The service's number for the anime, and AniList's for the entry.
    public var media = 0
    public var entry = 0
    public var isPrivate = false

    public var id: String { meta.id }
    public var isMovie: Bool { meta.type == "movie" }

    /// As My Library sorts and groups it.
    public var saved: LibraryEntry {
        var e = LibraryEntry(LibItem(id: meta.id, name: meta.name, type: meta.type, poster: meta.poster), date: date, watched: false, point: nil)
        e.year = meta.releaseInfo.flatMap { Int($0.prefix(4)) }
        return e
    }
}

/// An anime list's section: a status, or a list of the viewer's own by its name.
public struct TrackedList: Hashable, Sendable, Identifiable {
    public var status: TrackedStatus?
    public var name: String
    public var items: [TrackedTitle]
    public var id: String { status?.rawValue ?? "own:\(name)" }
}

public struct SimklLists: Hashable, Sendable {
    public var movies: [TrackedTitle] = [], shows: [TrackedTitle] = [], anime: [TrackedTitle] = []

    public init(movies: [TrackedTitle] = [], shows: [TrackedTitle] = [], anime: [TrackedTitle] = []) { self.movies = movies; self.shows = shows; self.anime = anime }
}

public struct TrackerLists: Sendable {
    let trackers: Trackers
    let profile: String
    /// Where Simkl's list is kept between visits: it asks to be told what changed, not for everything.
    let store: Store
    private let naming: AnimeNaming
    private let relations = SimklRelations()

    public init(_ trackers: Trackers, profile: String, kept: Store, naming: AnimeNaming = .english) { self.trackers = trackers; self.profile = profile; store = kept; self.naming = naming }

    func connected(_ t: Tracker) async -> Bool { await trackers.session(profile, t) != nil }
    func ask(_ t: Tracker, _ method: String, _ path: String, json: JSON? = nil) async throws -> JSON? { try await trackers.ask(profile, t, method, path, json: json) }

    private static func poster(_ imdb: String?) -> String? { imdb.map { "https://images.metahub.space/poster/small/\($0)/img" } }

    // MARK: Trakt

    /// The watchlist, newest first, and the last 200 of the history, each title once.
    public func trakt() async throws -> (watchlist: [TrackedTitle], history: [TrackedTitle]) {
        async let saved = trackers.ask(profile, .trakt, "GET", "/sync/watchlist?sort_by=added&sort_how=desc")
        async let seen = trackers.ask(profile, .trakt, "GET", "/sync/history?limit=200")
        let (w, h) = try await (saved, seen)
        var known = Set<String>()
        let history = (h?.array ?? []).compactMap { r -> TrackedTitle? in
            guard let t = Self.traktTitle(r, movie: r["type"].content == "movie", date: "watched_at"), known.insert(t.id).inserted else { return nil }
            return t
        }
        return ((w?.array ?? []).compactMap { r in
            let movie = r["type"].content == "movie"
            return movie || r["type"].content == "show" ? Self.traktTitle(r, movie: movie, date: "listed_at") : nil
        }, history)
    }

    static func traktTitle(_ r: JSON, movie: Bool, date: String) -> TrackedTitle? {
        guard let t = r[movie ? "movie" : "show"].object, let name = t.content("title") else { return nil }
        let imdb = t.object("ids")?.content("imdb")
        guard let id = imdb ?? t.object("ids")?.int("tmdb").map({ "tmdb:\(movie ? "movie" : "tv"):\($0)" }) else { return nil }
        return TrackedTitle(meta: Meta(id: id, type: movie ? "movie" : "series", name: name, poster: poster(imdb), releaseInfo: t.content("year"), imdbId: imdb), date: r[date].content.flatMap(ISODate.instantMs))
    }

    // MARK: Simkl

    /// What Simkl's list held when last read, for the page to open with.
    public func simklKept() async -> SimklLists? {
        let known = await relations.known
        return await simklCache()?.lists(related: known)
    }

    /// Asks what changed, and only for that (lib/simkl/activities/sync.ts).
    public func simkl() async throws -> SimklLists {
        let known = await relations.known
        return try await simklItems().lists(related: known)
    }

    /// The anime once more, with the sequels and films joined that go by another name but that Simkl
    /// says belong together (anime-grouping.ts enhanceGroupsWithRelations). Nil where nothing changes.
    public func simklJoined() async -> [TrackedTitle]? {
        guard let cache = await simklCache() else { return nil }
        let groups = cache.groups, before = await relations.known
        guard groups.count > 1 else { return nil }
        let wanted = groups.prefix(50).compactMap(\.first).filter { before[$0.id] == nil }
        for start in stride(from: 0, to: wanted.count, by: 10) {
            let found = await withTaskGroup(of: (Int, Set<Int>).self) { group in
                for i in wanted[start..<min(start + 10, wanted.count)] {
                    group.addTask { (i.id, SimklCache.related(try? await ask(.simkl, "GET", "/\(i.item.isMovie ? "movies" : "anime")/\(i.id)"))) }
                }
                return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
            if Task.isCancelled { return nil }
            await relations.learn(found)
        }
        let known = await relations.known, joined = cache.lists(related: known).anime
        return joined == cache.lists(related: before).anime ? nil : joined
    }

    func simklItems() async throws -> SimklCache {
        guard let activities = try await trackers.ask(profile, .simkl, "GET", "/sync/activities")?.object else { throw BrowseFailure.unreachable }
        var cache = await simklCache()
        let marker = activities.content("all")
        if let c = cache, let marker, c.synced == marker { return c }
        if var c = cache, !c.synced.isEmpty {
            c.take(try await trackers.ask(profile, .simkl, "GET", "/sync/all-items/?date_from=\(c.synced.queryEncoded)&extended=full"))
            let since = ISODate.instantMs(c.synced) ?? 0
            let removed = ["movies", "shows", "tv_shows", "anime"].contains { activities.object($0)?.content("removed_from_list").flatMap(ISODate.instantMs).map { $0 > since } ?? false }
            if removed { c.keepOnly(try await trackers.ask(profile, .simkl, "GET", "/sync/all-items/?extended=simkl_ids_only")) }
            cache = c
        } else {
            var c = SimklCache()
            for kind in ["shows", "movies", "anime"] { c.take(try await trackers.ask(profile, .simkl, "GET", "/sync/all-items/\(kind)/?extended=full")) }
            cache = c
        }
        cache!.synced = marker ?? ""
        if let key = await simklKey(), let data = try? JSONEncoder().encode(cache!) { store.set(String(decoding: data, as: UTF8.self), for: key) }
        return cache!
    }

    private func simklKey() async -> String? { await trackers.session(profile, .simkl).map { "simkl.\(profile).\($0.username ?? "")" } }

    private func simklCache() async -> SimklCache? {
        guard let key = await simklKey(), let text = store.string(key) else { return nil }
        return try? JSONDecoder().decode(SimklCache.self, from: Data(text.utf8))
    }

    // MARK: MyAnimeList and AniList

    public func anime(_ t: Tracker) async throws -> [TrackedList] { t == .mal ? try await mal() : try await aniList() }

    private func mal() async throws -> [TrackedList] {
        var next: String? = "/users/@me/animelist?fields=my_list_status,num_episodes,mean,main_picture,alternative_titles,media_type&nsfw=true&limit=1000"
        var found: [TrackedTitle] = [], seen = Set<Int>()
        while let path = next {
            guard let page = try await trackers.ask(profile, .mal, "GET", path) else { break }
            for e in page["data"].array ?? [] {
                guard let n = e["node"].object, let id = n.int("id"), let name = naming.ofMal(n), let s = n.object("my_list_status"), seen.insert(id).inserted,
                      let status = TrackedStatus.allCases.first(where: { $0.mal == s.content("status") }) else { continue }
                let art = n.object("main_picture")
                found.append(TrackedTitle(
                    meta: Meta(id: "mal:\(id)", type: n.content("media_type") == "movie" ? "movie" : "series", name: name, poster: art?.content("large") ?? art?.content("medium"), imdbRating: n.double("mean").map(Num.oneDecimal)),
                    date: s.content("updated_at").flatMap(ISODate.instantMs), status: status,
                    progress: s.int("num_episodes_watched") ?? 0, total: n.int("num_episodes").flatMap { $0 > 0 ? $0 : nil }, media: id))
            }
            // Only ever MyAnimeList's own next page: the sign-in goes with it.
            next = page["paging"]?["next"].content.flatMap { $0.hasPrefix(Trackers.malApi + "/") ? String($0.dropFirst(Trackers.malApi.count)) : nil }
        }
        return Self.sections(found)
    }

    private static let collection = """
        query ($userId: Int) { MediaListCollection(userId: $userId, type: ANIME) { lists { status name isCustomList entries {
          id status progress private media { id idMal title { romaji english native } coverImage { extraLarge large } bannerImage format episodes averageScore seasonYear }
        } } } }
        """

    private func aniList() async throws -> [TrackedList] {
        guard let user = await trackers.session(profile, .aniList)?.userId else { throw BrowseFailure.refused(401) }
        let answer = try await trackers.ask(profile, .aniList, "POST", "", json: ["query": .string(Self.collection), "variables": ["userId": JSON(user)]])
        var mine: [TrackedTitle] = [], own: [TrackedList] = [], seen = Set<Int>()
        for list in answer?["data"]?["MediaListCollection"]?["lists"].array ?? [] {
            let entries = (list["entries"].array ?? []).compactMap(aniListTitle)
            if list["isCustomList"].looseBool == true {
                if let name = list["name"].content?.trimmed, !name.isEmpty, !entries.isEmpty { own.append(TrackedList(name: name, items: entries)) }
            } else {
                // The completed ones come split by format, some of them twice.
                mine += entries.filter { seen.insert($0.media).inserted }
            }
        }
        return Self.sections(mine) + own
    }

    private func aniListTitle(_ e: JSON) -> TrackedTitle? {
        guard let m = e["media"].object, let id = m.int("id"), let entry = e["id"].looseInt, let status = TrackedStatus.allCases.first(where: { $0.aniList == e["status"].content }) else { return nil }
        let t = m.object("title"), art = m.object("coverImage")
        guard let name = naming.pick(english: t?.content("english"), romaji: t?.content("romaji"), native: t?.content("native")) else { return nil }
        let meta = Meta(
            id: m.int("idMal").map { "mal:\($0)" } ?? "anilist:\(id)", type: m.content("format") == "MOVIE" ? "movie" : "series", name: name,
            poster: art?.content("extraLarge") ?? art?.content("large"), background: m.content("bannerImage"), releaseInfo: m.content("seasonYear"),
            imdbRating: m.double("averageScore").map { Num.oneDecimal($0 / 10) })
        return TrackedTitle(meta: meta, status: status, progress: e["progress"].looseInt ?? 0, total: m.int("episodes"), media: id, entry: entry, isPrivate: e["private"].looseBool == true)
    }

    static func sections(_ all: [TrackedTitle]) -> [TrackedList] {
        TrackedStatus.sections.map { s in TrackedList(status: s, name: s.label, items: all.filter { $0.status?.section == s }) }
    }

    /// Changes an entry and returns it as the service then has it. Completing one puts it at its last episode.
    public func set(_ x: TrackedTitle, on t: Tracker, status: TrackedStatus? = nil, progress: Int? = nil, isPrivate: Bool? = nil) async throws -> TrackedTitle {
        var next = x
        let at = progress ?? (status == .completed ? x.total : nil)
        if t == .mal {
            var form: [(String, String)] = []
            if let s = status?.mal { form.append(("status", s)) }
            if let at { form.append(("num_watched_episodes", String(at))) }
            let saved = try await trackers.ask(profile, .mal, "PATCH", "/anime/\(x.media)/my_list_status", form: form)
            next.status = TrackedStatus.allCases.first { $0.mal != nil && $0.mal == saved?["status"].content } ?? status ?? x.status
            next.progress = saved?["num_episodes_watched"].looseInt ?? at ?? x.progress
        } else {
            let query = """
                mutation ($mediaId: Int, $status: MediaListStatus, $progress: Int, $private: Boolean) {
                  SaveMediaListEntry(mediaId: $mediaId, status: $status, progress: $progress, private: $private) { id status progress private }
                }
                """
            var v: JSON.Object = ["mediaId": JSON(x.media)]
            if let status { v["status"] = .string(status.aniList) }
            if let at { v["progress"] = JSON(at) }
            if let isPrivate { v["private"] = .bool(isPrivate) }
            guard let saved = try await trackers.ask(profile, .aniList, "POST", "", json: ["query": .string(query), "variables": .object(v)])?["data"]?["SaveMediaListEntry"]?.object else { throw BrowseFailure.unreachable }
            next.status = TrackedStatus.allCases.first { $0.aniList == saved.content("status") } ?? x.status
            next.progress = saved.int("progress") ?? x.progress
            next.isPrivate = saved.bool("private") ?? x.isPrivate
            // Taking it off again asks for the number.
            next.entry = saved.int("id") ?? x.entry
        }
        return next
    }

    public func remove(_ x: TrackedTitle, from t: Tracker) async throws {
        if t == .mal { _ = try await trackers.ask(profile, .mal, "DELETE", "/anime/\(x.media)/my_list_status"); return }
        let gone = try await trackers.ask(profile, .aniList, "POST", "", json: ["query": "mutation ($id: Int) { DeleteMediaListEntry(id: $id) { deleted } }", "variables": ["id": JSON(x.entry)]])
        guard gone?["data"]?["DeleteMediaListEntry"]?["deleted"].looseBool == true else { throw BrowseFailure.unreachable }
    }
}

/// Simkl's list as last read.
struct SimklCache: Codable, Sendable {
    struct Item: Codable, Sendable {
        var kind: String
        var title: String
        var year: Int?
        var status: String
        var added: String?
        var poster: String?
        var imdb: String?
        var tmdb: Int?
        var mal: Int?
        var kitsu: Int?

        var isMovie: Bool { kind == "movie" }
        /// A film with an anime site's number is an anime film.
        var isAnime: Bool { kind == "anime" || isMovie && (mal != nil || kitsu != nil) }

        /// Nil for one no page here could be opened with.
        var tracked: TrackedTitle? {
            guard let id = imdb ?? tmdb.map({ "tmdb:\(isMovie ? "movie" : "tv"):\($0)" }) ?? mal.map({ "mal:\($0)" }) ?? kitsu.map({ "kitsu:\($0)" }) else { return nil }
            let art = poster.map { "https://simkl.in/posters/\($0)_m.jpg" } ?? imdb.map { "https://images.metahub.space/poster/small/\($0)/img" }
            let s = TrackedStatus.allCases.first { $0.simkl == status } ?? .planned
            return TrackedTitle(meta: Meta(id: id, type: isMovie ? "movie" : "series", name: title, poster: art, releaseInfo: year.map(String.init), imdbId: imdb), date: added.flatMap(ISODate.instantMs), status: s, statuses: [s])
        }
    }

    var synced = ""
    var items: [String: Item] = [:]

    private static func nodes(_ page: JSON?) -> [(kind: String, entry: JSON, node: JSON.Object, id: Int)] {
        [("shows", "show"), ("movies", "movie"), ("anime", "anime")].flatMap { list, kind in
            (page?[list].array ?? []).compactMap { e in
                guard let n = (kind == "anime" ? e["anime"].object ?? e["show"].object ?? e["movie"].object : e[kind].object), let id = n.object("ids")?.int("simkl") else { return nil }
                return (kind, e, n, id)
            }
        }
    }

    mutating func take(_ page: JSON?) {
        for (kind, e, n, id) in Self.nodes(page) {
            let old = items[String(id)], ids = n.object("ids")
            items[String(id)] = Item(
                kind: kind, title: n.content("title") ?? old?.title ?? "", year: n.int("year") ?? old?.year, status: e["status"].content ?? "plantowatch",
                added: e["added_to_watchlist_at"].content ?? old?.added, poster: n.content("poster") ?? old?.poster,
                imdb: ids?.content("imdb") ?? old?.imdb, tmdb: ids?.int("tmdb") ?? old?.tmdb, mal: ids?.int("mal") ?? old?.mal, kitsu: ids?.int("kitsu") ?? old?.kitsu)
        }
    }

    mutating func keepOnly(_ page: JSON?) {
        guard page?.object != nil else { return }
        let there = Set(Self.nodes(page).map { String($0.id) })
        items = items.filter { there.contains($0.key) }
    }

    func lists(related: [Int: Set<Int>] = [:]) -> SimklLists {
        let all = items.sorted { $0.key < $1.key }.map(\.value)
        return SimklLists(
            movies: all.filter { $0.isMovie && !$0.isAnime }.compactMap(\.tracked), shows: all.filter { $0.kind == "show" }.compactMap(\.tracked),
            anime: Self.joined(groups, related).compactMap(Self.franchise).sorted { $0.meta.name.localizedCaseInsensitiveCompare($1.meta.name) == .orderedAscending })
    }

    typealias Numbered = (id: Int, item: Item)

    /// Simkl lists an anime season by season; here each show stands once, by the name without its
    /// season (anime-grouping.ts), its seasons by their year and the shows by name.
    var groups: [[Numbered]] { Self.grouped(items.filter(\.value.isAnime).compactMap { k, v in Int(k).map { (id: $0, item: v) } }) }

    /// The same of some of them, in the order they come.
    static func franchises(_ all: [Item]) -> [TrackedTitle] { grouped(all.enumerated().map { (id: $0, item: $1) }).compactMap(franchise) }

    private static func grouped(_ anime: [Numbered]) -> [[Numbered]] {
        var order: [String] = [], groups: [String: [Numbered]] = [:]
        for i in anime.sorted(by: { ($0.item.year ?? 9999, $0.id) < ($1.item.year ?? 9999, $1.id) }) {
            let key = Anime.franchiseKey(i.item.title)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(i)
        }
        return order.map { groups[$0]! }.stableSorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
    }

    private static func name(_ g: [Numbered]) -> String { g.map(\.item.title).min { $0.count < $1.count } ?? "" }

    /// The numbers a title's page at Simkl says it belongs with.
    static func related(_ page: JSON?) -> Set<Int> {
        Set((page?["relations"].array ?? []).compactMap { r in r["is_direct"].looseBool == false ? nil : r["ids"]?["simkl_id"].looseInt ?? r["ids"]?["simkl"].looseInt })
    }

    /// The groups whose first season is related to a title of another, as one.
    static func joined(_ groups: [[Numbered]], _ related: [Int: Set<Int>]) -> [[Numbered]] {
        guard !related.isEmpty else { return groups }
        let at = Dictionary(groups.enumerated().flatMap { i, g in g.map { ($0.id, i) } }) { a, _ in a }
        var parent = Array(groups.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { i = parent[i] }; return i }
        for (i, g) in groups.enumerated() {
            for to in g.first.flatMap({ related[$0.id] }) ?? [] { if let j = at[to], root(i) != root(j) { parent[max(root(i), root(j))] = min(root(i), root(j)) } }
        }
        return Dictionary(grouping: groups.indices, by: root).sorted { $0.key < $1.key }.map { _, all in
            all.count == 1 ? groups[all[0]] : all.flatMap { groups[$0] }.stableSorted { $0.item.year ?? 9999 < $1.item.year ?? 9999 }
        }
    }

    /// A show's card: the season being watched, or the first.
    private static func franchise(_ group: [Numbered]) -> TrackedTitle? {
        let seasons = group.map(\.item), titles = seasons.compactMap(\.tracked)
        let now = titles.filter { $0.status == .watching }.max { $0.date ?? 0 < $1.date ?? 0 }
        guard var t = now ?? titles.first else { return nil }
        t.meta.name = seasons.map(\.title).min { $0.count < $1.count } ?? t.meta.name
        let years = seasons.compactMap(\.year)
        if let a = years.min(), let b = years.max() { t.meta.releaseInfo = a == b ? String(a) : "\(a)-\(b)" }
        t.meta.poster = t.meta.poster ?? titles.lazy.compactMap(\.meta.poster).first
        t.date = titles.compactMap(\.date).max()
        t.statuses = Set(titles.compactMap(\.status))
        return t
    }
}

/// What Simkl said belongs together, for as long as Harbor runs.
private actor SimklRelations {
    private(set) var known: [Int: Set<Int>] = [:]
    func learn(_ found: [Int: Set<Int>]) { known.merge(found) { $1 } }
}
