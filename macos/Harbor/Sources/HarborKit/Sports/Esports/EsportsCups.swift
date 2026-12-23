import Foundation

/// The tournaments the schedules are made of, the great ones first (esports-series.ts, esports-event-model.ts).
extension Esports {
    /// What Bo3 says of a tournament beside its matches.
    struct CupFacts: Hashable, Sendable {
        var id: String, name: String
        var logo: String?, tier: String?, level: String?, page: String?
        /// In no currency it names.
        var prize: Double?
        var startMs: Int?, endMs: Int?
    }

    public struct Cup: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var title: Title
        public var name: String
        /// The numbers its source has it under; one league can have several.
        public var eventIds: [String] = []
        public var logo: String?, page: String?
        public var teams: [Team] = []
        public var matchCount = 0, liveCount = 0, doneCount = 0
        public var startMs: Int?, endMs: Int?
        public var prize: Double?
        var tier: String?, level: String?
        /// What it is an edition of, and "S-Tier" or "Major" where that says something.
        public var series: String?, chip: String?
        var weight = 0, score = 0
        public var state: SportsGame.State { liveCount > 0 ? .live : doneCount == matchCount ? .post : .pre }
        public func has(_ m: Match) -> Bool { m.title == title && eventIds.contains(m.event.id) }
    }

    struct Series {
        var id: String, name: String, titles: Set<Title>, weight: Int
        var match: [JSRegex], deny: [JSRegex]
        init(_ titles: Set<Title>, _ id: String, _ name: String, _ weight: Int, _ match: [String], deny: [String] = []) {
            self.titles = titles; self.id = id; self.name = name; self.weight = weight
            self.match = match.map { JSRegex($0) }; self.deny = deny.map { JSRegex($0) }
        }
        static let majorMatch = [#"\bmajor\b"#], majorDeny = [#"\brmr\b"#, #"\bqualifier\b"#, #"\branking\b"#, #"\bmajor league\b"#]
        /// 100 the greatest, 80 a major, 60 a circuit, 40 a regional league.
        static let all: [Series] = [
            .init([.cs2, .dota2, .rocketleague], "major", "Major Championship", 80, majorMatch, deny: majorDeny),
            .init(Set(Title.allCases), "ewc", "Esports World Cup", 80, [#"\besports world cup\b"#, #"\bewc\b"#]),
            .init([.cs2, .dota2], "pgl", "PGL", 60, [#"\bpgl\b"#]),
            .init([.cs2, .dota2], "esl-one", "ESL One", 60, [#"\besl one\b"#]),
            .init([.cs2], "iem", "Intel Extreme Masters", 60, [#"\biem\b"#, #"\bintel extreme masters\b"#]),
            .init([.cs2], "esl-pro-league", "ESL Pro League", 60, [#"\besl pro league\b"#, #"\bepl season\b"#]),
            .init([.cs2], "blast-premier", "BLAST Premier", 60, [#"\bblast premier\b"#]),
            .init([.cs2], "blast-open", "BLAST Open", 60, [#"\bblast open\b"#]),
            .init([.cs2], "blast-bounty", "BLAST Bounty", 60, [#"\bblast bounty\b"#]),
            .init([.dota2], "ti", "The International", 100, [#"\bthe international\b"#, #"\bti\s?\d{1,2}\b"#, #"\bti\b"#]),
            .init([.dota2], "blast-slam", "BLAST Slam", 60, [#"\bblast slam\b"#]),
            .init([.dota2], "dreamleague", "DreamLeague", 60, [#"\bdreamleague\b"#, #"\bdream league\b"#]),
            .init([.dota2], "riyadh-masters", "Riyadh Masters", 60, [#"\briyadh masters\b"#]),
            .init([.lol], "worlds", "World Championship", 100, [#"\bworlds\b"#, #"\bworld championship\b"#]),
            .init([.lol], "msi", "Mid-Season Invitational", 80, [#"\bmsi\b"#, #"\bmid season invitational\b"#]),
            .init([.lol], "lck", "LCK", 40, [#"\blck\b"#], deny: [#"\bchallengers\b"#, #"\backademy\b"#]),
            .init([.lol], "lec", "LEC", 40, [#"\blec\b"#]),
            .init([.lol], "lpl", "LPL", 40, [#"\blpl\b"#]),
            .init([.lol], "lta", "LTA", 40, [#"\blta\b"#]),
            .init([.lol], "lcp", "LCP", 40, [#"\blcp\b"#]),
            .init([.valorant], "vct-champions", "VALORANT Champions", 100, [#"\bvct champions\b"#, #"\bvalorant champions\b"#, #"\bchampions\b(?! tour)"#], deny: [#"\bgame changers\b"#, #"\bascension\b"#, #"\bchallengers\b"#]),
            .init([.valorant], "vct-masters", "VCT Masters", 80, [#"\bmasters\b"#]),
            .init([.valorant], "vct-league", "VCT International League", 40, [#"\bvct (?:americas|emea|pacific|china)\b"#, #"\bchampions tour\b.*\b(?:americas|emea|pacific|china)\b"#]),
            .init([.rocketleague], "rlcs-worlds", "RLCS World Championship", 100, [#"\brlcs\b.*\bworld championship\b"#, #"\bworld championship\b.*\brlcs\b"#]),
            .init([.rocketleague], "rlcs", "RLCS", 60, [#"\brlcs\b"#, #"\brocket league championship series\b"#]),
        ]
        static let major = JSRegex(majorMatch[0]), notMajor = majorDeny.map { JSRegex($0) }
    }

    private static let accents = JSRegex(#"\p{M}"#, "gu"), other = JSRegex(#"[^\p{L}\p{N}]+"#, "gu")
    /// `normalizeSeriesName`
    static func plain(_ s: String) -> String { JS.trim(other.replacingAll(in: JS.lowercased(accents.replacingAll(in: JS.normalizedNFKD(s), with: "")), with: " ")) }

    /// `matchEsportsSeries`: the longest name found wins, then the heavier series.
    static func series(_ name: String, _ title: Title?) -> Series? {
        let h = JSHaystack(plain(name))
        var best: Series?, length = 0
        for s in Series.all where title.map(s.titles.contains) ?? true {
            guard !s.deny.contains(where: { $0.firstMatch(h) != nil }) else { continue }
            let n = s.match.compactMap { $0.firstMatch(h).flatMap { $0.range(0) }.map { h.string($0).length } }.max() ?? 0
            if n > 0, n > length || (n == length && s.weight > best?.weight ?? 0) { best = s; length = n }
        }
        return best
    }
    static func isMajor(_ name: String) -> Bool { let t = plain(name); return Series.major.test(t) && !Series.notMajor.contains { $0.test(t) } }

    /// Whether a tier is the first or the second one, as either source spells it.
    private static func band(_ tier: String?) -> String? {
        guard let tier else { return nil }
        switch plain(tier).replacingOccurrences(of: " ", with: "") {
        case "s", "stier", "tier1", "1", "premium", "premier": return "s"
        case "a", "atier", "tier2", "2", "professional": return "a"
        default: return nil
        }
    }

    /// `esportsEventSummaries`: by name, as one league's splits have a number each.
    static func gathered(_ feeds: [Feed]) -> [Cup] {
        var order: [String] = [], kept: [String: Cup] = [:]
        for m in feeds.flatMap(\.matches) {
            let name = JS.trim(m.event.name)
            guard !name.isEmpty else { continue }
            let key = "\(m.title.rawValue):\(plain(name))"
            if kept[key] == nil { order.append(key) }
            var c = kept[key] ?? Cup(id: key, title: m.title, name: name)
            if !m.event.id.isEmpty, !c.eventIds.contains(m.event.id) { c.eventIds.append(m.event.id) }
            if c.logo == nil { c.logo = m.event.logo }
            c.matchCount += 1
            if m.state == .live { c.liveCount += 1 } else if m.state == .post { c.doneCount += 1 }
            c.startMs = min(c.startMs ?? m.startMs, m.startMs); c.endMs = max(c.endMs ?? m.startMs, m.startMs)
            for t in m.teams where !t.name.isEmpty && c.teams.count < 12 && !c.teams.contains(where: { $0.name == t.name }) { c.teams.append(Team(id: t.id, name: t.name, logo: t.logo)) }
            kept[key] = c
        }
        // Bo3's numbers are its own: only its title's cups are looked up by them.
        let facts = Dictionary(feeds.first { $0.title == .cs2 }?.cups.map { ($0.id, $0) } ?? []) { a, _ in a }
        return order.map { key in
            var c = kept[key]!
            guard c.title == .cs2, let f = c.eventIds.lazy.compactMap({ facts[$0] }).first else { return c }
            c.name = f.name; c.logo = f.logo ?? c.logo; c.startMs = f.startMs ?? c.startMs; c.endMs = f.endMs ?? c.endMs
            c.prize = f.prize; c.tier = f.tier; c.level = f.level; c.page = f.page
            return c
        }
    }

    /// `rankEsportsEvents`: neither what is long over nor what no series and no tier speaks for.
    static func ranked(_ cups: [Cup], now: Int) -> [Cup] {
        let day = 86_400_000
        return cups.compactMap { c -> Cup? in
            var c = c
            guard let start = c.startMs, let end = c.endMs ?? c.startMs, end >= now - 2 * day else { return nil }
            let s = series(c.name, c.title), tier = band(c.tier), major = isMajor(c.name) || Series.major.test(plain(c.tier ?? ""))
            c.weight = s?.weight ?? (tier == "s" ? 70 : 0)
            guard c.weight > 0 else { return nil }
            c.series = s?.name
            c.chip = tier == "s" ? "S-Tier" : major || c.level == "major" ? "Major" : nil
            c.score = c.weight + (tier == "s" ? 40 : tier == "a" ? 20 : 0) + (major ? 30 : 0)
            if let p = c.prize, p > 0 { c.score += min(30, Int((log10(p) * 4 + 0.5).rounded(.down))) }
            let days = Double(start - now) / Double(day)
            if c.state == .live { c.score += 50 }
            else if start <= now, end >= now { c.score += c.state == .post ? 0 : 50 }
            else if days >= 0 { c.score += days <= 7 ? 30 : days <= 30 ? 15 : 0 }
            return c
        }.stableSorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.startMs! != b.startMs! { return a.startMs! < b.startMs! }
            return a.id.utf16.lexicographicallyPrecedes(b.id.utf16)
        }
    }

    /// The tournaments of all the schedules, the greatest first.
    @concurrent public static func cups(_ feeds: [Feed], now: Int) async -> [Cup] { ranked(gathered(feeds), now: now) }

    static func facts(_ j: JSON) -> [CupFacts] {
        var order: [String] = [], kept: [String: CupFacts] = [:]
        for r in j["results"]?.array ?? [] {
            let t = r["tournament"], id = text(t?["id"]), name = text(t?["name"]), page = text(t?["slug"])
            guard digits.test(id), !name.isEmpty else { continue }
            func word(_ k: String, _ e: JSRegex) -> String? { let w = JS.lowercased(text(t?[k])); return e.test(w) ? w : nil }
            if kept[id] == nil { order.append(id) }
            kept[id] = CupFacts(id: id, name: name, logo: image(t?["image_url"]), tier: word("tier", letter), level: word("event_level", level), page: slug.test(page) ? "https://bo3.gg/tournaments/\(page)" : nil,
                                prize: number(t?["prize"]).flatMap { $0 == 0 ? nil : $0 }, startMs: date(t?["start_date"]), endMs: date(t?["end_date"]))
        }
        return order.map { kept[$0]! }
    }
    private static let letter = JSRegex("^[a-z]$"), level = JSRegex(#"^[a-z][a-z_ -]{0,23}$"#)
}
