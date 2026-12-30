import Foundation

// A show's episodes beyond what its addon lists: TMDB's words, stills and running times, the scores,
// story arcs and TheTVDB's orders (series-episodes.tsx and what it is made of).

/// What a source says of one episode.
public struct EpisodeNote: Codable, Hashable, Sendable {
    public var name: String?
    public var overview: String?
    public var still: String?
    public var aired: String?
    public var runtime: Int?
    /// TMDB's own score, shown where IMDb has none.
    public var vote: Double?

    public init(name: String? = nil, overview: String? = nil, still: String? = nil, aired: String? = nil, runtime: Int? = nil, vote: Double? = nil) {
        self.name = name; self.overview = overview; self.still = still; self.aired = aired; self.runtime = runtime; self.vote = vote
    }
}

public enum EpisodeWords {
    /// "TBA" and its like, which stand in until there is a name.
    static func isPlaceholder(_ s: String) -> Bool { s.trimmed.prefixMatch(of: /(?i)(tba|tbd|tbc|n\/?a|unknown|to be announced|to be determined)\b/) != nil }
    /// "Episode 5" is no name.
    static func isGeneric(_ s: String) -> Bool { s.trimmed.wholeMatch(of: /(?i)(episode|ep\.?|folge|épisode|episodio|episódio|#|第)\s*\d+(\s*(話|集|回))?/) != nil }

    /// TheTVDB's rule, which takes "Episode 5" for a name.
    static func first(_ all: [String?]) -> String? { best(all) }

    /// The first that says something; what stands in for one only where nothing does.
    static func best(_ all: [String?], name: Bool = false) -> String? {
        let some = all.compactMap { $0?.trimmed.nilIfBlank }
        return some.first { !isPlaceholder($0) && !(name && isGeneric($0)) } ?? some.first
    }
}

extension Video {
    /// The episode in the words of whoever knows it best. `own`: only its addon's count.
    public func noted(_ n: EpisodeNote?, own: Bool = false) -> Video {
        guard let n else { return self }
        var v = self
        let mine = title ?? name
        v.title = EpisodeWords.best(own ? [mine, n.name] : [n.name, mine], name: true)
        v.overview = EpisodeWords.best(own ? [overview, n.overview] : [n.overview, overview])
        v.thumbnail = own ? thumbnail ?? n.still : n.still ?? thumbnail
        // A day alone is no time to those who read one.
        v.released = released ?? n.aired.map { $0.count == 10 ? "\($0)T00:00:00.000Z" : $0 }
        return v
    }
}

/// A part of a longer story, as TMDB's users divided the show.
public struct StoryArc: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var episodes: [SeasonEpisode]
}

/// An episode's still at the size it is shown: TMDB and Stremio's art service keep several.
public func episodeStill(_ url: String?, sharp: Bool) -> String? {
    url?.replacing(/(image\.tmdb\.org\/t\/p\/)[^\/]+/) { "\($0.1)\(sharp ? "w780" : "w300")" }
        .replacing(/(episodes\.metahub\.space\/.+)\/w\d+\.jpg$/) { "\($0.1)/\(sharp ? "w780" : "w300").jpg" }
}

public enum EpisodeDates {
    public enum Countdown: Hashable, Sendable {
        case days(Int)
        case time(days: Int, hours: Int, minutes: Int)
    }

    private static func day(_ s: String) -> (year: Int, month: Int, day: Int)? {
        guard let m = s.prefixMatch(of: /(\d{4})-(\d{2})-(\d{2})(?=$|T)/), let y = Int(m.1), let mo = Int(m.2), let d = Int(m.3),
              (1...12).contains(mo), d >= 1, d <= ISODate.daysIn(month: mo, year: y) else { return nil }
        return (y, mo, d)
    }

    /// Whole days from today here; before today it is below zero.
    public static func away(_ s: String?, _ clock: BrowseClock) -> Int? {
        guard let s, let d = day(s) else { return nil }
        let w = clock.wall()
        return ISODate.days(year: d.year, month: d.month, day: d.day) - ISODate.days(year: w.year, month: w.month, day: w.day)
    }

    public static func isUpcoming(_ s: String?, _ clock: BrowseClock) -> Bool { (away(s, clock) ?? 0) > 0 }
    /// Out for three days at most.
    public static func isNew(_ s: String?, _ clock: BrowseClock) -> Bool { away(s, clock).map { (-3...0).contains($0) } ?? false }

    /// Midnight UTC stands for a day alone, and a time without its zone for nothing more than that.
    private static func isExact(_ s: String) -> Bool {
        s.firstMatch(of: /(?i)T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})$/) != nil && s.firstMatch(of: /(?i)T00:00(:00(\.0+)?)?Z$/) == nil
    }

