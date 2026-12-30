import Foundation

// Continue Watching past the end of an episode (views/home/hooks/use-cw-advance.ts) and where its
// titles come from (lib/feed/external-cw.ts): what the row does with a show whose last episode is done.

public struct ContinueRules: Hashable, Sendable {
    /// A finished episode's card moves on to the next one.
    public var advances: Bool
    /// A show leaves the row once everything out has been watched, and is back with the next episode.
    public var hidesCaughtUp: Bool
    /// Counts down to the next episode instead of hiding.
    public var counts: Bool
    public var playsUnreleased: Bool
    public var animeApart: Bool
    public var library: Bool
    public var downloads: Bool
    public var trackers: Set<Tracker>
    public var publicMeta: Bool
    /// Taking a title off the row also forgets its place at the trackers.
    public var clearsTrackers: Bool

    /// `apart`: the row is kept private to the profile, so nothing shared feeds it.
    public init(settings: JSON.Object?, apart: Bool) {
        func flag(_ key: String, _ standard: Bool) -> Bool { settings?.bool(key) ?? standard }
        let sources = settings?.object("cwSources")
        advances = flag("cwAdvanceNext", true)
        hidesCaughtUp = flag("cwHideCaughtUp", true)
        counts = settings?.string("animeCwEnd") == "timer"
        playsUnreleased = flag("cwPlayUnreleased", true)
        animeApart = flag("animeOnlyInAnimeRoom", true)
        library = apart || sources?.bool("library") ?? true
        downloads = sources?.bool("local") ?? true
        trackers = apart ? [] : Set([(Tracker.trakt, "trakt"), (.simkl, "simkl")].filter { sources?.bool($0.1) == true }.map(\.0))
        publicMeta = !apart && sources?.bool("publicmetadb") == true
        clearsTrackers = !apart && flag("cwClearProviderProgress", false)
    }
}

/// What becomes of a show's card when its episode is done.
public enum AfterEpisode: Hashable, Sendable {
    case stays, moves(Video), waits(Video?), leaves
}

extension ContinueRules {
    /// `watched` and `hidden` are "season:episode" keys; `episodes` the show's whole list.
    public func after(_ item: LibItem, episodes: [Video], watched: Set<String>, hidden: Set<String> = [], clock: BrowseClock, anime: Bool) -> AfterEpisode {
        let at = item.state?.videoId, coords = seasonEpisode(item.id, at)
        let season = item.state?.season ?? coords?.season, number = item.state?.episode ?? coords?.episode
        let list = episodes.filter { season == 0 ? $0.season == 0 : $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        guard !list.isEmpty else { return .stays }
        guard let i = list.firstIndex(where: { $0.id == at }) ?? list.firstIndex(where: { $0.season == season && $0.episode == number }) else {
            return counts ? .waits(nil) : .leaves
        }
        let later = list[(i + 1)...].filter { !hidden.contains($0.key) }
        var next = later.first { !watched.contains($0.key) }
        // Watched ahead into a later season: the one right after is still the next.
        if let n = next, let direct = later.first, n.season > direct.season { next = direct }
        guard let next else { return counts && !hidesCaughtUp ? .waits(nil) : .leaves }
        let now = clock.now(), day = next.released.map { EpisodeDates.out($0, clock) } ?? 0
        // A season nobody has given a date yet is only a placeholder.
        if day <= 0, !anime, next.season > list[i].season { return .leaves }
        // Anime lists often leave dates out: one before an episode that is out, is out too.
        let lastOut = list.lastIndex { let d = $0.released.map { EpisodeDates.out($0, clock) } ?? 0; return d > 0 && d <= now }
        let out = day > 0 ? day <= now : !anime || (lastOut ?? -1) >= list.firstIndex(of: next)!
        if out { return .moves(next) }
        if counts { return .waits(next) }
        return hidesCaughtUp ? .leaves : .stays
    }
}

/// A title left part-way at a tracker (lib/trakt/playback.ts, lib/simkl/playback.ts).
public struct TrackerPlace: Hashable, Sendable {
    public var item: LibItem
    /// Nil: PublicMetaDB.
    public var tracker: Tracker?
    /// The tracker's own name for the place, to forget it by.
    public var place: String?
    public var alternates: [String] = []
    public var anime = false

    public static let publicMeta = "publicmetadb"
    /// As the card keeps it.
    public var from: String { tracker?.rawValue ?? Self.publicMeta }
}

public enum TrackerPlaces {
    static let lengths = (film: 6_300_000, episode: 2_640_000)

