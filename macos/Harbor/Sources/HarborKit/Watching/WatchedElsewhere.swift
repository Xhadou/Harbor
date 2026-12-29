import Foundation

// The episodes the profile's trackers have as watched (use-watched-sets.ts, trakt/history.ts, simkl/list-status.ts,
// use-anilist-watched.ts, use-mal-watched.ts). They show as ticks; nothing is written from them.

/// One line of Trakt's history.
public struct TraktSeen: Hashable, Sendable {
    public var title: TrackedTitle
    public var tmdb: Int?
    public var at: SeasonEpisode?

    init?(_ r: JSON) {
        let film = r["type"].content == "movie"
        guard let t = TrackerLists.traktTitle(r, movie: film, date: "watched_at") else { return nil }
        title = t
        tmdb = r[film ? "movie" : "show"]?["ids"]?["tmdb"]?.looseInt
        if !film {
            guard let s = r["episode"]?["season"]?.looseInt, let e = r["episode"]?["number"]?.looseInt else { return nil }
            at = SeasonEpisode(season: s, episode: e)
        }
    }

    /// The whole account's history, of which only this title's lines count.
    static func episodes(_ all: [TraktSeen], imdb: String?, tmdb: Int?) -> Set<SeasonEpisode> {
        Set(all.compactMap { x in (imdb != nil && x.title.meta.imdbId == imdb) || (tmdb != nil && x.tmdb == tmdb) ? x.at : nil })
    }
}

/// Simkl's episodes by every id it has for a show. An anime site's number names one season, which counts its own
/// episodes; IMDb's and TMDB's name the whole show, for which only the place Simkl says each aired at will do.
struct SimklSeen: Sendable {
    var by: [String: Set<SeasonEpisode>] = [:]

    init(_ page: JSON?) {
        for kind in ["shows", "anime"] {
            for e in page?[kind].array ?? [] {
                guard let ids = (e["show"].object ?? e["anime"].object)?.object("ids") else { continue }
                var own = Set<SeasonEpisode>(), aired = Set<SeasonEpisode>()
                for s in e["seasons"].array ?? [] {
                    for ep in s["episodes"].array ?? [] where ep["watched_at"].content?.isEmpty == false {
                        if let a = s["number"].looseInt, let b = ep["number"].looseInt { own.insert(SeasonEpisode(season: a, episode: b)) }
                        if let a = ep["tvdb"]?["season"]?.looseInt, let b = ep["tvdb"]?["episode"]?.looseInt { aired.insert(SeasonEpisode(season: a, episode: b)) }
                    }
                }
                func add(_ key: String, _ eps: Set<SeasonEpisode>) { if !eps.isEmpty { by[key, default: []].formUnion(eps) } }
                if let i = ids.content("imdb") { add(i, kind == "anime" ? aired : own) }
                if let i = ids.content("tmdb") { add("tmdb:tv:\(i)", kind == "anime" ? aired : own) }
                for s in ["mal", "kitsu", "anilist", "anidb"] { if let i = ids.content(s) { add("\(s):\(i)", own) } }
            }
        }
    }
}

/// Which of an entry's episodes a list's count stands for: the first ones that are out.
public func countedEpisodes(_ videos: [Video], progress: Int, completed: Bool, total: Int?, now: Int) -> Set<String> {
    let out = Set(releasedEpisodes(videos, now: now)), shown = videos.filter { out.contains(SeasonEpisode(season: $0.season, episode: $0.episode)) }
    let cap = total.map { $0 > 0 ? min(shown.count, $0) : shown.count } ?? shown.count
    return Set(shown.prefix(completed ? cap : max(0, min(progress, cap))).map(\.key))
}

