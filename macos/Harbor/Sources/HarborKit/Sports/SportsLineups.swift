import Foundation

/// Where a player stands on the drawn field, in hundredths of it. A line-up, never where somebody is right now.
public struct LineupSlot: Codable, Hashable, Sendable, Identifiable {
    public var label: String
    public var x: Double, y: Double
    public var player: MatchPlayer?
    public var id: String { "\(label)\(x)|\(y)" }
}

/// field-lineups.ts, venue-lineups.ts, baseball.ts
public enum SportsLineups {
    private static let offense: [String: (Double, Double)] = ["qb": (37, 50), "rb": (27, 64), "fb": (28, 38), "lt": (48, 25), "lg": (48, 37.5), "c": (48, 50), "rg": (48, 62.5), "rt": (48, 75), "te": (57, 83), "wr1": (53, 9), "wr2": (46, 93), "wr3": (36, 20)]
    private static let defense: [String: (Double, Double)] = ["lde": (52, 30), "rde": (52, 70), "nt": (52, 50), "dt": (52, 44), "ldt": (52, 42), "rdt": (52, 58), "de": (52, 30), "wlb": (64, 25), "slb": (64, 75), "lilb": (64, 42), "rilb": (64, 58),
                                                              "mlb": (65, 50), "lb": (64, 50), "lcb": (60, 10), "rcb": (60, 90), "ss": (80, 35), "fs": (80, 65)]

    /// `footballPositions`: the usual eleven, before anybody is named.
    public static func football(attack: Bool) -> [LineupSlot] {
        (attack ? ["qb", "rb", "lt", "lg", "c", "rg", "rt", "te", "wr1", "wr2", "wr3"] : ["lde", "rde", "ldt", "rdt", "wlb", "mlb", "slb", "lcb", "rcb", "ss", "fs"]).map {
            let at = (attack ? offense : defense)[$0]!
            return LineupSlot(label: $0.uppercased(), x: at.0, y: at.1)
        }
    }

    /// `parseFootballDepth`: the first name at each place of a team's published chart.
    static func depth(_ j: JSON, attack: Bool, sport: String = "nfl") -> [LineupSlot] {
        let rows = (j["depthchart"]?.array ?? []).first { r in (attack ? ["qb"] : ["lcb", "rcb"]).contains { JS.truthy(r["positions"]?[$0]) } }?["positions"]?.object
        let known = attack ? offense : defense
        var entries = (rows ?? .init()).filter { known[$0.key] != nil }.map { ($0.key, $0.value) }
        if entries.count > 11 { entries = Array(entries.filter { $0.0 != "fb" }.prefix(11)) }
        return entries.map { slot, row in
            let a = row["athletes"]?[0], label = row["position"]?["abbreviation"]?.string?.nilIfEmpty ?? slot.uppercased()
            let player = a?["id"]?.text?.nilIfEmpty.map { id in
                MatchPlayer(id: id, name: a?["displayName"]?.text ?? "", jersey: a?["jersey"]?.text ?? "", position: label, image: "https://a.espncdn.com/i/headshots/\(sport)/players/full/\(id).png")
            }
            return LineupSlot(label: label, x: known[slot]!.0, y: known[slot]!.1, player: player)
        }
    }

    /// `basketballFive`
    public static func basketball(_ roster: [MatchPlayer]) -> [LineupSlot] {
        let starters = Array(roster.filter(\.starter).prefix(5))
        var used = Set<String>()
        return [("PG", 37.0, 50.0), ("SG", 28, 17), ("SF", 28, 83), ("PF", 16, 72), ("C", 15, 38)].map { label, x, y in
            func free(_ fits: (MatchPlayer) -> Bool) -> MatchPlayer? { starters.first { !used.contains($0.id) && fits($0) } }
            let player = free { $0.position == label } ?? free { $0.position == String(label.last!) } ?? free { _ in true }
            if let player { used.insert(player.id) }
            return LineupSlot(label: label, x: x, y: y, player: player)
        }
    }

