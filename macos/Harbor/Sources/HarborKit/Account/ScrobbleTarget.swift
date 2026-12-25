import Foundation

// What the trackers are told of, and what they didn't get (trakt/ids.ts, simkl/scrobble-body.ts and
// the two pending-sync.ts).

/// An anime's own entry, one season counted from 1, as Simkl keeps it; a film has no episode.
public struct AnimeEntry: Hashable, Sendable {
    public var scheme: String
    public var id: Int
    public var episode: Int?

    public init(scheme: String, id: Int, episode: Int? = nil) { self.scheme = scheme; self.id = id; self.episode = episode }

    /// `kitsu:42:8` is episode 8 of the entry, `kitsu:42` the entry itself.
    public init?(_ id: String) {
        let parts = id.split(on: ":")
        guard parts.count >= 2, ["kitsu", "mal", "anilist", "anidb"].contains(parts[0]), let n = parts[1].toInt, n > 0 else { return nil }
        scheme = parts[0]; self.id = n
        episode = parts.count > 2 ? parts[parts.count - 1].toInt : nil
    }
}

/// What's playing, as the trackers name it: a film, or an episode of a show, by IMDb or TMDB id. An
/// anime counted by its entry has that too: Trakt only knows it by where it aired, Simkl by the entry.
public struct ScrobbleTarget: Hashable, Sendable {
    public var imdb: String?
    public var tmdb: Int?
    public var movie: Bool
    public var season: Int?
    public var episode: Int?
    public var anime: AnimeEntry?

    public init(imdb: String?, tmdb: Int?, movie: Bool, season: Int? = nil, episode: Int? = nil, anime: AnimeEntry? = nil) {
        self.imdb = imdb; self.tmdb = tmdb; self.movie = movie; self.season = season; self.episode = episode; self.anime = anime
    }

    /// From a playback's ids: `tt123` or `tmdb:movie:5` for a film, `tt123:1:2` for an episode.
    /// `imdb` and `aired`: how IMDb knows the title, and where the episode aired there.
    public static func of(type: String, id: String, videoId: String, imdb known: String? = nil, aired: SeasonEpisode? = nil) -> ScrobbleTarget? {
        let film = type == "movie"
        let imdb = id.startsWith("tt") ? id.substringBefore(":") : (videoId.startsWith("tt") ? videoId.substringBefore(":") : known.flatMap { $0.startsWith("tt") ? $0.substringBefore(":") : nil })
        if var entry = AnimeEntry(videoId) ?? (film ? AnimeEntry(id) : nil), film || entry.episode != nil {
            if film { entry.episode = nil }
            let there = film ? nil : aired
            return ScrobbleTarget(imdb: there == nil ? nil : imdb, tmdb: nil, movie: film, season: there?.season, episode: there?.episode, anime: entry)
        }
        var tmdb: Int?
        for prefix in ["tmdb:movie:", "tmdb:tv:"] where id.startsWith(prefix) {
            let digits = id.dropFirst(prefix.count).prefix { $0.isASCII && $0.isNumber }
            if !digits.isEmpty { tmdb = Int(digits) }
        }
        if imdb == nil && tmdb == nil { return nil }
        if film { return ScrobbleTarget(imdb: imdb, tmdb: tmdb, movie: true) }
        let parts = videoId.split(on: ":")
        guard parts.count >= 2, let season = parts[parts.count - 2].toInt, let episode = parts[parts.count - 1].toInt else { return nil }
        return ScrobbleTarget(imdb: imdb, tmdb: tmdb, movie: false, season: season, episode: episode)
    }

    private var ids: JSON.Object? {
        var ids = JSON.Object()
        if let imdb { ids["imdb"] = .string(imdb) }
        if let tmdb { ids["tmdb"] = JSON(tmdb) }
        return ids.isEmpty || (!movie && (season == nil || episode == nil)) ? nil : ids
    }

    /// What plays, for `/scrobble`; nil where the tracker can't know it.
    func body(_ t: Tracker) -> JSON.Object? {
        if t == .simkl, let anime {
            let node: JSON = ["ids": [anime.scheme: JSON(anime.id)]]
            return anime.episode.map { ["anime": node, "episode": ["season": 1, "number": JSON($0)]] } ?? ["movie": node]
        }
        guard !t.anime, let ids else { return nil }
        if movie { return ["movie": ["ids": .object(ids)]] }
        return ["show": ["ids": .object(ids)], "episode": ["season": JSON(season), "number": JSON(episode)]]
    }

