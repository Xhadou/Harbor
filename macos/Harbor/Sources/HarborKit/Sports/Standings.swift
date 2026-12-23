import Foundation

/// A league's table (standings.ts).
public struct SportsStandings: Codable, Hashable, Sendable {
    public struct Cell: Codable, Hashable, Sendable { public var name: String, label: String, abbr: String; public var value: Double?; public var display: String }
    public struct Column: Codable, Hashable, Sendable { public var name: String, label: String, abbr: String }
    public struct Row: Hashable, Sendable, Identifiable {
        public var teamId: String
        public var athleteId: String?
        public var athleteImage: String?
        public var name: String, shortName: String, abbr: String, logo: String
        public var rank: Int
        public var note: String
        public var played: Double?, wins: Double?, draws: Double?, losses: Double?, points: Double?
        public var record: String, streak: String
        public var cells: [Cell]
        public var id: String { teamId.isEmpty ? name : teamId }
        public func shown(_ column: String) -> String { cells.first { $0.name == column }?.display ?? "" }
    }
    public struct Group: Hashable, Sendable, Identifiable { public var id: String, name: String; public var rows: [Row] }

    public var leagueTag: String, leagueName: String, sport: String, season: String
    public var columns: [Column]
    public var groups: [Group]

    public func row(of teamId: String) -> (group: Group, row: Row)? {
        for g in groups { if let r = g.rows.first(where: { $0.teamId == teamId && !teamId.isEmpty }) { return (g, r) } }
        return nil
    }
}

extension SportsStandings.Row: Codable {}
extension SportsStandings.Group: Codable {}

extension SportsStandings {
    private static let order = ["rank", "playoffSeed", "gamesPlayed", "matchesPlayed", "wins", "gamesWon", "matchesWon", "ties", "gamesDrawn", "tiegames", "matchesDraw", "matchesTied", "losses", "gamesLost",
        "matchesLost", "otLosses", "overtimeLosses", "OTLosses", "noresult", "pointsFor", "pointsAgainst", "pointDifferential", "pointsDifference", "differential", "points", "matchPoints", "championshipPts",
        "ppg", "winPercent", "gamesBehind", "streak", "overall", "Total"]

    static func str(_ v: JSON?) -> String { v?.double.map(JS.string) ?? v?.text ?? "" }

