import Foundation

/// What an addon is for, and which others are like it (addons-store/store.ts, recommend.ts).
public enum AddonKind: String, Sendable, CaseIterable {
    case adult, anime, liveTv = "live-tv", sports, subtitles, streams, metadata, tools

    private static let animeWords = JSRegex(#"\banime\b|\bkitsu\b|\bmal\b|\bjikan\b|\bmyanimelist\b|\banidb\b|\banilist\b|\bmanga\b"#, "i")
    private static let sportsWords = JSRegex(
        #"\bsports?\b|\bnfl\b|\bnba\b|\bnhl\b|\bmlb\b|\bsoccer\b|\bfootball\b|\bf1\b|\bformula\s*1\b|\bcricket\b|\bbasketball\b|\bufc\b|\bmma\b|\bwwe\b|\bdazn\b|\besports?\b|\bsporttv\b|\bdaddylive\b"#, "i")
    private static let liveWords = JSRegex(#"\biptv\b|\blive\s*tv\b|\bchannel\b|\bm3u\b|\bplutotv\b|\bpluto\.tv\b|\busatv\b|\bota\b|\bbroadcast\b"#, "i")

    public init(_ a: JSON.Object) {
        let m = a.object("manifest") ?? JSON.Object()
        guard !AddonManager.isAdult(a) else { self = .adult; return }
        guard !m.isEmpty else { self = .tools; return }
        let text = [m.text("name"), m.text("description"), m.text("id"), AddonManager.urlOf(a)].map { $0 ?? "" }.joined(separator: " ").lowercased()
        let types = m.strings("types") ?? [], ids = m.strings("idPrefixes") ?? [], has = Set(AddonManager.resources(a))
        let titles = has.contains("catalog") || has.contains("meta")
        if titles || has.contains("stream"),
           ids.contains(where: { $0.hasPrefix("kitsu") || $0.hasPrefix("mal") || $0.hasPrefix("anidb") }) || Self.animeWords.test(text) {
            self = .anime
        } else if Self.liveWords.test(text) || types.contains("tv") || types.contains("channel") {
            self = .liveTv
        } else if Self.sportsWords.test(text) {
            self = .sports
        } else if has.contains("subtitles") {
            self = .subtitles
        } else if has.contains("stream") {
            self = .streams
        } else {
            self = titles ? .metadata : .tools
        }
    }
}

extension AddonManager {
    /// The names of what it answers for.
    public static func resources(_ a: JSON.Object) -> [String] {
        (a.object("manifest")?.array("resources") ?? []).compactMap { $0.string ?? $0.object?.text("name") }
    }

    public static func isAdult(_ a: JSON.Object) -> Bool {
        let m = a.object("manifest")
        return m?.object("behaviorHints")?["adult"]?.bool == true || AdultText.matches(m?.text("id"), m?.text("name"))
    }

    /// Two that every Stremio account has and that nobody manages.
    public static func isAlwaysHidden(_ a: JSON.Object) -> Bool { idOf(a).map { ["org.stremio.opensubtitles", "com.opensubtitles.v3"].contains($0) } ?? false }
}

/// Addons like the one looked at, and others for a profile's taste.
public enum AddonAdvice {
    private static let extras = [
        JSRegex(#"\[[^\]]*\]"#), JSRegex(#"\|.*$"#),
        JSRegex(#"\b(rd|tb|ad|premiumize|debrid|elfhosted|community|official|free|paid|sponsored|by\s+\S+)\b"#),
    ]

    /// A name without what its hosts add to it, so one addon on three hosts counts once.
    public static func plainName(_ name: String?) -> String {
        let s = extras.reduce((name ?? "").lowercased()) { text, r in
            let h = JSHaystack(text)
            var out = "", at = 0
            for m in r.allMatches(h) { if let g = m.range() { out += h.string(at..<g.lowerBound); at = g.upperBound } }
            return out + h.string(at..<text.utf16.count)
        }
        return s.filter { $0.isASCII && ($0.isLowercase || $0.isNumber) }
    }

    private static func key(_ a: JSON.Object) -> String { AddonManager.idOf(a) ?? AddonManager.urlOf(a) ?? "" }

    private static func distinct(_ list: [JSON.Object]) -> [JSON.Object] {
        var seen = Set<String>()
        return list.filter { a in
            let n = plainName(a.object("manifest")?.text("name"))
            return seen.insert(n.isEmpty ? key(a) : n).inserted
        }
    }

    private static func ranked(_ list: [JSON.Object], _ score: (JSON.Object) -> Int) -> [JSON.Object] {
        list.map { ($0, score($0)) }.enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.map(\.element.0)
    }

    private static func others(_ target: JSON.Object, _ all: [JSON.Object]) -> [JSON.Object] {
        let me = key(target), name = plainName(target.object("manifest")?.text("name")), adult = AddonManager.isAdult(target)
        return all.filter { a in
            a.object("manifest") != nil && key(a) != me && AddonManager.isAdult(a) == adult && (name.isEmpty || plainName(a.object("manifest")?.text("name")) != name)
        }
    }

    public static func related(_ target: JSON.Object, _ all: [JSON.Object], limit: Int = 8) -> [JSON.Object] {
        let kind = AddonKind(target), types = Set(target.object("manifest")?.strings("types") ?? []), gives = Set(AddonManager.resources(target))
        let near = others(target, all).map { ($0, AddonKind($0) == kind) }
        func score(_ a: JSON.Object) -> Int {
            (a.object("manifest")?.strings("types") ?? []).count { types.contains($0) } * 4 + AddonManager.resources(a).count { gives.contains($0) } * 3
        }
        let same = distinct(ranked(near.filter(\.1).map(\.0), score))
        if same.count >= limit { return Array(same.prefix(limit)) }
        return Array(distinct(same + ranked(near.filter { !$0.1 }.map(\.0), score)).prefix(limit))
    }

    public static func recommended(_ target: JSON.Object, _ all: [JSON.Object], installed: Set<String>, except: Set<String>, limit: Int = 8) -> [JSON.Object] {
        let taste = Set(all.filter { installed.contains(key($0)) }.map(AddonKind.init)), kind = AddonKind(target)
        let left = others(target, all).filter { !installed.contains(key($0)) && !except.contains(key($0)) }
        return Array(distinct(ranked(left) { a in
            let k = AddonKind(a)
            return (taste.contains(k) ? 30 : 0) + (k == kind ? 20 : 0)
        }).prefix(limit))
    }
}