    /// `venueLineup`: hockey, rugby and lacrosse; other sports don't publish who stands where.
    public static func venue(_ sport: String, _ roster: [MatchPlayer]) -> [LineupSlot] {
        let starters = roster.filter { $0.starter && !$0.id.isEmpty && !$0.name.isEmpty }
        var used = Set<String>()
        func pick(_ positions: [String]) -> MatchPlayer? {
            let p = starters.first { !used.contains($0.id) && positions.contains($0.position.uppercased()) }
            if let p { used.insert(p.id) }
            return p
        }
        func slots(_ all: [(String, Double, Double, [String])]) -> [LineupSlot] { all.map { LineupSlot(label: $0.0, x: $0.1, y: $0.2, player: pick($0.3)) } }
        switch sport {
        case "hockey":
            return slots([("G", 12, 50, ["G", "GK"]), ("LD", 24, 28, ["LD", "D"]), ("RD", 24, 72, ["RD", "D"]), ("C", 38, 50, ["C"]), ("LW", 40, 17, ["LW", "L"]), ("RW", 40, 83, ["RW", "R"])])
        case "rugby":
            return [(40.0, 32.0), (40, 50), (40, 68), (33, 44), (33, 56), (29, 27), (28, 80), (25, 50), (20, 40), (17, 60), (35, 10), (18, 78), (35, 80), (40, 90), (10, 50)].enumerated().map { i, at in
                LineupSlot(label: String(i + 1), x: at.0, y: at.1, player: starters.first { Double($0.jersey) == Double(i + 1) })
            }
        case "lacrosse":
            return slots([("G", 12, 50, ["G", "GK"])] + [23.0, 50, 77].map { ("D", 24, $0, ["D"]) } + [23.0, 50, 77].map { ("M", 36, $0, ["M", "MF"]) } + [20.0, 50, 80].map { ("A", 46, $0, ["A", "ATT"]) })
        default: return []
        }
    }

    private static let diamond: [(String, Double, Double)] = [("LF", 22, 28), ("CF", 50, 18), ("RF", 78, 28), ("SS", 36, 46), ("2B", 64, 46), ("3B", 22, 63), ("1B", 78, 63), ("P", 50, 61), ("C", 50, 87)]
    private static func tellsActive(_ roster: [MatchPlayer], _ state: SportsGame.State) -> Bool { state != .pre && roster.contains { $0.active != nil } }

    /// `baseballDefense`: who is said to be on the field counts before who started.
    public static func baseball(_ roster: [MatchPlayer], _ state: SportsGame.State, pitcher: String? = nil) -> [LineupSlot] {
        let active = tellsActive(roster, state)
        return diamond.map { label, x, y in
            let there = roster.filter { p in let at = p.position.uppercased(); return (["SP", "RP", "CP"].contains(at) ? "P" : at) == label }
            let named = label == "P" ? pitcher?.nilIfEmpty.flatMap { id in roster.first { $0.id == id } } : nil
            return LineupSlot(label: label, x: x, y: y, player: named ?? there.first { active ? $0.active == true : $0.starter && $0.substitutedOut != true })
        }
    }
    public static func batting(_ roster: [MatchPlayer], _ state: SportsGame.State) -> [MatchPlayer] {
        let active = tellsActive(roster, state)
        return roster.filter { p in (1...9).contains(p.batOrder ?? 0) && (active ? p.active == true : p.starter) }.stableSorted { $0.batOrder! < $1.batOrder! }
    }

    private static let plays: [(JSRegex, String)] = [
        ("timeout|time out", "timeout"), ("intercept", "interception"), ("fumble", "fumble"), ("touchdown", "touchdown"), ("field goal|extra point|pat good", "kick"), ("sacked|sack ", "sack"), ("incomplete", "incomplete"),
        ("pass |passes|assist", "pass"), ("punt|kickoff", "kick"), ("penalty|foul|offside", "penalty"), ("home run|homer", "homerun"), ("struck out|strikeout", "strikeout"), ("three point|three-point|3-point", "three"),
        ("dunk|layup|jump shot|basket|shot|goal", "score"), ("rebound|save", "save"),
        ("rush|run |scramble|left tackle|right tackle|up the middle|left end|right end|left guard|right guard", "run"), ("knockout|submission", "finish"), ("end of|start of|quarter|halftime", "period"),
    ].map { (JSRegex($0.0), $0.1) }
    /// `playIcon`: what kind of play a line tells of.
    public static func play(_ e: MatchEvent) -> String {
        if e.type != "other" { return e.type }
        let text = JS.lowercased(e.text)
        return plays.first { $0.0.test(text) }?.1 ?? "play"
    }

    private static let digits = JSRegex(#"^-?\d+$"#)
    /// `formatStatValue`: long whole numbers in the reader's own grouping.
    public static func stat(_ value: String, _ locale: Locale) -> String {
        let raw = JS.trim(value)
        guard digits.test(raw), let n = Int(raw), abs(n) >= 10_000 else { return value }
        return n.formatted(.number.locale(locale))
    }
}
