import Foundation

/// The parts of the anime identity rules that need no network: telling which episode a source is for.
public enum AnimeCore {
    private static func normalize(_ value: String) -> String {
        let rx = normalizer
        let u = StreamParser.replaceAll(rx, Array(JS.lowercased(value).utf16), with: [0x20])
        return String(decoding: u, as: UTF16.self)
    }

    private static let normalizer = JSRegex(#"[^a-z0-9]+"#, "g")
    private static let entryParts = [
        JSRegex(#"\bphantom blood\b"#), JSRegex(#"\bbattle tendency\b"#), JSRegex(#"\bstardust crusaders\b"#),
        JSRegex(#"\b(?:diamond is unbreakable|diamond wa kudakenai)\b"#), JSRegex(#"\b(?:golden wind|ougon no kaze|vento aureo)\b"#),
        JSRegex(#"\bstone ocean\b"#), JSRegex(#"\bsteel ball run\b"#),
    ]

    private static func conflictingEntryTitle(_ text: String, _ expected: [String]?) -> Bool {
        let wanted = (expected ?? []).map(normalize)
        let targets = entryParts.indices.filter { i in wanted.contains { entryParts[i].test($0) } }
        if targets.isEmpty { return false }
        let actual = normalize(text)
        return entryParts.indices.contains { entryParts[$0].test(actual) && !targets.contains($0) }
    }

    private static let splitPartNames: [Int: JSRegex] = [
        2: JSRegex(#"\b(?:the separation|ketsubetsu tan)\b"#),
        3: JSRegex(#"\b(?:the conflict|soukoku tan)\b"#),
        4: JSRegex(#"\b(?:the calamity|kashin tan)\b"#),
    ]

    private static func matchesSplitPart(_ text: String, _ part: Int) -> Bool {
        let normalized = normalize(text)
        if splitPartNames[part]?.test(normalized) == true { return true }
        return JSRegex("\\b(?:part|cour|season)\\s*\(part)\\b").test(normalized)
    }

    /// Splits sources around the episode asked for. Only those with a concrete token for another episode are
    /// dropped; packs, batches and names without an episode pass, since they may hold the one wanted. `valid`
    /// can hold an entry-relative number and a provider alias, so either numbering is kept.
    public static func partitionByExactEpisode(
        _ streams: [ParsedStream], valid: Set<Double>, coordinates: [(Double, Double)]? = nil, splitPart: Int? = nil,
        entryTitles: [String]? = nil
    ) -> (keep: [ParsedStream], drop: [ParsedStream]) {
        var keep: [ParsedStream] = [], drop: [ParsedStream] = []
        for s in streams {
            let text = "\(s.stream.hintedFilename ?? "") \(s.title ?? "") \(s.description ?? "")"
            let partEvidence = splitPart == nil || splitPart == 1 || matchesSplitPart(text, splitPart!)
            let ambiguousRelative = (splitPart ?? 0) > 1 && s.season == nil && s.episode != nil
                && coordinates?.first.map({ Double(s.episode!) == $0.1 }) == true && !partEvidence
            let wrongEntry = conflictingEntryTitle(text, entryTitles)
            let wrongSeason = s.season != nil && coordinates != nil && !coordinates!.contains { $0.0 == Double(s.season!) }
            let wrongPair = s.season != nil && s.episode != nil && coordinates != nil
                && !coordinates!.contains { $0.0 == Double(s.season!) && $0.1 == Double(s.episode!) }
            if wrongEntry || ambiguousRelative || wrongSeason || wrongPair
                || (!s.seasonPack && s.episode != nil && !valid.contains(Double(s.episode!)))
            {
                drop.append(s)
            } else {
                keep.append(s)
            }
        }
        return (keep, drop)
    }

    private static let scopedId = JSRegex(#"^(?:kitsu|mal):\d+:(\d+)$"#)

    public static func absoluteFromScopedId(_ id: String?) -> Double? {
        let h = JSHaystack(id ?? "")
        guard let m = scopedId.firstMatch(h) else { return nil }
        return JS.parseInt(h.units[m.range(1)!])
    }

    private static let splitPartSeason: [Double: Int] = [43078: 1, 46903: 2, 48015: 3, 49444: 4]
    private static let kitsuScoped = JSRegex(#"^kitsu:(\d+):(\d+)$"#)

    public static func splitFranchiseDisplaySeason(_ kitsuId: Double?) -> Int? {
        guard let kitsuId, kitsuId.isFinite else { return nil }
        return splitPartSeason[kitsuId]
    }

    /// TYBW's cour, TYBW-continuous and whole-Bleach numbers are distinct spaces.
    public static func splitStreamCoordinates(_ streamId: String?) -> (coordinates: [(Double, Double)], absoluteNumbers: [Double])? {
        let h = JSHaystack(streamId ?? "")
        guard let m = kitsuScoped.firstMatch(h) else { return nil }
        guard let season = splitFranchiseDisplaySeason(JS.parseInt(h.units[m.range(1)!])),
            let episode = JS.parseInt(h.units[m.range(2)!]), episode >= 1
        else { return nil }
        let offset = [0.0, 13, 26, 40][season - 1]
        let tybw = offset + episode
        return ([(Double(season), episode), (17, tybw)], [tybw, 366 + tybw])
    }

    /// Provider coordinate pairs to try, the IMDb-aligned one first.
    public static func coordPairs(season: Double?, episode: Double?, imdbSeason: Double?, imdbEpisode: Double?) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        func push(_ s: Double?, _ e: Double?) {
            guard let s, let e, s.isFinite, e.isFinite, s >= 1, e >= 1 else { return }
            if !out.contains(where: { $0.0 == s && $0.1 == e }) { out.append((s, e)) }
        }
        push(imdbSeason, imdbEpisode)
        push(season, episode)
        return out
    }
}
