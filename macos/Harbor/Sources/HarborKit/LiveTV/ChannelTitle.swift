import Foundation

/// A channel that shows one film or show all day, as its name tells (channel-title.ts, channel-hydration.ts).
public enum ChannelTitle {
    private static let countries = ["US", "USA", "UK", "GB", "CA", "AU", "NZ", "IE", "FR", "DE", "IT", "ES", "PT", "BR", "MX", "NL", "SE", "NO", "DK", "FI", "PL", "RU", "TR", "JP", "KR", "CN", "IN", "AR", "EN", "AM", "EU", "LATAM", "LATINO"].joined(separator: "|")
    private static let noise: Set = ["tv", "network", "channel", "stream", "live", "ppv", "vip", "backup", "primary", "main", "alt", "gold", "plus", "premium", "free"]
    private static let skips = ["NEWS", "SPORT", "WEATHER", "RADIO", "MUSIC", "EVENT", "MATCH", "GAME", "LIVE"]
    private static let brands: Set = ["discovery", "paramount", "legend", "history", "national", "geographic", "cinema", "cinemax", "showtime", "starz", "bravo", "syfy", "universal", "disney", "nickelodeon", "cartoon", "comedy", "drama", "action", "family", "kids",
                                      "movies", "movie", "series", "hits", "classics", "westerns", "horror", "thriller", "romance", "documentary", "entertainment", "max", "epic", "pluto", "peacock", "crackle", "tubi", "roku", "fandango"]

    /// What to look for, and whether an episode's number says it is a show.
    public static func query(_ name: String) -> (words: String, series: Bool)? {
        let raw = name.trimmed
        var s = raw
        if let i = s.lastIndex(of: "|"), i > s.startIndex, s.index(after: i) < s.endIndex { s = String(s[s.index(after: i)...]).trimmed }
        if let r = s.range(of: " - ", options: .backwards), r.lowerBound > s.startIndex, case let after = String(s[r.upperBound...]).trimmed, after.count >= 3 { s = after }
        let series = s.contains(/(?i)\bS\d{1,3}E\d{1,3}\b/)
        s = s.replacing(/(?i)\bS\d{1,3}E\d{1,3}\b/, with: "", maxReplacements: 1).replacing(/(?i)\bS\d{1,3}\b/, with: "", maxReplacements: 1)
            .replacing(/(?i)\b\d{2,4}p\b/, with: "").replacing(/\b24\/7\b/, with: "").replacing(/(?i)\b(?:HD|FHD|UHD|4K|SD|HEVC|265|264|1080|720)\b/, with: "").trimmed
        s = s.replacingOccurrences(of: "^(?:\(countries))\\s*[:\\-|]\\s*", with: "", options: [.regularExpression, .caseInsensitive]).replacing(/[#*_~`<>]+/, with: " ")
        let words = s.lowercased().split(whereSeparator: \.isWhitespace).filter { !noise.contains(String($0)) }.joined(separator: " "), upper = raw.uppercased()
        guard words.count >= 3, !skips.contains(where: upper.contains) else { return nil }
        return (words, series)
    }

    /// News, sport and the like are no titles.
    static func isLikely(_ c: LiveChannel) -> Bool { !"\(c.group ?? "") \(c.name)".uppercased().contains(/\b(?:NEWS|SPORTS?|TALK|RADIO|MUSIC|EVENTS?|WEATHER|DEPORTES?)\b/) }

    /// Only a title of exactly that name counts, and not one that is a station's.
    static func best(_ list: [Meta], _ query: String) -> Meta? {
        let words = query.split(separator: " ").map(String.init)
        guard query.count >= 4, !(words.count == 1 && query.count < 8), !words.allSatisfy(brands.contains) else { return nil }
        return list.first { $0.name.lowercased().trimmed == query }
    }

    public static func find(_ c: LiveChannel, _ http: HTTPClient) async -> Meta? {
        guard isLikely(c), let (words, _) = query(c.name), best([Meta(id: "", type: "", name: words)], words) != nil else { return nil }
        for type in ["series", "movie"] {
            let all = ((try? await http.getObject("\(Stremio.cinemeta)/catalog/\(type)/top/search=\(words.queryEncoded).json"))?["metas"]?.array ?? []).compactMap { Meta(json: $0) }
            if let hit = best(all, words) { return hit }
        }
        return nil
    }
}
