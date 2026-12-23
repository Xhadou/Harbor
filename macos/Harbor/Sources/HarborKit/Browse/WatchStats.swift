import Foundation

/// One time something was watched.
public struct WatchEvent: Hashable, Sendable {
    public enum Kind: String, Sendable { case movie, series, anime }
    public var id: String
    public var title: String
    public var kind: Kind
    /// In milliseconds.
    public var at: Int

    public init(id: String, title: String, kind: Kind, at: Int) { self.id = id; self.title = title; self.kind = kind; self.at = at }

    static func isAnime(_ id: String) -> Bool { ["kitsu:", "mal:", "anilist:", "anidb:", "simkl:"].contains(where: id.startsWith) }
}

/// The Stats page: a year of watching added up (lib/wrapped).
public struct WatchStats: Hashable, Sendable {
    public struct Title: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var kind: WatchEvent.Kind
        public var count: Int
    }
    public struct Counted: Hashable, Sendable, Identifiable {
        public var name: String
        public var count: Int
        public var id: String { name }
    }
    /// What kind of viewer the numbers describe (archetype.ts).
    public enum Viewer: String, Sendable { case anime, binger, films, series, explorer, balanced }

    /// Nil where the year had nothing and everything is counted.
    public var year: Int?
    public var titles = 0
    public var plays = 0
    public var hours = 0
    public var movies = 0
    public var series = 0
    public var anime = 0
    /// How much was watched on each day there was something, as "2026-12-23".
    public var days: [String: Int] = [:]
    public var top: [Title] = []
    public var first: WatchEvent?
    public var longest: (day: String, count: Int) { days.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { ($0.key, $0.value) } ?? ("", 0) }
    public var viewer = Viewer.balanced

    private static let movieMinutes = 115.0, episodeMinutes = 42.0

    /// This year's; everything there is where this year has nothing yet.
    public static func of(_ events: [WatchEvent], clock: BrowseClock = BrowseClock()) -> WatchStats? {
        guard !events.isEmpty else { return nil }
        let now = WatchStats(events, year: clock.wall().year, clock: clock)
        return now.plays > 0 ? now : WatchStats(events, year: nil, clock: clock)
    }

    init(_ events: [WatchEvent], year: Int?, clock: BrowseClock) {
        self.year = year
        let mine = events.filter { year == nil || clock.wall($0.at).year == year }.stableSorted { $0.at < $1.at }
        var order: [String] = [], byId: [String: Title] = [:]
        var minutes = 0.0
        for e in mine {
            if byId[e.id] == nil { order.append(e.id); byId[e.id] = Title(id: e.id, name: e.title, kind: e.kind, count: 0) }
            byId[e.id]?.count += 1
            days[clock.wall(e.at).date, default: 0] += 1
            minutes += e.kind == .movie ? Self.movieMinutes : Self.episodeMinutes
            switch e.kind { case .movie: movies += 1; case .series: series += 1; case .anime: anime += 1 }
        }
        titles = order.count; plays = mine.count; hours = Int((minutes / 60).rounded()); first = mine.first
        top = Array(order.compactMap { byId[$0] }.stableSorted { $0.count > $1.count }.prefix(20))
        let all = Double(max(plays, 1))
        viewer = if Double(anime) / all >= 0.5 { .anime } else if longest.count >= 8 { .binger } else if Double(movies) / all >= 0.6 { .films }
            else if Double(series) / all >= 0.6 { .series } else if titles >= 60 { .explorer } else { .balanced }
    }

    /// The last 52 weeks up to today, oldest first, each with its seven days' counts.
    public func weeks(_ clock: BrowseClock = BrowseClock()) -> [[(day: String, count: Int)]] {
        let w = clock.wall(), today = ISODate.days(year: w.year, month: w.month, day: w.day)
        let cells = (0..<364).reversed().map { back -> (day: String, count: Int) in
            let c = ISODate.civil(fromDays: today - back), k = "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2))"
            return (k, days[k] ?? 0)
        }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// The genres of the top titles, weighed by how often each was watched, and who is in two or more of them.
    public static func faces(_ found: [(title: Title, meta: Meta)]) -> (genres: [Counted], people: [Counted]) {
        var genres = Tally(), people = Tally()
        for (t, m) in found {
            for g in m.genres { genres.add(g, t.count) }
            for name in m.cast.prefix(8).map({ $0.trimmingCharacters(in: .whitespaces) }) where !name.isEmpty { people.add(name, 1) }
        }
        return (Array(genres.sorted.prefix(8)), Array(people.sorted.filter { $0.count >= 2 }.prefix(9)))
    }

    private struct Tally {
        var order: [String] = [], counts: [String: Int] = [:]
        mutating func add(_ name: String, _ n: Int) { if counts[name] == nil { order.append(name) }; counts[name, default: 0] += n }
        var sorted: [Counted] { order.map { Counted(name: $0, count: counts[$0] ?? 0) }.stableSorted { $0.count > $1.count } }
    }
}

