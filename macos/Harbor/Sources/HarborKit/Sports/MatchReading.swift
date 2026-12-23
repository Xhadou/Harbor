import Foundation

/// A football side as it lines up (pitch/pitch-formation.ts).
public struct PitchSide: Codable, Hashable, Sendable {
    public struct Slot: Codable, Hashable, Sendable, Identifiable {
        public var player: MatchPlayer
        /// From its own goal, and across.
        public var x: Double, y: Double
        public var band: Int
        public var keeper: Bool
        public var id: String { player.id.isEmpty ? "\(band)|\(y)" : player.id }
    }
    public enum Swap: String, Codable, Sendable { case on = "in", off = "out" }
    public var formation = ""
    /// Read from the positions, as none was published.
    public var inferred = true
    public var slots: [Slot] = []
    public var bench: [MatchPlayer] = []

    private static let bands: [String: Int] = {
        var out: [String: Int] = [:]
        for (i, names) in ["G GK K GOL", "D CB LCB RCB LB RB LWB RWB WB SW FB DF", "M MF CM DM CDM AM CAM LM RM LCM RCM CDF", "F FW ST CF SS LW RW LF RF W ATT"].enumerated() { for n in names.split(separator: " ") { out[String(n)] = i } }
        return out
    }()
    private static let right: Set<String> = ["R", "RB", "RCB", "RWB", "RM", "RCM", "RW", "RF"], left: Set<String> = ["L", "LB", "LCB", "LWB", "LM", "LCM", "LW", "LF"]
    static func band(_ position: String) -> Int {
        let t = JS.uppercased(JS.trim(position)), w = JS.lowercased(t)
        if let b = bands[t] { return b }
        func has(_ parts: String...) -> Bool { parts.contains { w.contains($0) } }
        return has("keep", "goal") ? 0 : has("back", "def") ? 1 : has("mid") ? 2 : has("forward", "strik", "wing", "attack") ? 3 : 2
    }
    private static func hand(_ position: String) -> Int {
        let t = JS.uppercased(JS.trim(position)), w = JS.lowercased(t)
        return right.contains(t) || w.hasPrefix("right") ? -1 : left.contains(t) || w.hasPrefix("left") ? 1 : 0
    }

    private static let notDigits = JSRegex("[^0-9]+", "g")
    static func counts(_ formation: String) -> [Int] {
        let c = JS.split(notDigits.replacingAll(in: formation, with: " "), " ").compactMap { Int($0) }.filter { $0 > 0 && $0 < 11 }
        return (6...10).contains(c.reduce(0, +)) ? c : []
    }
    static func depth(_ i: Int, of n: Int) -> Double { n <= 1 ? 0.62 : 0.27 + Double(i) * (0.95 - 0.27) / Double(n - 1) }
    static func spread(_ n: Int) -> [Double] {
        if n <= 1 { return n == 1 ? [0.5] : [] }
        let margin = [2: 0.29, 3: 0.2, 4: 0.135, 5: 0.095][n] ?? 0.07
        return (0..<n).map { margin + Double($0) * (1 - margin * 2) / Double(n - 1) }
    }