    static func parse(_ data: JSON, _ league: SportsLeague) -> SportsStandings? {
        func cell(_ r: JSON) -> Cell? {
            let name = str(r["name"]), shown = str(r["displayValue"]), value = r["value"]?.double
            guard !name.isEmpty, !shown.isEmpty || value != nil else { return nil }
            return Cell(name: name, label: str(r["displayName"]).nilIfEmpty ?? str(r["shortDisplayName"]).nilIfEmpty ?? name,
                        abbr: str(r["abbreviation"]).nilIfEmpty ?? str(r["shortDisplayName"]).nilIfEmpty ?? name, value: value, display: shown.nilIfEmpty ?? value.map(JS.string) ?? "")
        }
        func number(_ cells: [Cell], _ names: String...) -> Double? {
            for n in names {
                guard let c = cells.first(where: { $0.name == n }) else { continue }
                if let v = c.value { return v }
                if let v = ESPNParse.number(.string(c.display.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: ",", with: ""))) { return v }
            }
            return nil
        }
        func shown(_ cells: [Cell], _ names: String...) -> String { names.lazy.compactMap { n in cells.first { $0.name == n }?.display.nilIfEmpty }.first ?? "" }
        func row(_ e: JSON, _ i: Int) -> Row? {
            let team = e["team"], athlete = e["athlete"]
            let person = str(team?["displayName"]).isEmpty && str(team?["name"]).isEmpty && !str(athlete?["displayName"]).isEmpty
            let who = person ? athlete : team
            guard let name = str(who?["displayName"]).nilIfEmpty ?? str(who?["name"]).nilIfEmpty else { return nil }
            let cells = (e["stats"]?.array ?? []).compactMap(cell), seed = number(cells, "rank", "playoffSeed") ?? 0
            let face = who?["headshot"]?["href"] ?? who?["headshot"]
            return Row(teamId: str(who?["id"]), athleteId: person ? ESPNParse.athleteId(e) : nil, athleteImage: person ? ESPNParse.portrait(face).nilIfEmpty : nil, name: name,
                       shortName: str(who?["shortDisplayName"]).nilIfEmpty ?? str(who?["shortName"]).nilIfEmpty ?? name, abbr: str(who?["abbreviation"]),
                       logo: person ? str(who?["headshot"]?["href"]).nilIfEmpty ?? str(who?["flag"]?["href"]) : str(team?["logo"]).nilIfEmpty ?? str(team?["logos"]?[0]?["href"]),
                       rank: seed > 0 ? Int(seed) : i + 1, note: str(e["note"]?["description"]), played: number(cells, "gamesPlayed", "matchesPlayed"), wins: number(cells, "wins", "gamesWon", "matchesWon"),
                       draws: number(cells, "ties", "gamesDrawn", "tiegames", "matchesDraw", "matchesTied"), losses: number(cells, "losses", "gamesLost", "matchesLost"),
                       points: number(cells, "points", "matchPoints", "championshipPts"), record: shown(cells, "overall", "Total"), streak: shown(cells, "streak"), cells: cells)
        }
        let leagueName = str(data["name"]).nilIfEmpty ?? str(data["abbreviation"]).nilIfEmpty ?? league.labelEn
        func group(_ s: JSON, _ i: Int, _ name: String?) -> Group? {
            let rows = (s["standings"]?["entries"]?.array ?? []).enumerated().compactMap { row($1, $0) }.stableSorted { $0.rank < $1.rank }
            return rows.isEmpty ? nil : Group(id: str(s["id"]).nilIfEmpty ?? String(i), name: name ?? str(s["name"]).nilIfEmpty ?? str(s["abbreviation"]).nilIfEmpty ?? leagueName, rows: rows)
        }
        let children = data["children"]?.array ?? []
        var groups = children.enumerated().compactMap { group($1, $0, nil) }, first = children.first?["standings"]
        if groups.isEmpty {
            first = data["standings"]
            groups = [group(["id": first?["id"] ?? .null, "standings": first ?? .null], 0, leagueName)].compactMap { $0 }
        }
        guard !groups.isEmpty else { return nil }
        var seen = Set<String>()
        let columns = groups.flatMap(\.rows).flatMap(\.cells).filter { seen.insert($0.name).inserted }.map { Column(name: $0.name, label: $0.label, abbr: $0.abbr) }
            .stableSorted { (order.firstIndex(of: $0.name) ?? order.count) < (order.firstIndex(of: $1.name) ?? order.count) }
        return SportsStandings(leagueTag: league.tag, leagueName: leagueName, sport: league.group,
                               season: str(data["season"]?["displayName"]).nilIfEmpty ?? str(first?["seasonDisplayName"]).nilIfEmpty ?? str(data["season"]?["year"]), columns: columns, groups: groups)
    }
}

