import Foundation

// Episodes out since the viewer last watched a show, as the Mac finds them (new-episodes.ts):
// the shows in Continue Watching, episodes released after the show was last played, within
// 45 days and not in the future, and not already marked watched. Home shows them as a row,
// and a Continue Watching card counts them.
//
// Asking an addon for a show's episodes, and keeping the answer for six hours, is the caller's:
// it is handed in as `episodesOf`.

/// One episode out since the show was last watched.
public struct NewEpisode: Hashable, Sendable {
    public var key: String
    public var seriesId: String
    public var seriesName: String
    public var videoId: String
    public var season: Int
    public var episode: Int
    public var title: String
    public var still: String?
    public var poster: String?
    public var released: Int
}

/// A show's episode list, and the poster its page has.
public struct ShowEpisodes: Sendable {
    public var videos: [Video]
    public var poster: String?

    public init(videos: [Video], poster: String?) { self.videos = videos; self.poster = poster }
}

public enum NewEpisodes {
    public static let recentMs = 45 * 24 * 60 * 60 * 1000
    public static let maxSeries = 40
    public static let maxCards = 60
    public static let soonMs = 30 * 24 * 60 * 60 * 1000
    private static let kept = 600

    /// The new episodes of `items`' shows, newest first. `watched` gives a show's watched
    /// "season:episode" keys from its episode list.
    public static func find(
        _ items: [LibItem], now: Int, zone: TimeZone = .current, episodesOf: @escaping @Sendable (LibItem) async -> ShowEpisodes?, watched: (LibItem, [Video]) -> Set<String>
    ) async -> [NewEpisode] {
        let shows = Array(items.filter { $0.type == "series" && $0.id.startsWith("tt") }.prefix(maxSeries))
        let found = await answers(shows, episodesOf)
        var all: [NewEpisode] = []
        for (item, episodes) in zip(shows, found) {
            guard let since = lastWatchedMs(item), let episodes else { continue }
            let seen = watched(item, episodes.videos)
            for v in episodes.videos {
                guard let rel = EpisodeDates.out(v, zone) else { continue }
                if rel > now || rel <= since || now - rel >= recentMs { continue }
                if v.season == 0 && v.episode == 0 { continue }
                if seen.contains("\(v.season):\(v.episode)") { continue }
                all.append(entry(item, v, rel, episodes))
            }
        }
        var keys = Set<String>()
        let distinct = all.filter { keys.insert($0.key).inserted }
        return Array(distinct.enumerated().sorted { ($1.element.released, $0.offset) < ($0.element.released, $1.offset) }.map(\.element).prefix(maxCards))
    }

    /// Each show's next episode due within `soonMs`, soonest first: Home's "Coming soon", the
    /// TV's form of the Mac's calendar. `shows` are LibItems (Continue Watching, the library).
    public static func upcoming(
        _ shows: [LibItem], now: Int, zone: TimeZone = .current, episodesOf: @escaping @Sendable (LibItem) async -> ShowEpisodes?
    ) async -> [NewEpisode] {
        var ids = Set<String>()
        let eligible = Array(shows.filter { $0.type == "series" && $0.id.startsWith("tt") && ids.insert($0.id).inserted }.prefix(maxSeries))
        let found = await answers(eligible, episodesOf)
        var out: [NewEpisode] = []
        for (item, episodes) in zip(eligible, found) {
            guard let episodes else { continue }
            var next: (Video, Int)?
            for v in episodes.videos where v.season > 0 {
                guard let rel = EpisodeDates.out(v, zone), rel > now, rel - now < soonMs else { continue }
                if next == nil || rel < next!.1 { next = (v, rel) }
            }
            if let (v, rel) = next { out.append(entry(item, v, rel, episodes)) }
        }
        return out.enumerated().sorted { ($0.element.released, $0.offset) < ($1.element.released, $1.offset) }.map(\.element)
    }

    private static func entry(_ item: LibItem, _ v: Video, _ released: Int, _ found: ShowEpisodes) -> NewEpisode {
        NewEpisode(
            key: "\(item.id):\(v.season):\(v.episode)", seriesId: item.id, seriesName: item.name,
            videoId: v.id, season: v.season, episode: v.episode, title: v.label,
            still: v.thumbnail, poster: found.poster ?? item.poster, released: released
        )
    }

    /// Every show's answer, in the shows' order, asked together.
    private static func answers(_ shows: [LibItem], _ episodesOf: @escaping @Sendable (LibItem) async -> ShowEpisodes?) async -> [ShowEpisodes?] {
        await withTaskGroup(of: (Int, ShowEpisodes?).self) { group in
            for (i, item) in shows.enumerated() { group.addTask { (i, await episodesOf(item)) } }
            var out = [ShowEpisodes?](repeating: nil, count: shows.count)
            for await (i, answer) in group { out[i] = answer }
            return out
        }
    }

    /// The profile's dismissed episodes ("tt…:season:episode").
    public static func dismissed(_ store: any Store, owner: String) -> Set<String> {
        Set((store.string("newEpisodesDismissed.\(owner)")?.split(on: "\n") ?? []).filter { !$0.isEmpty })
    }

    public static func dismiss(_ store: any Store, owner: String, keys: [String]) {
        let before = (store.string("newEpisodesDismissed.\(owner)")?.split(on: "\n") ?? []).filter { !$0.isEmpty }
        var seen = Set<String>()
        let all = (before + keys).filter { seen.insert($0).inserted }.suffix(kept)
        store.set(all.joined(separator: "\n"), for: "newEpisodesDismissed.\(owner)")
    }

    /// When an episode comes, in a few words: "Today", "Tomorrow", "Fri", "26 Dec".
    public static func whenDue(_ released: Int, now: Int, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        func day(_ ms: Int) -> Int {
            let offset = timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(ms) / 1000)) * 1000
            return (ms + offset) / 86_400_000
        }
        let days = day(released) - day(now)
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = locale
            f.timeZone = timeZone
            f.dateFormat = pattern
            return f.string(from: Date(timeIntervalSince1970: Double(released) / 1000))
        }
        if days <= 0 { return "Today" }
        if days == 1 { return "Tomorrow" }
        return days < 7 ? format("EEE") : format("d MMM")
    }

    /// When the show was last played: Stremio's lastWatched, else when its item last changed.
    /// How many of a show's episodes came out since it was last watched, of the last 45 days (`useHasNewEpisode`).
    public static func fresh(_ item: LibItem, _ videos: [Video], now: Int, zone: TimeZone = .current) -> Int {
        guard item.type == "series", item.id.startsWith("tt"), let since = lastWatchedMs(item) else { return 0 }
        return videos.count { v in EpisodeDates.out(v, zone).map { $0 <= now && $0 > since && now - $0 < recentMs } ?? false }
    }

    public static func lastWatchedMs(_ item: LibItem) -> Int? {
        let text = item.state?.lastWatched ?? (item.mtime.isEmpty ? nil : item.mtime)
        return text.map(isoMs).flatMap { $0 > 0 ? $0 : nil }
    }
}