    public init(_ roster: [MatchPlayer], _ published: String?) {
        let starters = roster.filter(\.starter)
        guard !starters.isEmpty else { bench = roster; return }
        bench = roster.filter { !$0.starter }
        func place(_ p: MatchPlayer) -> Int? { p.formationPlace.flatMap { $0 > 0 ? $0 : nil } }
        let ordered = starters.allSatisfy { place($0) != nil } ? starters.stableSorted { place($0)! < place($1)! } : starters
        let at = ordered.firstIndex { Self.band($0.position) == 0 } ?? ordered.firstIndex { place($0) == 1 } ?? 0
        var field = ordered
        let keeper = field.remove(at: at)
        let parsed = Self.counts(published ?? "")
        inferred = parsed.isEmpty
        var counts = parsed
        if inferred {
            counts = [1, 2, 3].map { b in field.count { Self.band($0.position) == b } }.filter { $0 > 0 }
            if counts.count < 2 { counts = stride(from: 0, to: field.count, by: 4).map { min(4, field.count - $0) } }
        }
        var rows: [[MatchPlayer]] = [], offset = 0
        for c in counts where offset < field.count { rows.append(Array(field[offset..<min(offset + c, field.count)])); offset += c }
        if offset < field.count { rows.append(Array(field[offset...])) }
        slots = [Slot(player: keeper, x: 0.12, y: 0.5, band: 0, keeper: true)]
        for (i, row) in rows.enumerated() {
            let across = Self.spread(row.count)
            for (j, p) in row.stableSorted(by: { Self.hand($0.position) < Self.hand($1.position) }).enumerated() { slots.append(Slot(player: p, x: Self.depth(i, of: rows.count), y: across[j], band: i + 1, keeper: false)) }
        }
        formation = (inferred ? rows.map(\.count) : parsed).map(String.init).joined(separator: "-")
    }

    private static func surname(_ n: String) -> String { JS.lowercased(n.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "") }
    /// Whom a line tells of.
    public static func named(_ text: String, in roster: [MatchPlayer]) -> MatchPlayer? {
        let t = JS.lowercased(text)
        guard !t.isEmpty else { return nil }
        return roster.first { !$0.name.isEmpty && t.contains(JS.lowercased($0.name)) } ?? roster.first { let s = surname($0.name); return s.length > 2 && t.contains(s) }
    }
    private static func needle(_ e: MatchEvent) -> String { "\(e.participantName ?? "") \(e.text)" }

    /// The goals each player is said to have scored: the roster's count, or the timeline's where it knows of more.
    public static func goals(_ events: [MatchEvent], _ roster: [MatchPlayer]) -> [String: Int] {
        var told: [String: Int] = [:]
        for e in events where e.type == "goal" { if let p = named(needle(e), in: roster) { told[p.id, default: 0] += 1 } }
        return Dictionary(roster.map { ($0.id, max($0.goals, told[$0.id] ?? 0)) }) { a, _ in a }.filter { $0.value > 0 }
    }
    public static func swaps(_ events: [MatchEvent], _ roster: [MatchPlayer]) -> [String: Swap] {
        var out: [String: Swap] = [:]
        for p in roster { if p.substitutedIn == true { out[p.id] = .on } else if p.substitutedOut == true { out[p.id] = .off } }
        for e in events where e.type == "substitution" {
            let t = JS.lowercased(needle(e))
            guard !JS.trim(t).isEmpty else { continue }
            for p in roster where out[p.id] == nil {
                let s = surname(p.name)
                if (!p.name.isEmpty && t.contains(JS.lowercased(p.name))) || (s.length > 2 && t.contains(s)) { out[p.id] = p.starter ? .off : .on }
            }
        }
        return out
    }
    public static func side(of e: MatchEvent, _ d: MatchDetail) -> String? { named(needle(e), in: d.homeRoster) != nil ? "home" : named(needle(e), in: d.awayRoster) != nil ? "away" : nil }
}