    /// The body for `/sync/history`: every film and episode, the episodes under their show and season.
    static func history(_ all: [ScrobbleTarget], _ t: Tracker, at: Int?) -> JSON.Object? {
        let stamp: JSON.Object = at.map { ["watched_at": .string(Date(timeIntervalSince1970: Double($0) / 1000).ISO8601Format())] } ?? [:]
        var films: [JSON] = [], shows: [(ids: JSON.Object, episodes: [SeasonEpisode])] = []
        for x in all {
            var ids = x.ids, at = x.season.flatMap { s in x.episode.map { SeasonEpisode(season: s, episode: $0) } }
            if t == .simkl, let a = x.anime { ids = [a.scheme: JSON(a.id)]; at = a.episode.map { SeasonEpisode(season: 1, episode: $0) } }
            guard let ids else { continue }
            if x.movie { films.append(.object(stamp.merging(["ids": .object(ids)]))); continue }
            guard let at else { continue }
            if let i = shows.firstIndex(where: { $0.ids == ids }) { shows[i].episodes.append(at) } else { shows.append((ids, [at])) }
        }
        var body = JSON.Object()
        if !films.isEmpty { body["movies"] = .array(films) }
        if !shows.isEmpty {
            body["shows"] = .array(shows.map { ids, episodes in
                let seasons = Dictionary(grouping: episodes, by: \.season).sorted { $0.key < $1.key }.map { s, es -> JSON in
                    ["number": JSON(s), "episodes": .array(es.map { .object(stamp.merging(["number": JSON($0.episode)])) })]
                }
                return ["ids": .object(ids), "seasons": .array(seasons)]
            })
        }
        return body.isEmpty ? nil : body
    }
}

/// What came of telling a tracker something.
public enum Told: Hashable, Sendable {
    /// It has it, also where it had it already.
    case recorded
    /// It doesn't know the title; asking again changes nothing.
    case refused
    /// It couldn't be reached, or not now.
    case failed
    case notSent

    init(_ code: Int) {
        self = switch code {
        case 200...299, 409: .recorded
        case 400, 404, 412, 422: .refused
        default: .failed
        }
    }
}

/// Watched titles a tracker hasn't been told of yet, the newest 50 of each profile and tracker. Kept
/// before they are sent, so that quitting while it's on its way loses nothing.
final class ScrobblesWaiting: Sendable {
    struct Item: Hashable, Sendable {
        var profile: String
        var tracker: Tracker
        /// Whose connection it goes through, and that one's name: it never goes to another.
        var owner: String
        var name: String?
        var target: ScrobbleTarget
        var t: Int
    }

    /// From this many percent a stop is a watch.
    static let from = 70.0
    /// Enough that a long show ticked by hand doesn't push out what was watched.
    static let most = 500
    private static let key = "scrobblesWaiting.v1"
    private let store: any Store
    init(_ store: any Store) { self.store = store }

    func of(_ profile: String, _ t: Tracker) -> [Item] { all().filter { $0.profile == profile && $0.tracker == t } }

    func note(_ x: Item) {
        var mine = of(x.profile, x.tracker).filter { $0.target != x.target }
        mine.insert(x, at: 0)
        write(all().filter { $0.profile != x.profile || $0.tracker != x.tracker } + mine.prefix(Self.most))
    }

    func settle(_ profile: String, _ t: Tracker, _ target: ScrobbleTarget) { drop { $0.profile == profile && $0.tracker == t && $0.target == target } }
    func clear(_ profile: String, _ t: Tracker) { drop { $0.profile == profile && $0.tracker == t } }

    /// The connection they wait for is `next`'s now.
    func move(_ old: String, _ next: String, _ t: Tracker) {
        let was = all(), now = was.map { w in
            var w = w
            if w.owner == old, w.tracker == t { w.owner = next }
            return w
        }
        if now != was { write(now) }
    }

    private func drop(_ gone: (Item) -> Bool) {
        let was = all(), left = was.filter { !gone($0) }
        if left.count != was.count { write(left) }
    }

    private func all() -> [Item] {
        (store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { j in
            guard let o = j.object, let p = o["p"]?.text, let k = o["k"]?.text.flatMap(Tracker.init), let owner = o["o"]?.text, let x = o["x"]?.object else { return nil }
            let anime = x["a"]?.object.flatMap { a in a["s"]?.text.flatMap { s in a["i"]?.looseInt.map { AnimeEntry(scheme: s, id: $0, episode: a["e"]?.looseInt) } } }
            return Item(profile: p, tracker: k, owner: owner, name: o["n"]?.text,
                        target: ScrobbleTarget(imdb: x["imdb"]?.text, tmdb: x["tmdb"]?.looseInt, movie: x["film"]?.bool ?? false,
                                               season: x["s"]?.looseInt, episode: x["e"]?.looseInt, anime: anime), t: o["t"]?.looseInt ?? 0)
        }
    }

    private func write(_ items: [Item]) {
        store.set(JSON.array(items.map { w in
            var x: JSON.Object = ["film": JSON(w.target.movie)]
            if let v = w.target.imdb { x["imdb"] = .string(v) }
            if let v = w.target.tmdb { x["tmdb"] = JSON(v) }
            if let v = w.target.season { x["s"] = JSON(v) }
            if let v = w.target.episode { x["e"] = JSON(v) }
            if let a = w.target.anime { x["a"] = ["s": .string(a.scheme), "i": JSON(a.id), "e": JSON(a.episode)] }
            return ["p": .string(w.profile), "k": .string(w.tracker.rawValue), "o": .string(w.owner), "n": JSON(w.name), "x": .object(x), "t": JSON(w.t)]
        }).serialized, for: Self.key)
    }
}