    /// The moment it is out, 0 where none is known. A day alone begins at midnight here.
    public static func out(_ s: String, _ clock: BrowseClock) -> Int {
        guard !isExact(s), let d = day(s) else { return isoMs(s) }
        return clock.start(year: d.year, month: d.month, day: d.day)
    }

    /// The same of an episode; nil where nobody has said.
    static func out(_ v: Video, _ zone: TimeZone) -> Int? {
        v.released.map { out($0, BrowseClock(zone: zone)) }.flatMap { $0 > 0 ? $0 : nil }
    }

    /// How long until it is out (episode-release-countdown.ts).
    public static func countdown(_ s: String?, _ clock: BrowseClock) -> Countdown? {
        guard let s, day(s) != nil else { return nil }
        if isExact(s) {
            // A time without seconds is one all the same.
            let whole = s.replacing(/T(\d{2}:\d{2})(?=Z|[+-])/) { "T\($0.1):00" }
            guard let at = ISODate.instantMs(whole), at > clock.now() else { return nil }
            let mins = (at - clock.now() + 59_999) / 60_000
            return .time(days: mins / 1440, hours: mins % 1440 / 60, minutes: mins % 60)
        }
        return away(s, clock).flatMap { $0 > 0 ? .days($0) : nil }
    }
}

public enum EpisodeRules {
    /// Across all seasons, by number ("s2e4"), name or story (episode-search.ts). Specials stay out.
    public static func matching(_ videos: [Video], _ query: String) -> [Video] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return [] }
        return videos.filter { v in
            v.season >= 1 && [v.name, v.title, v.overview, String(v.episode), "s\(v.season)e\(v.episode)"].contains { $0?.lowercased().contains(q) ?? false }
        }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    /// Any that is out; any at all where none is.
    public static func random(_ videos: [Video], now: Int, zone: TimeZone = .current, pick: (Int) -> Int = { Int.random(in: 0..<$0) }) -> Video? {
        let all = videos.filter { $0.season >= 1 }, out = Set(releasedEpisodes(all, now: now, zone: zone))
        let pool = out.isEmpty ? all : all.filter { out.contains(SeasonEpisode(season: $0.season, episode: $0.episode)) }
        return pool.isEmpty ? nil : pool[pick(pool.count)]
    }

    /// Everything that is out up to and with this one; for a special, only the specials.
    public static func upTo(_ v: Video, in videos: [Video], now: Int, zone: TimeZone = .current) -> [SeasonEpisode] {
        var seen = Set<SeasonEpisode>()
        return videos.filter { e in
            guard EpisodeDates.out(e, zone).map({ $0 <= now }) ?? true, (v.season == 0) == (e.season == 0) else { return false }
            return (e.season, e.episode) <= (v.season, v.episode)
        }.map { SeasonEpisode(season: $0.season, episode: $0.episode) }.filter { seen.insert($0).inserted }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    /// A season's name says no more than its number.
    public static func isGenericSeason(_ name: String, _ number: Int) -> Bool {
        let t = name.trimmed
        if number == 0, t == "Specials" { return true }
        let m = t.wholeMatch(of: /(?i)(?:season|sezon|saison|staffel|temporada|stagione|musim|mùa|сезон|الموسم|موسم|सीज़न|シーズン|시즌)\s*(\d+)/)?.1
            ?? t.wholeMatch(of: /第\s*(\d+)\s*季/)?.1 ?? t.wholeMatch(of: /(?i)(\d+)\.\s*sezon/)?.1
        return m.flatMap { Int($0) } == number
    }
}

/// The episodes a profile put out of sight (hidden-episodes.ts), for every show in one list.
public struct HiddenEpisodes: Sendable {
    private let store: Store
    private let key: String

    public init(_ store: Store, profile: String) { self.store = store; key = Self.key(profile) }
    static func key(_ profile: String) -> String { "harbor.hiddenepisodes.v1.\(profile)" }

    private var all: [String] { store.string(key).flatMap { try? JSON(parsing: Data($0.utf8)) }?.array?.compactMap(\.string) ?? [] }

    /// "2:4" of each.
    public func of(_ show: String) -> Set<String> {
        Set(all.compactMap { k in
            let p = k.split(on: "|")
            return p.count == 3 && p[0] == show ? "\(p[1]):\(p[2])" : nil
        })
    }

    public func set(_ show: String, _ v: Video, _ hidden: Bool) {
        let k = "\(show)|\(v.season)|\(v.episode)"
        var now = all.filter { $0 != k }
        if hidden { now.append(k) }
        store.set(JSON.array(now.map { .string($0) }).serialized, for: key)
    }
}