/// How two teams did against each other (h2h.ts).
public struct HeadToHead: Codable, Hashable, Sendable {
    public struct Team: Codable, Hashable, Sendable { public var id: String, name: String, abbr: String, logo: String }
    public struct Side: Codable, Hashable, Sendable { public var id: String, name: String, abbr: String, logo: String, score: String; public var value: Double?; public var winner: Bool }
    public struct Meeting: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var startMs: Int
        public var state: SportsGame.State
        public var detail: String, venue: String, season: String
        public var home: Side, away: Side
        func side(_ team: String) -> Side? { home.id == team ? home : away.id == team ? away : nil }
    }
    public struct Schedule: Codable, Hashable, Sendable {
        public var team: Team
        public var seasonYear: Int
        public var seasonLabel: String
        public var events: [Meeting]
    }
    public var teamA: Team, teamB: Team
    public var played = 0, aWins = 0, bWins = 0, draws = 0
    public var aScored = 0.0, bScored = 0.0
    public var meetings: [Meeting] = [], upcoming: [Meeting] = []

    static func schedule(_ data: JSON, _ days: SportsDays) -> Schedule? {
        let str = SportsStandings.str
        let team = data["team"]
        guard let id = str(team?["id"]).nilIfEmpty else { return nil }
        func side(_ c: JSON) -> Side {
            let t = c["team"], raw = c["score"]
            var shown = "", value: Double?
            if let n = raw?.double { value = n; shown = JS.string(n) } else if let s = raw?.string { shown = s; value = ESPNParse.number(raw) } else {
                shown = str(raw?["displayValue"]); value = raw?["value"]?.double
                if shown.isEmpty { shown = value.map(JS.string) ?? "" }
            }
            return Side(id: str(t?["id"]).nilIfEmpty ?? str(c["id"]), name: str(t?["displayName"]).nilIfEmpty ?? str(t?["name"]), abbr: str(t?["abbreviation"]),
                        logo: str(t?["logo"]).nilIfEmpty ?? str(t?["logos"]?[0]?["href"]), score: shown, value: value, winner: c["winner"]?.bool == true)
        }
        let events = (data["events"]?.array ?? []).compactMap { e -> Meeting? in
            guard let comp = e["competitions"]?[0], let cs = comp["competitors"]?.array, cs.count >= 2 else { return nil }
            let t = comp["status"]?["type"]
            return Meeting(id: str(e["id"]), startMs: days.parse(str(comp["date"]).nilIfEmpty ?? str(e["date"])), state: .init(rawValue: t?["state"]?.string ?? "") ?? .pre,
                           detail: str(t?["shortDetail"]).nilIfEmpty ?? str(t?["detail"]).nilIfEmpty ?? str(t?["description"]), venue: str(comp["venue"]?["fullName"]),
                           season: str(e["season"]?["displayName"]).nilIfEmpty ?? str(e["season"]?["year"]),
                           home: side(cs.first { $0["homeAway"]?.string == "home" } ?? cs[0]), away: side(cs.first { $0["homeAway"]?.string == "away" } ?? cs[1]))
        }.stableSorted { $0.startMs > $1.startMs }
        let season = data["requestedSeason"].flatMap { $0.isNull ? nil : $0 } ?? data["season"]
        return Schedule(team: Team(id: id, name: str(team?["displayName"]).nilIfEmpty ?? str(team?["name"]), abbr: str(team?["abbreviation"]), logo: str(team?["logo"]).nilIfEmpty ?? str(team?["logos"]?[0]?["href"])),
                        seasonYear: ESPNParse.whole(season?["year"]) ?? 0, seasonLabel: str(season?["displayName"]).nilIfEmpty ?? str(season?["name"]).nilIfEmpty ?? str(season?["year"]), events: events)
    }

    /// Whether the other team's own schedule still has to say what it is called.
    var isOtherUnnamed: Bool { teamB.name.isEmpty }

    init(_ a: String, _ b: String, _ schedules: [Schedule]) {
        teamA = schedules[0].team
        var seen = Set<String>()
        let all = schedules.flatMap(\.events).filter { m in !m.id.isEmpty && [m.home.id, m.away.id].contains(a) && [m.home.id, m.away.id].contains(b) && seen.insert(m.id).inserted }.stableSorted { $0.startMs > $1.startMs }
        meetings = all.filter { $0.state == .post }
        upcoming = all.filter { $0.state != .post }.stableSorted { $0.startMs < $1.startMs }
        played = meetings.count
        teamB = all.lazy.compactMap { $0.side(b) }.first.map { Team(id: $0.id, name: $0.name, abbr: $0.abbr, logo: $0.logo) } ?? Team(id: b, name: "", abbr: "", logo: "")
        for m in meetings {
            guard let x = m.side(a), let y = m.side(b) else { continue }
            aScored += x.value ?? 0; bScored += y.value ?? 0
            if x.winner { aWins += 1 } else if y.winner { bWins += 1 } else if let v = x.value, let w = y.value, v != w { if v > w { aWins += 1 } else { bWins += 1 } } else { draws += 1 }
        }
    }
}