    public static func trakt(_ answer: JSON?) -> [TrackerPlace] {
        var seen = Set<String>()
        return (answer?.array ?? []).compactMap { raw -> TrackerPlace? in
            guard let o = raw.object else { return nil }
            let share = min(100, max(0, o.double("progress") ?? 0))
            guard share > 0, share <= 99.9 else { return nil }
            let film = o.object("episode") == nil ? o.object("movie") : nil
            guard let node = film ?? o.object("show"), let ids = node.object("ids") else { return nil }
            let imdb = ids.string("imdb").map { $0.trimmed.lowercased() }.flatMap { isImdb($0) ? $0 : nil }
            let tmdb = number(ids["tmdb"]).map { film != nil ? "tmdb:movie:\($0)" : "tmdb:tv:\($0)" }
            guard let id = imdb ?? tmdb else { return nil }
            let ep = film == nil ? o.object("episode") : nil
            let item = item(id, film: film != nil, node, share, o.string("paused_at"), season: ep?.int("season"), episode: ep?.int("number") ?? ep?.int("episode"))
            guard seen.insert("\(id)|\(item.state?.season ?? -1)|\(item.state?.episode ?? -1)").inserted else { return nil }
            return TrackerPlace(item: item, tracker: .trakt, place: number(o["id"]), alternates: [imdb, tmdb].compactMap { $0 }.filter { $0 != id })
        }
    }

    public static func simkl(_ answer: JSON?) -> [TrackerPlace] {
        (answer?.array ?? []).compactMap { raw in
            guard let o = raw.object else { return nil }
            let share = min(100, max(0, o.double("progress") ?? 0))
            guard share >= 1, share <= 98 else { return nil }
            let when = o.string("paused_at") ?? o.string("watched_at"), place = number(o["id"])
            let ep = o.object("episode"), show = o.object("show"), anime = o.object("anime")
            func made(_ id: String, film: Bool, _ node: JSON.Object, _ s: Int? = nil, _ e: Int? = nil, anime: Bool = false) -> TrackerPlace {
                TrackerPlace(item: item(id, film: film, node, share, when, season: (s ?? 0) > 0 ? s : nil, episode: (e ?? 0) > 0 ? e : nil), tracker: .simkl, place: place, anime: anime)
            }
            func filmId(_ ids: JSON.Object?) -> String? { ids?.string("imdb").flatMap { isImdb($0) ? $0 : nil } ?? number(ids?["tmdb"]).map { "tmdb:movie:\($0)" } }
            if let film = o.object("movie") { return filmId(film.object("ids")).map { made($0, film: true, film) } }
            if show == nil, ep == nil, let anime, let id = filmId(anime.object("ids")) { return made(id, film: true, anime, anime: true) }
            guard let node = show ?? anime, let ids = node.object("ids") else { return nil }
            let isAnime = show == nil
            let own = isAnime ? ["kitsu", "mal", "anilist"].lazy.compactMap { k in number(ids[k]).map { "\(k):\($0)" } }.first : nil
            // A season-bound anime number doesn't belong with the whole show's id unless it was mapped.
            let mapped = isAnime && own == nil
            let general = ids.string("imdb").flatMap { isImdb($0) ? $0 : nil } ?? number(ids["tmdb"]).map { "tmdb:tv:\($0)" }
            guard let id = own ?? general ?? ["mal", "kitsu"].lazy.compactMap({ k in number(ids[k]).map { "\(k):\($0)" } }).first else { return nil }
            let s = mapped ? ep?.int("tvdb_season") : ep?.int("season") ?? (isAnime ? 1 : nil)
            let e = mapped ? ep?.int("tvdb_number") : ep?.int("number") ?? ep?.int("episode")
            if mapped, s == nil || e == nil { return nil }
            return made(id, film: false, node, s, e, anime: isAnime)
        }
    }

    /// PublicMetaDB has titles by TMDB's number alone; `imdb` knows the id they go by here (publicmetadb/playback.ts).
    public static func publicMeta(_ places: [PmdbPlace], imdb: (String) -> String?) -> [TrackerPlace] {
        var seen = Set<String>()
        return places.compactMap { p in
            guard let n = p.target.tmdb, n > 0, p.dur > 0, (0.02...0.98).contains(Double(p.pos) / Double(p.dur)) else { return nil }
            let own = p.id(n), id = imdb(own) ?? own, film = p.target.isMovie, when = isoOf(p.at)
            let at = film ? nil : p.target.season.flatMap { s in p.target.episode.map { SeasonEpisode(season: s, episode: $0) } }
            guard seen.insert("\(id)|\(at.map { "\($0.season):\($0.episode)" } ?? "")").inserted else { return nil }
            let item = LibItem(id: id, name: p.title ?? "\(film ? "Movie" : "Series") (\(n))", type: film ? "movie" : "series", poster: p.poster, mtime: when,
                               state: LibState(timeOffset: p.pos, duration: p.dur, videoId: at.map { "\(id):\($0.season):\($0.episode)" } ?? (film ? id : nil), season: at?.season, episode: at?.episode, lastWatched: when))
            return TrackerPlace(item: item, tracker: nil, place: p.id, alternates: id == own ? [] : [own])
        }
    }

