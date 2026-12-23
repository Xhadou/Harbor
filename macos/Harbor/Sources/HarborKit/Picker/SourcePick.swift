import Foundation

// Harbor's pick from a list of sources and why (play-picker/modern/modern-rules.ts), and what was left out.

public enum PickReason: Sendable, Hashable {
    case playedLast, library([String]), cached([String]), addonCached
    /// The service that would have to fetch it first, if one can.
    case notCached(String?)
    case peers, mostSeeders(Resolution), exactEpisode, batch, hdr([String])
}

/// A service the profile has a key for, as far as the picker is concerned.
public struct PickDebrid: Sendable, Hashable {
    public var slug: DebridSlug, name: String
    /// Whether it can be told to fetch what it does not have.
    public var queues: Bool
    public init(slug: DebridSlug, name: String, queues: Bool) { self.slug = slug; self.name = name; self.queues = queues }
}

public struct WantedEpisode: Sendable, Hashable {
    public var season: Int?, episode: Int, absolute: Int?
    /// An anime is a season by itself, whatever a file calls it.
    public var anySeason: Bool
    public init(season: Int?, episode: Int, absolute: Int? = nil, anySeason: Bool = false) {
        self.season = season; self.episode = episode; self.absolute = absolute; self.anySeason = anySeason
    }
}

public enum SourcePick {
    /// The preferred one when it is in the list, else the first as ranked: of those that play and have not
    /// failed, else of those that play, else a page.
    public static func pick(_ list: [ScoredStream], preferred: ScoredStream?, ranked: [ScoredStream], failed: Set<ScoredStream> = []) -> ScoredStream? {
        let here = Set(list)
        func best(_ fits: (ScoredStream) -> Bool) -> ScoredStream? {
            if let preferred, here.contains(preferred), fits(preferred) { return preferred }
            return ranked.first { here.contains($0) && fits($0) }
        }
        func plays(_ s: ScoredStream) -> Bool { !s.parsed.stream.opensPage }
        return best { plays($0) && !failed.contains($0) } ?? best(plays) ?? best { _ in true }
    }

    /// From facts of the source and never from the ranking's codes; three at most.
    public static func reasons(_ pick: ScoredStream, in list: [ScoredStream], episode: WantedEpisode?, playedLast: Bool,
                               debrids: [PickDebrid], streamsPeers: Bool) -> [PickReason] {
        let last: [PickReason] = playedLast ? [.playedLast] : []
        if pick.parsed.stream.opensPage { return last }
        let own = episode.map { episodeReason(pick.parsed, $0) } ?? pick.parsed.hdrFormat.map { .hdr(SourceTable.hdrNames($0)) }
        let all = [last.first, availability(pick.parsed, debrids, streamsPeers), seeders(pick, list), own]
        return Array(all.compactMap(\.self).prefix(3))
    }

    private static func availability(_ p: ParsedStream, _ debrids: [PickDebrid], _ streamsPeers: Bool) -> PickReason? {
        let library = debrids.filter { p.inLibrary[$0.slug] == true }.map(\.name)
        if !library.isEmpty { return .library(library) }
        let cached = debrids.filter { p.cached[$0.slug] == true }.map(\.name)
        if !cached.isEmpty { return .cached(cached) }
        if SourceTable.isCachedAnywhere(p) { return .addonCached }
        if SourceTable.isReadyLink(p.stream) { return nil }
        if let fetcher = debrids.first(where: \.queues) { return .notCached(fetcher.name) }
        return streamsPeers ? .peers : .notCached(nil)
    }

    private static func seeders(_ pick: ScoredStream, _ list: [ScoredStream]) -> PickReason? {
        let lead = pick.parsed.seeders ?? 0
        guard lead > 0, let resolution = SourceTable.resolution(pick.parsed) else { return nil }
        let rivals = list.filter { $0 != pick && SourceTable.resolution($0.parsed) == resolution }
        return rivals.isEmpty || rivals.contains { ($0.parsed.seeders ?? 0) > lead } ? nil : .mostSeeders(resolution)
    }

