import Foundation

/// What plays after this, picked by hand: titles and episodes in the order they were added, each
/// profile's own and kept on this Mac (queue.ts).
public struct WatchQueue: Sendable {
    public struct Item: Hashable, Sendable, Identifiable {
        public var id: String
        public var type: String
        public var titleId: String
        public var name: String
        public var poster: String?
        public var background: String?
        public var genres: [String]
        /// As its details say it: "148 min".
        public var runtime: String?
        /// The episode, for a show.
        public var video: Video?

        public init(type: String, titleId: String, name: String, poster: String?, background: String?, genres: [String] = [], runtime: String? = nil, video: Video?) {
            self.type = type; self.titleId = titleId; self.name = name; self.poster = poster; self.background = background
            self.genres = genres; self.runtime = runtime; self.video = video
            id = video?.id ?? titleId
        }

        /// 0 where it isn't known.
        public var minutes: Int { runtime.flatMap { Int($0.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }) } ?? 0 }

        var json: JSON {
            var o = JSON.Object([("type", .string(type)), ("id", .string(titleId)), ("name", .string(name)),
                                 ("poster", JSON(poster)), ("background", JSON(background)), ("genres", .array(genres.map(JSON.string))), ("runtime", JSON(runtime))])
            if let v = video {
                o["video"] = ["id": .string(v.id), "title": JSON(v.title ?? v.name), "season": JSON(v.season), "episode": JSON(v.episode), "thumbnail": JSON(v.thumbnail)]
            }
            return .object(o)
        }