/// A score set by set or quarter by quarter (score-detail.ts, score-breakdown.tsx).
public enum ScoreTable {
    private static let sets: Set<String> = ["tennis", "volleyball", "badminton", "tabletennis", "pickleball"]
    public static func isUseful(_ g: SportsGame, _ sport: String) -> Bool {
        if g.state == .pre { return false }
        if ["motorsport", "golf", "cricket"].contains(sport) { return true }
        guard sets.contains(sport) || ["baseball", "softball", "basketball", "football", "hockey"].contains(sport) else { return false }
        let sides = [g.home, g.away]
        if sport == "tennis", sides.contains(where: { $0.currentPoint != nil }) { return true }
        guard sides.contains(where: { $0.periods?.isEmpty == false }) else { return false }
        return !sides.allSatisfy { $0.periods?.count == 1 && $0.periods![0].value == $0.score }
    }
    /// What the numbers count, as a key of the words.
    public static func metric(_ sport: String) -> String {
        switch sport {
        case "tennis", "volleyball": trKey("Sets won")
        case "badminton", "tabletennis", "pickleball": trKey("Games won")
        case "snooker": trKey("Frames")
        case "cricket": trKey("Runs / wickets")
        case "baseball", "softball": trKey("Runs")
        case "soccer", "hockey", "fieldhockey", "handball", "lacrosse": trKey("Goals")
        case "basketball", "football", "rugby", "aussie", "netball": trKey("Points")
        case "motorsport": trKey("Position")
        default: trKey("Score")
        }
    }
    /// The unit under the score, for the sports that need telling.
    public static func unit(_ g: SportsGame, _ sport: String) -> String? {
        guard g.state != .pre, sets.contains(sport) || ["snooker", "cricket"].contains(sport) else { return nil }
        return sport == "cricket" && !g.home.score.contains("/") && !g.away.score.contains("/") ? trKey("Runs") : metric(sport)
    }
    public enum Heading: Hashable, Sendable { case set, period, quarter, innings, overtime }
    public static func heading(_ n: Int, _ sport: String, league: String) -> (Heading, Int) {
        switch sport {
        case "tennis", "volleyball": (.set, n)
        case "basketball" where ["NCAA", "NCAAB"].contains(league): (.period, n)
        case "basketball", "football": n <= 4 ? (.quarter, n) : (.overtime, n - 4)
        case "hockey" where n > 3: (.overtime, n - 3)
        case "baseball", "softball", "cricket": (.innings, n)
        default: (.period, n)
        }
    }
}

/// What a public market makes of a match, for who asked to see it (market-odds.ts).
public struct MarketOdds: Codable, Hashable, Sendable, Identifiable {
    public struct Outcome: Codable, Hashable, Sendable { public var name: String; public var probability: Double }
    public var question: String
    public var url: String
    public var outcomes: [Outcome]
    public var id: String { url + question }