public actor WatchedElsewhere {
    private let trackers: Trackers
    private let now: @Sendable () -> Int
    private var trakt: [String: (at: Int, rows: [TraktSeen])] = [:]
    private var simkl: [String: (marker: String, seen: SimklSeen)] = [:]
    /// Trakt's history is asked for again after this long, or once something was added to it from here.
    private static let fresh = 5 * 60_000

    public init(_ trackers: Trackers, now: @escaping @Sendable () -> Int = nowMs) { self.trackers = trackers; self.now = now }

    /// Something was sent there: what was read before is old.
    public func changed(_ profile: String) { trakt[profile] = nil; simkl[profile] = nil }

    /// The last thousand things watched, newest first; nil where it couldn't be read.
    public func traktHistory(_ profile: String) async -> [TraktSeen]? {
        guard await trackers.session(profile, .trakt) != nil else { return nil }
        if let t = trakt[profile], now() - t.at < Self.fresh { return t.rows }
        guard let rows = try? await trackers.ask(profile, .trakt, "GET", "/sync/history?limit=1000")?.array else { return trakt[profile]?.rows }
        let read = rows.compactMap(TraktSeen.init)
        trakt[profile] = (now(), read)
        return read
    }

    private func simklSeen(_ profile: String) async -> SimklSeen? {
        guard await trackers.session(profile, .simkl) != nil, let marker = try? await trackers.ask(profile, .simkl, "GET", "/sync/activities")?["all"]?.content else { return simkl[profile]?.seen }
        if let s = simkl[profile], s.marker == marker { return s.seen }
        guard let page = try? await trackers.ask(profile, .simkl, "GET", "/sync/all-items/all/all?extended=full_anime_seasons&episode_watched_at=yes") else { return simkl[profile]?.seen }
        let seen = SimklSeen(page)
        simkl[profile] = (marker, seen)
        return seen
    }

    /// The page's "season:episode" keys that Trakt or Simkl has as watched.
    public func episodes(_ profile: String, _ m: Meta) async -> Set<String> {
        async let a = traktHistory(profile), b = simklSeen(profile)
        let (t, s) = await (a, b)
        return Self.keys(m, trakt: t ?? [], simkl: s)
    }

    static func keys(_ m: Meta, trakt: [TraktSeen], simkl: SimklSeen?) -> Set<String> {
        let imdb = [m.imdbId, m.id].compactMap { $0 }.first { $0.hasPrefix("tt") }?.substringBefore(":"), tmdb = Tmdb.tmdbId(m.id).flatMap { Int($0.id) }
        let there = TraktSeen.episodes(trakt, imdb: imdb, tmdb: tmdb)
        let own = simkl?.by[m.id] ?? [], show = imdb.flatMap { simkl?.by[$0] } ?? tmdb.flatMap { simkl?.by["tmdb:tv:\($0)"] } ?? []
        // An anime's page counts its entry's episodes, whichever season the show has them in.
        let entry = AnimeEntry(m.id) != nil
        return Set(m.videos.compactMap { v in
            let listed = SeasonEpisode(season: v.season, episode: v.episode)
            if entry, own.contains(listed) { return v.key }
            guard let place = v.place else { return nil }
            return there.contains(place) || show.contains(place) || (!entry && own.contains(place)) ? v.key : nil
        })
    }
}

/// Ticks taken off here that a tracker still has, for a profile whose marks are Stremio's alone (manual-watched.ts):
/// the trackers keep their history, so without this the tick would be back at once.
public struct TakenOff: Sendable {
    private let store: Store
    private let key: String

    public init(_ store: Store, profile: String) { self.store = store; key = "takenOff.\(profile)" }

    public var all: [String: Int] {
        (store.string(key).flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()).reduce(into: [:]) { $0[$1.0] = $1.1.looseInt }
    }

    public func set(_ id: String, _ episodes: [SeasonEpisode], off: Bool, now: Int) {
        var next = all
        for e in episodes { next["\(id)|\(e.season)|\(e.episode)"] = off ? now : nil }
        // Only the newest are of any use.
        if next.count > 3000 { next = Dictionary(uniqueKeysWithValues: next.sorted { $0.value > $1.value }.prefix(3000).map { ($0.key, $0.value) }) }
        guard next != all else { return }
        store.set(JSON.object(JSON.Object(next.sorted { $0.key < $1.key }.map { ($0.key, JSON($0.value)) })).serialized, for: key)
    }
}

/// What the page ticks: the profile's own marks, and the trackers' where nobody said otherwise here.
public func withElsewhere(_ own: Set<String>, _ there: Set<String>, ids: [String], off: Set<String>) -> Set<String> {
    own.union(there.filter { key in
        let at = key.replacingOccurrences(of: ":", with: "|")
        return !ids.contains { off.contains("\($0)|\(at)") }
    })
}