extension SportsStandings {
    /// A column as its sport heads it (standings-panel.tsx); a source names the same figure in several ways.
    public struct Heading: Hashable, Sendable, Identifiable {
        public var label: String
        var names: [String]
        public var strong = false, wide = false
        public var id: String { label }
        public func value(_ r: Row) -> String { names.lazy.map { r.shown($0) }.first { !$0.isEmpty } ?? "" }
    }

    /// A sport's columns, only those the rows have something for.
    public static func headings(_ sport: String, _ rows: [Row]) -> [Heading] {
        let games = ["gamesPlayed"], won = ["wins", "gamesWon", "matchesWon"], lost = ["losses", "gamesLost", "matchesLost"], even = ["ties", "gamesDrawn", "tiegames"]
        let w = Heading(label: trKey("W"), names: won), l = Heading(label: trKey("L"), names: lost), d = Heading(label: trKey("D"), names: even), p = Heading(label: trKey("P"), names: games)
        let pct = Heading(label: trKey("PCT"), names: ["winPercent"], wide: true), pts = Heading(label: trKey("PTS"), names: ["points", "matchPoints", "championshipPts"], strong: true)
        let all: [Heading] = switch sport {
        case "basketball", "baseball": [w, l, pct, Heading(label: trKey("GB"), names: ["gamesBehind"])]
        case "football": [w, l, Heading(label: trKey("T"), names: ["ties"]), pct]
        case "hockey": [Heading(label: trKey("GP"), names: games), w, l, Heading(label: trKey("OTL"), names: ["otLosses", "overtimeLosses", "OTLosses"]), pts]
        case "lacrosse": [w, l, pct]
        case "aussie": [p, w, l, d, Heading(label: trKey("%"), names: ["percentage"], wide: true), pts]
        case "rugby": [p, w, d, l, Heading(label: trKey("PD"), names: ["pointsDifference", "pointDifferential"]), pts]
        case "cricket": [Heading(label: trKey("M"), names: ["matchesPlayed"]), w, l, Heading(label: trKey("NR"), names: ["noresult"]), Heading(label: trKey("NRR"), names: ["netrr"], wide: true), pts]
        case "motorsport": [pts]
        default: [p, w, d, l, Heading(label: trKey("GD"), names: ["pointDifferential"]), pts]
        }
        return all.filter { h in rows.contains { !h.value($0).isEmpty } }
    }
}

/// What a match's figures are called (match-panel.tsx).
public enum MatchWords {
    /// A key of the words, where the source's own name for it is a known one.
    public static func stat(_ raw: String) -> String? {
        switch JS.lowercased(JS.trim(raw)) {
        case "possession": trKey("Possession")
        case "shots", "total shots": trKey("Shots")
        case "shots on target", "shots on goal": trKey("Shots on target")
        case "corners", "corner kicks": trKey("Corners")
        case "fouls", "fouls committed": trKey("Fouls")
        case "yellow cards": trKey("Yellow cards")
        case "red cards": trKey("Red cards")
        case "saves": trKey("Saves")
        case "offsides": trKey("Offsides")
        default: nil
        }
    }
    /// How much of a bar is the first side's.
    public static func share(_ r: MatchStatRow) -> (home: Double, away: Double) {
        func n(_ s: String) -> Double { max(0, JS.parseFloat(String(s.filter { "0123456789.-".contains($0) })).flatMap { $0.isFinite ? $0 : nil } ?? 0) }
        let h = n(r.homeValue), a = n(r.awayValue)
        return h + a > 0 ? (h / (h + a), a / (h + a)) : (0.5, 0.5)
    }
}

extension SportsStandings {
    /// The top of one group.
    public init(_ t: SportsStandings, only g: Group, rows n: Int) {
        self = t
        groups = [Group(id: g.id, name: g.name, rows: Array(g.rows.prefix(n)))]
    }
}