    private static let marks = JSRegex(#"[\u0300-\u036f]"#, "g"), other = JSRegex("[^a-z0-9]+", "g"), slug = JSRegex("^[a-z0-9-]+$", "i")
    private static func plain(_ s: String) -> String { JS.trim(other.replacingAll(in: JS.lowercased(marks.replacingAll(in: s.decomposedStringWithCanonicalMapping, with: "")), with: " ")) }
    private static func list(_ v: JSON?) -> [JSON] { (v?.string.flatMap { try? JSON(parsing: $0) } ?? v)?.array ?? [] }

    static func parse(_ raw: JSON, _ g: SportsGame) -> [MarketOdds] {
        guard g.hasTwoSides, g.startMs != 0 else { return [] }
        let home = plain(g.home.name), away = plain(g.away.name), days = SportsDays()
        var out: [MarketOdds] = []
        for e in raw["events"]?.array ?? [] {
            for m in e["markets"]?.array ?? [] {
                if JS.truthy(m["closed"]) || m["active"]?.bool == false || m["sportsMarketType"]?.string != "moneyline" { continue }
                let title = " \(plain("\(e["title"]?.string ?? "") \(m["question"]?.string ?? "")")) "
                guard title.contains(" \(home) "), title.contains(" \(away) "), let start = days.parseOrNil(m["gameStartTime"]?.string?.nilIfEmpty ?? e["startTime"]?.string ?? ""), abs(start - g.startMs) <= 6 * 3_600_000 else { continue }
                let names = list(m["outcomes"]), prices = list(m["outcomePrices"]).map { p in p.isNull || p == "" ? nil : ESPNParse.number(p) }
                guard (2...3).contains(names.count), names.count == prices.count, names.allSatisfy({ $0.string != nil }), prices.allSatisfy({ $0.map { (0...1).contains($0) } ?? false }) else { continue }
                let sum = prices.compactMap { $0 }.reduce(0, +), own = m["slug"]?.text ?? ""
                guard sum >= 0.85, sum <= 1.15, slug.test(own) else { continue }
                out.append(MarketOdds(question: m["question"]?.string?.nilIfEmpty ?? e["title"]?.string ?? "", url: "https://polymarket.com/event/\(JS.encodeURIComponent(e["slug"]?.string?.nilIfEmpty ?? own))",
                                      outcomes: zip(names, prices).map { Outcome(name: $0.string!, probability: $1!) }))
                if out.count == 3 { return out }
            }
        }
        return out
    }
}

/// What a promoter says of a boxer: "W 20 · L 1 · D 0 · KO 15" (boxing-record.ts).
public enum BoxingRecord {
    private static let dot = JSRegex(#"\s*·\s*"#, "g"), part = JSRegex(#"^(W|L|D|KO)\s+(\d{1,3})$"#, "i")
    public static func parse(_ record: String?) -> [(key: String, value: String)]? {
        guard let record = record?.nilIfEmpty else { return nil }
        var v: [String: String] = [:]
        for p in JS.split(dot.replacingAll(in: record, with: "\u{1}"), "\u{1}") {
            let h = JSHaystack(JS.trim(p))
            guard let m = part.firstMatch(h), let k = m.range(1).map({ JS.uppercased(h.string($0)) }), let n = m.range(2).map(h.string), v[k] == nil else { return nil }
            v[k] = n
        }
        guard ["W", "L", "D"].allSatisfy({ v[$0] != nil }) else { return nil }
        return [("W", trKey("sports.boxing.wins")), ("L", trKey("sports.boxing.losses")), ("D", trKey("sports.boxing.draws")), ("KO", trKey("sports.boxing.knockouts"))].compactMap { k, label in v[k].map { (label, $0) } }
    }
}

extension SportsFeed {
    /// nil when the market couldn't be asked.
    public func odds(_ g: SportsGame) async -> [MarketOdds]? {
        let q = JS.encodeURIComponent("\(g.home.name) \(g.away.name)")
        return await http.jsonOrNil("https://gamma-api.polymarket.com/public-search?q=\(q)&limit_per_type=5&events_status=active&search_tags=false&search_profiles=false", seconds: 7).map { MarketOdds.parse($0, g) }
    }

    /// A football team's published chart of this year, by what it does; its squad where there is none.
    public struct Depth: Sendable, Hashable { public var attack: [LineupSlot] = [], defense: [LineupSlot] = [], squad: [MatchPlayer] = []; public init() {} }
    public func depth(_ g: SportsGame, team: String) async -> Depth? {
        guard let league = data.league(tag: g.league), league.path.hasPrefix("football/"), !team.isEmpty else { return nil }
        let base = "\(Self.site)/\(league.path)/teams/\(JS.encodeURIComponent(team))", sport = g.league == "NFL" ? "nfl" : "college-football", year = Double(days.stamp(g.startMs).prefix(4))
        guard let chart = await http.jsonOrNil("\(base)/depthcharts", seconds: 8), ESPNParse.number(chart["season"]?["year"]) == year else { return nil }
        var out = Depth()
        out.attack = SportsLineups.depth(chart, attack: true, sport: sport); out.defense = SportsLineups.depth(chart, attack: false, sport: sport)
        if out.attack.isEmpty, out.defense.isEmpty, let r = await http.jsonOrNil("\(base)/roster", seconds: 8), ESPNParse.number(r["season"]?["year"]) == year {
            out.squad = TeamPages.roster(r).map { MatchPlayer(id: $0.id, name: $0.name, jersey: $0.jersey ?? "", position: $0.position ?? "", image: $0.image) }
        }
        return out
    }
}