        init?(_ j: JSON) {
            guard let o = j.object, let titleId = o.string("id"), let type = o.string("type") else { return nil }
            let video = o.object("video").flatMap { v in
                v.string("id").map { Video(id: $0, title: v.string("title"), season: v.int("season") ?? 0, episode: v.int("episode") ?? 0, thumbnail: v.string("thumbnail")) }
            }
            self.init(type: type, titleId: titleId, name: o.string("name") ?? "", poster: o.string("poster"), background: o.string("background"),
                      genres: o.strings("genres") ?? [], runtime: o.string("runtime"), video: video)
        }
    }

    /// One that was played to its end from the queue.
    public struct Finished: Hashable, Sendable, Identifiable {
        public var item: Item
        public var at: Int
        public var id: String { "\(at)|\(item.id)" }
    }

    /// A show whose new episodes join the queue by themselves.
    public struct Show: Hashable, Sendable, Identifiable {
        public var item: Item
        public var imdbId: String?
        public var since: Int
        public var checkedAt = 0
        /// Episodes already queued, watched or taken out by hand ("season:episode").
        public var handled: Set<String> = []
        public var id: String { item.titleId }

        /// The same show can be opened under another id.
        public func matches(_ ids: [String]) -> Bool { ids.contains { $0 == item.titleId || $0 == imdbId } }
        /// Asked again half an hour later at the soonest.
        public func due(_ now: Int) -> Bool { now - checkedAt >= 30 * 60_000 }
    }

    /// Everything one profile's queue keeps.
    public struct State: Hashable, Sendable {
        public var items: [Item] = []
        /// The newest first.
        public var history: [Finished] = []
        public var shows: [Show] = []
        /// The one that was played last: where the queue goes on.
        public var resumeId: String?

        public init() {}

        public var resumeItem: Item? { items.first { $0.id == resumeId } }
        /// What the panel says is next.
        public var upNext: Item? { resumeItem ?? items.first }

        public func after(_ id: String?) -> Item? { neighbour(id, 1) }
        public func before(_ id: String?) -> Item? { neighbour(id, -1) }

        private func neighbour(_ id: String?, _ by: Int) -> Item? {
            guard let i = items.firstIndex(where: { $0.id == id }), items.indices.contains(i + by) else { return nil }
            return items[i + by]
        }

        public func follows(_ ids: [String]) -> Bool { shows.contains { $0.matches(ids) } }
    }

    static let historyLimit = 20
    private let store: Store
    private let key: String

    public init(store: Store, profile: String) { self.store = store; key = "queue.\(profile)" }

    public func isSame(as other: WatchQueue?) -> Bool { key == other?.key }

    public var state: State {
        get { store.string(key).flatMap { try? JSON(parsing: $0) }.map(State.init) ?? State() }
        nonmutating set { if newValue == State() { store.remove(key) } else { store.set(newValue.json.serialized, for: key) } }
    }

    public var items: [Item] { state.items }

    private func change(_ edit: (inout State) -> Void) {
        var s = state
        edit(&s)
        state = s
    }

    /// At the end, or straight after what plays now; one already there moves.
    public func add(_ item: Item, next: Bool = false) {
        change { s in
            s.items.removeAll { $0.id == item.id }
            let at = next ? s.items.firstIndex { $0.id == s.resumeId }.map { $0 + 1 } ?? 0 : s.items.count
            s.items.insert(item, at: at)
        }
    }

    /// In at the end, or out again.
    public func toggle(_ item: Item) {
        if items.contains(where: { $0.id == item.id }) { remove(item.id) } else { add(item) }
    }

    /// It plays now, from the queue.
    public func began(_ id: String) { change { s in if s.items.contains(where: { $0.id == id }) { s.resumeId = id } } }

    public func remove(_ id: String) { change { $0.takeOut { $0.id == id } } }

    /// Played to its end: out of the queue, and into what was finished. False when it is no longer there.
    @discardableResult
    public func finish(_ id: String, now: Int) -> Bool {
        guard let item = items.first(where: { $0.id == id }) else { return false }
        change { s in
            s.takeOut { $0.id == id }
            s.history = Array(([Finished(item: item, at: now)] + s.history).prefix(Self.historyLimit))
        }
        return true
    }

    public func clear() { change { s in s.takeOut { _ in true } } }
    public func clearHistory() { change { $0.history = [] } }

    /// Gives it the place `other` has.
    public func move(_ id: String, onto other: String) {
        change { s in
            guard id != other, let from = s.items.firstIndex(where: { $0.id == id }), let to = s.items.firstIndex(where: { $0.id == other }) else { return }
            s.items.insert(s.items.remove(at: from), at: to)
        }
    }

    /// One place up or down.
    public func step(_ id: String, _ by: Int) {
        change { s in
            guard let i = s.items.firstIndex(where: { $0.id == id }), s.items.indices.contains(i + by) else { return }
            s.items.swapAt(i, i + by)
        }
    }

    // MARK: Shows whose new episodes come in by themselves (use-queue-new-episodes.ts)

    public func toggleShow(_ item: Item, imdbId: String?, now: Int) {
        change { s in
            let ids = [item.titleId, imdbId].compactMap { $0 }
            if s.follows(ids) { return s.shows.removeAll { $0.matches(ids) } }
            var item = item
            item.video = nil; item.id = item.titleId
            s.shows.append(Show(item: item, imdbId: imdbId, since: now))
        }
    }

    public func removeShow(_ id: String) { change { $0.shows.removeAll { $0.id == id } } }

    /// Each episode is offered once: a watched one is only noted, and one taken out by hand stays out.
    public func bring(_ found: [(video: Video, watched: Bool)], of show: String, now: Int) {
        change { s in
            guard let i = s.shows.firstIndex(where: { $0.id == show }) else { return }
            for (v, watched) in found where s.shows[i].handled.insert(Self.place(v)).inserted {
                var item = s.shows[i].item
                item.video = v; item.id = v.id
                if !watched, !s.items.contains(where: { $0.id == v.id }) { s.items.append(item) }
            }
            s.shows[i].checkedAt = now
        }
    }

    public static func place(_ v: Video) -> String { "\(v.season):\(v.episode)" }

    /// The regular episodes that came out after the show was chosen, oldest first.
    public static func new(_ videos: [Video], since: Int, now: Int, zone: TimeZone = .current) -> [Video] {
        let clock = BrowseClock(zone: zone), chosen = clock.wall(since)
        let day = clock.start(year: chosen.year, month: chosen.month, day: chosen.day)
        var seen = Set<String>()
        return videos.compactMap { v -> (Video, Int)? in
            guard v.season > 0, v.episode > 0, let text = v.released, let at = EpisodeDates.out(v, zone) else { return nil }
            // A date without a time says nothing about the hour, so the day itself counts.
            guard text.count == 10 ? at >= day : at > since, at <= now, seen.insert(place(v)).inserted else { return nil }
            return (v, at)
        }
        .sorted { ($0.1, $0.0.season, $0.0.episode) < ($1.1, $1.0.season, $1.0.episode) }.map(\.0)
    }

    /// The episode a whole show stands for in the queue: the one it is at, else the next that is out and
    /// unwatched (queue-episode.ts). Nil too where its place isn't in the list: it must not start over.
    public static func pick(_ videos: [Video], at place: (season: Int, episode: Int)?, watched: (Video) -> Bool, now: Int, zone: TimeZone = .current) -> Video? {
        let ordered = videos.filter { $0.season > 0 && $0.episode > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        guard let from = place.map({ p in ordered.firstIndex { $0.season == p.season && $0.episode == p.episode } }) ?? 0 else { return nil }
        return ordered.dropFirst(from).first { v in EpisodeDates.out(v, zone).map { $0 <= now } ?? true && !watched(v) }
    }

    /// "3h 20m" of what is in it, as far as that is known.
    public static func length(_ items: [Item]) -> String {
        let all = items.reduce(0) { $0 + $1.minutes }, h = all / 60, m = all % 60
        return all == 0 ? "" : h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// The show's episodes after this one, specials left out.
    public static func following(_ id: String, in videos: [Video], limit: Int) -> [Video] {
        let ordered = videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        return Array(ordered.dropFirst(ordered.firstIndex { $0.id == id }.map { $0 + 1 } ?? 0).prefix(limit))
    }
}

extension WatchQueue.State {
    /// Out by hand: the queue goes on with the next that is left, and a followed show doesn't bring it back.
    mutating func takeOut(_ which: (WatchQueue.Item) -> Bool) {
        let gone = items.filter(which), left = items.filter { !which($0) }
        for i in shows.indices {
            for item in gone { if let v = item.video, shows[i].matches([item.titleId]) { shows[i].handled.insert(WatchQueue.place(v)) } }
        }
        if let r = resumeId, !left.contains(where: { $0.id == r }) {
            let later = items.firstIndex { $0.id == r }.map { items[($0 + 1)...] } ?? []
            resumeId = later.first { !which($0) }?.id ?? left.first?.id
        }
        items = left
    }

    /// The list alone, as it was kept first, is read too.
    init(_ j: JSON) {
        self.init()
        items = (j.array ?? j["items"]?.array ?? []).compactMap(WatchQueue.Item.init)
        guard let o = j.object else { return }
        history = (o.array("history") ?? []).compactMap { h in WatchQueue.Item(h).flatMap { item in h.object?.int("at").map { .init(item: item, at: $0) } } }
        shows = (o.array("shows") ?? []).compactMap { s in
            guard let item = WatchQueue.Item(s), let d = s.object, let since = d.int("since") else { return nil }
            return .init(item: item, imdbId: d.string("imdbId"), since: since, checkedAt: d.int("checkedAt") ?? 0, handled: Set(d.strings("handled") ?? []))
        }
        resumeId = o.string("resume")
    }

    var json: JSON {
        func with(_ item: WatchQueue.Item, _ more: [(String, JSON)]) -> JSON {
            var o = item.json.object ?? JSON.Object()
            for (k, v) in more { o[k] = v }
            return .object(o)
        }
        return .object(JSON.Object([
            ("items", .array(items.map(\.json))),
            ("history", .array(history.map { with($0.item, [("at", JSON($0.at))]) })),
            ("shows", .array(shows.map { with($0.item, [("imdbId", JSON($0.imdbId)), ("since", JSON($0.since)), ("checkedAt", JSON($0.checkedAt)), ("handled", .array($0.handled.sorted().map(JSON.string)))]) })),
            ("resume", JSON(resumeId)),
        ]))
    }
}