    /// The trackers' places laid into the profile's own: the newer of two for one title counts.
    /// `finished` says what is over; `gone` what was taken off the row, and when.
    public static func merged(_ own: [LibItem], _ places: [TrackerPlace], gone: [String: Int], finished: (LibItem) -> Bool) -> [(item: LibItem, from: TrackerPlace?)] {
        var out: [(item: LibItem, from: TrackerPlace?)] = own.map { ($0, nil) }
        for p in places where !finished(p.item) && (gone[p.item.id] ?? -1) < activity(p.item) {
            let ids = Set([p.item.id] + p.alternates)
            guard let i = out.firstIndex(where: { ids.contains($0.item.id) }) else { out.append((p.item, p)); continue }
            guard activity(p.item) > activity(out[i].item) else { continue }
            // The title keeps the name, picture and id it has here.
            var item = out[i].item
            item.state = p.item.state
            item.mtime = p.item.mtime
            if item.id != p.item.id, let s = p.item.state?.season, let e = p.item.state?.episode { item.state?.videoId = "\(item.id):\(s):\(e)" }
            out[i] = (item, p)
        }
        return out.enumerated().sorted { (activity($1.element.item), $0.offset) < (activity($0.element.item), $1.offset) }.map(\.element)
    }

    public static func activity(_ i: LibItem) -> Int {
        let last = i.state?.lastWatched.map(isoMs) ?? 0
        return last > 0 ? last : i.mtimeMs
    }

    private static func item(_ id: String, film: Bool, _ node: JSON.Object, _ share: Double, _ when: String?, season: Int?, episode: Int?) -> LibItem {
        let length = film ? lengths.film : lengths.episode, when = when ?? "1970-01-01T00:00:00.000Z"
        let placed = !film && (season ?? -1) >= 0 && (episode ?? -1) >= 0
        return LibItem(id: id, name: node.string("title") ?? "Untitled", type: film ? "movie" : "series",
                       poster: isImdb(id) ? "https://images.metahub.space/poster/small/\(id)/img" : nil, mtime: when,
                       state: LibState(timeOffset: Int((share / 100 * Double(length)).rounded()), duration: length, videoId: placed ? "\(id):\(season!):\(episode!)" : film ? id : nil,
                                       season: placed ? season : nil, episode: placed ? episode : nil, lastWatched: when))
    }

    private static func isImdb(_ s: String) -> Bool { s.hasPrefix("tt") && s.count > 2 && s.dropFirst(2).allSatisfy { $0.isASCII && $0.isNumber } }
    private static func number(_ v: JSON?) -> String? { v?.string ?? v?.looseInt.map(String.init) }
}

extension Trackers {
    /// What the profile has part-watched at Trakt or Simkl; nil where it couldn't be asked.
    public func places(_ profile: String, _ t: Tracker) async -> [TrackerPlace]? {
        guard session(profile, t) != nil else { return [] }
        switch t {
        case .trakt: return (try? await ask(profile, .trakt, "GET", "/sync/playback?limit=40")).map(TrackerPlaces.trakt)
        case .simkl: return (try? await ask(profile, .simkl, "GET", "/sync/playback?hide_watched=true&limit=40")).map(TrackerPlaces.simkl)
        default: return []
        }
    }

    /// Forgets one place. History, ratings and lists stay as they are.
    public func forget(_ profile: String, _ place: TrackerPlace) async {
        guard let tracker = place.tracker, let id = place.place?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        _ = try? await ask(profile, tracker, "DELETE", "/sync/playback/\(id)")
    }
}

/// Tracker places taken off the row: they stay away until the title is played again.
public struct TrackerDismissals {
    private let store: any Store
    private let key: String

    public init(_ store: any Store, profile: String) { self.store = store; key = "harbor.cwtrackers.\(profile)" }

    public var all: [String: Int] {
        (store.string(key).flatMap { try? JSON(parsing: $0) }?.object).map { (o: JSON.Object) in Dictionary(o.map { ($0.key, $0.value.millis ?? 0) }, uniquingKeysWith: max) } ?? [:]
    }

    public func add(_ ids: [String], now: Int) {
        var next = all
        for id in ids { next[id] = now }
        let kept = next.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(300)
        store.set(JSON.object(JSON.Object(kept.map { ($0.key, JSON($0.value)) })).serialized, for: key)
    }
}