// MARK: Where the events come from

/// A watched mark with the time it was set.
public struct WatchedMark: Hashable, Sendable {
    public var id: String
    public var name: String?
    public var episode: SeasonEpisode?
    public var at: Int
}

/// The marks of a profile's watched section, with their times: what the watched marks were set at
/// (`watchedAt`), else when the entry was written.
public func watchedMarksOf(_ payload: JSON?) -> [WatchedMark] {
    let times = Dictionary(storeItems(payload, "watchedAt").compactMap { e in e.value["v"]?.millis.map { (e.key, $0) } }) { a, _ in a }
    let names = Dictionary(storeItems(payload, "meta").compactMap { e in e.value["v"]?.object?["name"]?.text.map { (e.key, $0) } }) { a, _ in a }
    let episodes = storeItems(payload, "episodes").compactMap { key, e -> WatchedMark? in
        let p = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 3, let s = Int(p[1]), let n = Int(p[2]), let t = times[key] ?? e["t"]?.millis, t > 0 else { return nil }
        return WatchedMark(id: p[0], name: names[p[0]], episode: SeasonEpisode(season: s, episode: n), at: t)
    }
    return episodes + storeItems(payload, "movies").compactMap { key, e in e["t"]?.millis.flatMap { $0 > 0 ? WatchedMark(id: key, name: names[key], episode: nil, at: $0) : nil } }
}

extension WatchEvent {
    /// What this profile's own records say. A title in the history counts once, on the day it was
    /// last watched; one with marks of its own counts each of them instead. A season marked at one
    /// go was not watched at one go, and is one.
    public static func local(history: [LibraryEntry], marks: [WatchedMark], names: [String: String] = [:]) -> [WatchEvent] {
        var known: [String: LibraryEntry] = [:]
        for e in history { for id in e.ids where known[id] == nil { known[id] = e } }
        var out: [WatchEvent] = [], marked = Set<String>(), seen = Set<String>()
        for m in marks {
            let entry = known[m.id], id = entry?.id ?? m.id
            guard let name = entry?.item.name ?? m.name ?? names[m.id], !name.isEmpty else { continue }
            marked.insert(id)
            guard seen.insert("\(id) \(m.at)").inserted else { continue }
            out.append(WatchEvent(id: id, title: name, kind: isAnime(id) ? .anime : m.episode == nil ? .movie : .series, at: m.at))
        }
        for e in history where !marked.contains(e.id) && !e.item.name.isEmpty {
            guard let at = e.date, at > 0 else { continue }
            out.append(WatchEvent(id: e.id, title: e.item.name, kind: isAnime(e.id) ? .anime : e.isMovie ? .movie : .series, at: at))
        }
        return out
    }
}

extension TrackerLists {
    /// The last two thousand things the profile watched, as Trakt has them.
    public func traktEvents() async throws -> [WatchEvent] {
        (try await ask(.trakt, "GET", "/sync/history?limit=2000")?.array ?? []).compactMap { r in
            let movie = r["type"].content == "movie"
            guard let t = r[movie ? "movie" : "show"].object, let name = t.content("title"), !name.isEmpty, let at = r["watched_at"].content.flatMap(ISODate.instantMs) else { return nil }
            guard let id = t.object("ids")?.content("imdb") ?? t.object("ids")?.int("tmdb").map({ "tmdb:\(movie ? "movie" : "tv"):\($0)" }) else { return nil }
            return WatchEvent(id: id, title: name, kind: movie ? .movie : .series, at: at)
        }
    }

    /// Trakt's history where the profile is signed in there, with the anime only this app knows of; else its own records.
    public func watchEvents(local: [WatchEvent]) async -> (events: [WatchEvent], fromTrakt: Bool) {
        guard await connected(.trakt), let there = try? await traktEvents(), !there.isEmpty else { return (local, false) }
        return (there + local.filter { $0.kind == .anime }, true)
    }
}
