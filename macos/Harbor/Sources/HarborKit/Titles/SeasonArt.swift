import Foundation

/// Another entry of an anime's story: a season listed by itself (anime-detail.ts FranchiseEntry).
public struct FranchiseEntry: Hashable, Sendable {
    public var meta: Meta
    /// "2019-04-29", or the year alone.
    public var start: String?
    public var format: String?
    public var isCurrent: Bool
    /// How many episodes it has; nil while nobody says.
    public var episodes: Int?
    /// Announced, and not out yet.
    public var isUpcoming = false

    public init(meta: Meta, start: String?, format: String? = nil, isCurrent: Bool = false, episodes: Int? = nil, isUpcoming: Bool = false) {
        self.meta = meta; self.start = start; self.format = format; self.isCurrent = isCurrent; self.episodes = episodes; self.isUpcoming = isUpcoming
    }

    private static let side: Set = ["ova", "ona", "special", "music", "movie"]
    /// The seasons still to come, soonest first and those without a date last.
    public static func ahead(_ all: [FranchiseEntry]) -> [FranchiseEntry] {
        all.filter { $0.isUpcoming && !$0.isCurrent && !side.contains(($0.format ?? "").lowercased()) }.stableSorted { ($0.start ?? "9") < ($1.start ?? "9") }
    }

    /// The entry a chosen season is, by when both began (anime-season-art.ts): its picture and story stand on the page then.
    public static func of(season start: String?, in all: [FranchiseEntry], anchor: String) -> FranchiseEntry? {
        guard all.count > 1, let from = day(start) else { return nil }
        var best: (entry: FranchiseEntry, off: Int)?
        for e in all where !e.isCurrent && !side.contains((e.format ?? "").lowercased()) && e.meta.background != nil {
            guard let at = day(e.start) else { continue }
            let off = abs(at - from)
            if off < best?.off ?? .max { best = (e, off) }
        }
        guard let best, best.off <= 150, best.entry.meta.id != anchor else { return nil }
        return best.entry
    }

    /// Days since 1970; of a year alone, its middle.
    private static func day(_ s: String?) -> Int? {
        guard let s = s?.trimmed, s.count >= 4 else { return nil }
        let p = (s.count == 4 ? s + "-06-30" : String(s.prefix(10))).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return DateComponents(calendar: calendar, year: p[0], month: p[1], day: p[2]).date.map { Int($0.timeIntervalSince1970 / 86_400) }
    }
    private static let calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()
}

extension Browsing {
    private static let franchise = """
        query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: ANIME) { \(AniListBrowse.fields) episodes startDate { year month day }
          relations { edges { relationType(version: 2) node { id type } } } } } }
        """

    /// Its seasons before and after and its side stories, six steps away at most (relations.ts `anilistFranchise`); the entry itself among them.
    public func franchise(of m: Meta, facts: TitleFacts?) async -> [FranchiseEntry] {
        guard !viewer.isKid, let root = await animeIds(m, facts)?.aniList else { return [] }
        var out: [FranchiseEntry] = [], seen: Set = [root], next = [root]
        for _ in 0...6 where !next.isEmpty && out.count < 40 {
            guard let list = try? await aniList.ask(Self.franchise, ["ids": .array(next.prefix(50).map { JSON($0) })])["Page"]?["media"]?.array else { break }
            next = []
            for j in list {
                guard let o = j.object, let id = o.int("id"), var media = AniListBrowse.Media(j, options.animeNaming) else { continue }
                let d = o.object("startDate"), year = d?.int("year")
                let start = year.map { y in if let mo = d?.int("month"), let day = d?.int("day") { String(format: "%04d-%02d-%02d", y, mo, day) } else { String(y) } }
                if media.meta.releaseInfo == nil { media.meta.releaseInfo = year.map(String.init) }
                out.append(FranchiseEntry(meta: media.meta, start: start, format: media.format, isCurrent: id == root,
                                          episodes: o.int("episodes").flatMap { $0 > 0 ? $0 : nil }, isUpcoming: o.content("status") == "NOT_YET_RELEASED"))
                for e in o.object("relations")?.array("edges") ?? [] where ["SEQUEL", "PREQUEL", "PARENT", "SIDE_STORY"].contains(e["relationType"]?.text ?? "") && e["node"]?["type"]?.text == "ANIME" {
                    if let n = e["node"]?["id"]?.looseInt, seen.insert(n).inserted { next.append(n) }
                }
            }
        }
        return out
    }
}
