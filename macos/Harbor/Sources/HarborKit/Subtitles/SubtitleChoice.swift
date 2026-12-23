import Foundation

/// An online subtitle in the player's list, with how well it fits the film.
public struct RankedSubtitle: Identifiable, Hashable, Sendable {
    public var subtitle: OnlineSubtitle
    /// 0 to 100; nil where neither says anything of its release.
    public var percent: Int?
    /// Sure enough to be offered as a better match.
    public var sure: Bool
    public var id: String { subtitle.url }
}

public enum SubtitleChoice {
    /// The player's list: the wanted languages first, then by fit (best-match.ts, fetch-into-player.ts).
    public static func ranked(_ all: [OnlineSubtitle], langs: [String], film: ReleaseTags) -> [RankedSubtitle] {
        var seen = Set<String>()
        return all.filter { seen.insert($0.url).inserted }.map { s -> (RankedSubtitle, Int, SubtitleOrder.Fit) in
            let own = film.fit(s.release ?? ""), order = SubtitleOrder.Fit(s, film)
            var percent = s.exactFile == true ? 100 : own.percent
            // Another resolution says nothing of the timing, but the release isn't proven the same.
            if s.exactFile != true, let a = film.resolution, let b = ReleaseTags(s.release ?? "").resolution, a != b { percent = percent.map { min($0, 74) } }
            return (RankedSubtitle(subtitle: s, percent: percent, sure: order.confidence >= 4 && order.score > 0), SubLang.score(s.lang, langs), order)
        }
        .enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.1 != y.1 { return x.1 > y.1 }
            if x.2.confidence != y.2.confidence { return x.2.confidence > y.2.confidence }
            if x.2.rank != y.2.rank { return x.2.rank > y.2.rank }
            return x.2.score != y.2.score ? x.2.score > y.2.score : a.offset < b.offset
        }.map(\.element.0)
    }

    /// How surely one fits: 5 for the very file, 4 for its release, less for a guess.
    public static func sureness(_ s: OnlineSubtitle, film: ReleaseTags) -> Int { SubtitleOrder.Fit(s, film).confidence }

    /// Those the player may start with by itself, best first (candidate-ranking.ts). An add-on's offer to
    /// translate is an action and not a file: only the viewer starts one.
    public static func automatic(_ all: [OnlineSubtitle], langs: [String], film: ReleaseTags, season: Int? = nil, episode: Int? = nil) -> [OnlineSubtitle] {
        struct Entry { var s: OnlineSubtitle, keys: [Double], name: String }
        func n(_ b: Bool?) -> Double { b == true ? 1 : 0 }
        func other(_ a: Double?, _ b: Int?) -> Bool { a.flatMap { a in b.map { a != Double($0) } } ?? false }
        func same(_ a: Double?, _ b: Int?) -> Bool { a.flatMap { a in b.map { a == Double($0) } } ?? false }
        return all.compactMap { s -> Entry? in
            let lang = SubLang.score(s.lang, langs)
            guard !SubLang.isOffer(s.lang), langs.isEmpty || lang >= 0, s.forced != true, s.foreignOnly != true,
                  !other(s.season, season), !other(s.episode, episode) else { return nil }
            let fit = SubtitleOrder.Fit(s, film), sure = s.match?.sure, level = s.match?.level ?? 0
            guard fit.confidence > 0 else { return nil }
            let strong: Double = sure == .exact ? 2 : sure == .high ? 1 : 0
            let numbers = n(same(s.season, season)) + 2 * n(same(s.episode, episode)) + 2 * n(s.episodeConfirmed)
            let weak: Double = sure == .medium ? 3 : sure == .low ? 2 : sure == .unknown ? 1 : 0
            return Entry(s: s, keys: [n(s.exactFile), Double(lang), strong, strong > 0 ? level : 0, numbers, Double(fit.confidence), Double(fit.rank), Double(fit.score), weak, level,
                                      -n(s.machineTranslated), n(s.fromTrusted), s.rating?.score ?? 0, s.rating?.total ?? 0, s.downloads ?? 0],
                         name: [s.source.rawValue, s.id, SubLang.normalize(s.lang), s.url, s.release ?? "", s.rawFilename ?? ""].joined(separator: "|").lowercased())
        }
        .sorted { a, b in
            for (x, y) in zip(a.keys, b.keys) where x != y { return x > y }
            return a.name.isBefore(b.name)
        }
        .map(\.s)
    }
}

public extension SubLang {
    /// The language an offer ("Make Hindi (AI)") would make; nil where it names none.
    static func offered(_ raw: String?) -> String? {
        let label = JS.trim(raw ?? "")
        for base in [String(label.replacing(/(?i)^make\s+/, with: "")), label] {
            var candidate = base
            while !candidate.isEmpty {
                let code = normalize(candidate)
                if isKnown(code) { return code }
                let shorter = JS.trim(String(candidate.replacing(/\s*\([^()]*\)\s*$/, with: "")))
                if shorter == candidate { break }
                candidate = shorter
            }
        }
        return nil
    }
}
