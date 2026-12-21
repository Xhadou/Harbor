import Foundation

/// A run of episodes of one season that a release name states, as `S01E02E03` or `1x02-03` do.
public struct EpisodeSpan: Sendable, Hashable {
    public var season: Int
    public var episode: Int
    public var episodeEnd: Int

    public init(season: Int, episode: Int, episodeEnd: Int) {
        self.season = season
        self.episode = episode
        self.episodeEnd = episodeEnd
    }

    // Only explicit, same-season notation is read. Bare numbers and cross-season ranges are not reliable
    // enough to choose a source by.
    private static let rangeOfSeasons = JSRegex(
        #"(?:^|[^a-z0-9])s\d{1,3}[ ._-]*e\d{1,4}\s*-\s*s\d{1,3}[ ._-]*e\d{1,4}(?!\d)"#, "i")
    private static let spanPatterns = [
        JSRegex(#"(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})[ ._-]*e(\d{1,4})(?!\d)"#, "i"),
        JSRegex(#"(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})\s*-\s*e(\d{1,4})(?!\d)"#, "i"),
        JSRegex(#"(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})\s*-\s*(\d{1,4})(?!\d)"#, "i"),
        JSRegex(#"(?:^|[^a-z0-9])(\d{1,3})x(\d{1,4})\s*-\s*(\d{1,4})(?!\d)"#, "i"),
    ]
    private static let singlePatterns = [
        JSRegex(#"(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})(?!\d)"#, "i"),
        JSRegex(#"(?:^|[^a-z0-9])(\d{1,3})x(\d{1,4})(?!\d)"#, "i"),
        JSRegex(#"(?:^|[^a-z0-9])season[ ._-]*(\d{1,3})[ ._-]*(?:episode|ep)[ ._-]*(\d{1,4})(?!\d)"#, "i"),
    ]

    private static func number(_ h: JSHaystack, _ m: JSMatch, _ g: Int) -> Int {
        Int(JS.parseInt(h.units[m.range(g)!]) ?? 0)
    }

    static func parse(_ h: JSHaystack) -> EpisodeSpan? {
        if rangeOfSeasons.test(h) { return nil }
        for p in spanPatterns {
            guard let m = p.firstMatch(h) else { continue }
            let season = number(h, m, 1), episode = number(h, m, 2), end = number(h, m, 3)
            if season > 0, episode > 0, end == episode + 1 { return EpisodeSpan(season: season, episode: episode, episodeEnd: end) }
            return nil
        }
        for p in singlePatterns {
            guard let m = p.firstMatch(h) else { continue }
            let season = number(h, m, 1), episode = number(h, m, 2)
            if season > 0, episode > 0 { return EpisodeSpan(season: season, episode: episode, episodeEnd: episode) }
        }
        return nil
    }

    public static func parse(_ text: String) -> EpisodeSpan? { parse(JSHaystack(text)) }

    public func contains(season: Int, episode: Int) -> Bool {
        self.season == season && episode >= self.episode && episode <= episodeEnd
    }

    /// `S01E02` or `S01E02–E04`.
    public var label: String {
        func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return "S\(pad(season))E\(pad(episode))" + (episodeEnd > episode ? "\u{2013}E\(pad(episodeEnd))" : "")
    }
}
