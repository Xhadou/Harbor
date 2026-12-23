import Foundation

// What the app tells the account service by itself: the titles watched lately and how much was
// watched in all (activity-feed.ts, watched-breakdown.ts), and when it is worth telling
// (presence-gate.ts).

/// One title watched, as the service keeps it.
public struct ActivityTold: Hashable, Sendable {
    public var finished: Bool
    public var metaId: String
    public var mediaType: String
    public var title: String
    public var poster: String?
    public var subtitle: String?
    public var at: Int

    static let most = 30

    /// From the history, newest first; of a title the latest that was finished and the latest that wasn't.
    public static func of(_ history: [LibraryEntry]) -> [ActivityTold] {
        var out: [String: ActivityTold] = [:]
        for e in history where !e.id.isBlank && !e.item.name.isBlank && (e.watched || e.progress > 0) {
            guard let at = e.date else { continue }
            let anime = ["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: e.id.lowercased().hasPrefix)
            let a = ActivityTold(finished: e.watched, metaId: e.id, mediaType: anime ? "anime" : e.isMovie ? "movie" : "series", title: e.item.name, poster: e.item.poster,
                                 subtitle: e.episode.map { "S\($0.season) E\($0.episode)" }, at: at)
            let key = "\(a.finished)|\(a.metaId)"
            if out[key].map({ $0.at < at }) ?? true { out[key] = a }
        }
        return Array(out.values.sorted { ($0.at, $0.metaId) > ($1.at, $1.metaId) }.prefix(most))
    }

    /// The same titles in the same order: nothing worth telling again.
    public static func same(_ a: [ActivityTold], _ b: [ActivityTold]) -> Bool { a.map { [$0.metaId, "\($0.finished)"] } == b.map { [$0.metaId, "\($0.finished)"] } }

    var sent: JSON {
        var o: JSON.Object = ["kind": .string(finished ? "finished" : "watched"), "metaId": .string(metaId), "mediaType": .string(mediaType), "title": .string(title), "at": JSON(at)]
        if let poster { o["poster"] = .string(poster) }
        if let subtitle { o["subtitle"] = .string(subtitle) }
        return .object(o)
    }
}

extension WatchedCounts {
    /// Everything the profile has seen, in its library and by its own marks.
    public static func of(library: [LibItem], marks: WatchedMarks, places: [LibItem]) -> WatchedCounts {
        func seen(_ i: LibItem) -> Bool {
            guard let s = i.state else { return false }
            return s.flaggedWatched > 0 || s.timesWatched > 0 || s.watched?.isBlank == false || s.lastWatched.flatMap(ISODate.instantMs) != nil
        }
        var ids = Set(library.filter(seen).map(\.id))
        var movies = Set(library.filter { i in i.type == "movie" && (i.state?.flaggedWatched ?? 0) + (i.state?.timesWatched ?? 0) > 0 }.map(\.id))
        movies.formUnion(marks.movies)
        ids.formUnion(marks.movies)
        ids.formUnion(marks.episodes.compactMap { $0.split(on: "|").first })
        let timed = library.filter { ($0.state?.timeWatched ?? 0) > 0 }, known = Set(timed.map(\.id))
        let counted: Int = timed.reduce(0) { $0 + ($1.state?.timeWatched ?? 0) }
        let reached: Int = places.filter { !known.contains($0.id) }.reduce(0) { $0 + Int(max(0, $1.state?.timeOffset ?? 0)) }
        let ms = counted + reached
        return WatchedCounts(watched: ids.count, movies: movies.count, episodes: marks.episodes.count, minutes: ms / 60_000)
    }

    /// Never less than another device has told: each knows only what it has seen itself.
    public func atLeast(_ o: WatchedCounts) -> WatchedCounts {
        WatchedCounts(watched: max(watched, o.watched), movies: max(movies, o.movies), episodes: max(episodes, o.episodes), minutes: max(minutes, o.minutes))
    }
}

/// Which changes to what is watched reach the service: each new title or pause, and while playing
/// one sign of life every five minutes, as it forgets after ten.
public struct WatchingGate: Sendable {
    static let keepAlive = 5 * 60_000
    private var last: NowWatching?
    private var known = false
    private var sentAt = 0
    private var shared = false
    private var blockedUntil = 0
    public init() {}

    private static func still(_ w: NowWatching?) -> NowWatching? { var w = w; w?.position = nil; w?.positionAt = nil; return w }

    public mutating func check(_ w: NowWatching?, now: Int) -> Bool {
        if now < blockedUntil { return false }
        let next = Self.still(w)
        if w == nil, !shared { last = nil; known = true; return false }
        let changed = !known || next != last
        guard changed || w.map({ !$0.paused && now - sentAt >= Self.keepAlive }) == true else { return false }
        last = next; known = true; sentAt = now
        if w != nil { shared = true }
        return true
    }

    /// It didn't arrive: the next check sends it again, once the wait the service asked for is over.
    public mutating func failed(retryAfter ms: Int?, now: Int) {
        known = false
        if let ms { blockedUntil = max(blockedUntil, now + ms) }
    }

    public func wait(now: Int) -> Int { max(0, blockedUntil - now) }
}

/// Minutes as the page's three units: months, days and hours, or from a year on years, months and days.
public func watchTime(_ minutes: Int) -> [(value: Int, unit: String)] {
    let hours = minutes / 60, days = hours / 24, months = days / 30
    return months < 12 ? [(months, trKey("M")), (days % 30, trKey("D")), (hours % 24, trKey("H"))] : [(months / 12, trKey("Y")), (months % 12, trKey("M")), (days % 30, trKey("D"))]
}