    private static func episodeReason(_ p: ParsedStream, _ wanted: WantedEpisode) -> PickReason? {
        if p.seasonPack { return .batch }
        guard let episode = p.episode else { return nil }
        if let end = p.episodeEnd, end > episode { return nil }
        let sameSeason = wanted.anySeason || p.season == nil || wanted.season == nil || p.season == wanted.season
        return episode == wanted.absolute || (episode == wanted.episode && sameSeason) ? .exactEpisode : nil
    }

    /// A row takes its source's newest form; one the search dropped stays, so that it still plays.
    public static func hold<T: Hashable>(_ shown: [T], _ incoming: [T], holding: Bool, id: (T) -> String) -> (rows: [T], changed: Bool) {
        if !holding { return (incoming, false) }
        let shownIds = shown.map(id), incomingIds = incoming.map(id)
        let drawn = Set(shown), still = Set(incoming)
        var fresh: [String: [T]] = [:]
        for (i, row) in incoming.enumerated() where !drawn.contains(row) { fresh[incomingIds[i], default: []].append(row) }
        let rows = shown.enumerated().map { i, row -> T in
            if still.contains(row) || fresh[shownIds[i]]?.isEmpty != false { return row }
            return fresh[shownIds[i]]!.removeFirst()
        }
        return (rows, incomingIds != shownIds)
    }

    /// The same where every row's place counts from the top: what is new goes under the rows, and waits
    /// there for its own place.
    public static func growing<T: Hashable>(_ shown: [T], _ incoming: [T], holding: Bool, id: (T) -> String) -> (rows: [T], changed: Bool) {
        let kept = hold(shown, incoming, holding: holding, id: id)
        guard holding else { return kept }
        let there = Set(shown.map(id)), rows = kept.rows + incoming.filter { !there.contains(id($0)) }
        return (rows, rows.map(id) != incoming.map(id))
    }

    // MARK: What was left out

    /// The words for a reason the checks gave; a reason without any keeps its code.
    public static func label(_ reason: String) -> String {
        for (prefix, label) in [("suspicious-extension:", "sketchy files"), ("cinema-window-", "cam rips"), ("size-too-large-", "oversized"),
                                ("year-mismatch", "year mismatch"), ("season-mismatch", "wrong episode"), ("episode-mismatch", "wrong episode"),
                                ("scam-score-", "scam metadata")] where reason.hasPrefix(prefix) { return label }
        return switch reason {
        case "size-stub": "tiny stubs"
        case "season-pack-no-file-idx": "season packs"
        case "dead-torrent-zero-seeders": "dead torrents"
        case "language-mismatch": "language"
        case "trailer-or-extra": "trailers/extras"
        case "movie-stub-too-small": "stub files"
        case "title-mismatch": "wrong movie"
        default: reason
        }
    }

    public struct LeftOut: Sendable, Hashable { public var label: String; public var count: Int }

    public static func leftOut(_ reasons: [String]) -> [LeftOut] {
        var out: [LeftOut] = []
        for label in reasons.map(label) {
            if let i = out.firstIndex(where: { $0.label == label }) { out[i].count += 1 } else { out.append(LeftOut(label: label, count: 1)) }
        }
        return StreamScoring.stableSorted(out) { Double($1.count - $0.count) }
    }

    /// A film so new that what was found is mostly not it (picker-empty-ladder.tsx).
    public static func stillInCinemas(daysOut: Double?, reasons: [String], found: Int) -> Bool {
        guard let daysOut, daysOut >= -30, daysOut < 90, found > 0 else { return false }
        let trash = reasons.count { r in
            r == "dead-torrent-zero-seeders" || ["cinema-window-", "scam-score-", "size-too-small-", "suspicious-extension:"].contains(where: r.hasPrefix)
        }
        return trash >= max(3, found / 2)
    }
}
