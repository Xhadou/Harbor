import Foundation

public struct MatchPlayer: Codable, Hashable, Sendable, Identifiable {
    public var source: String?
    public var id = ""
    public var name = ""
    public var jersey = ""
    public var position = ""
    public var starter = false
    public var active: Bool?
    public var batOrder: Int?
    public var substitutedIn: Bool?
    public var substitutedOut: Bool?
    public var formationPlace: Int?
    public var goals = 0
    public var yellowCards = 0
    public var redCards = 0
    public var image: String?
}

public struct MatchTeamStats: Codable, Hashable, Sendable {
    public var possession: String?, shots: String?, shotsOnTarget: String?, corners: String?, fouls: String?, yellowCards: String?, redCards: String?
}

public struct MatchEvent: Codable, Hashable, Sendable, Identifiable {
    public var id = ""
    public var time = ""
    public var type = "other"
    public var text = ""
    public var teamId: String?
    public var participantName: String?

    public init(id: String = "", time: String = "", type: String = "other", text: String = "", teamId: String? = nil, participantName: String? = nil) {
        self.id = id; self.time = time; self.type = type; self.text = text; self.teamId = teamId; self.participantName = participantName
    }
}

public struct MatchStatRow: Codable, Hashable, Sendable {
    public var label: String, homeValue: String, awayValue: String
}

public struct MatchPlayerTable: Codable, Hashable, Sendable {
    public struct Row: Codable, Hashable, Sendable { public var player: MatchPlayer; public var values: [String] }
    public var teamId: String
    public var name: String
    public var innings: Int?
    public var summary: String?
    public var labels: [String]
    public var descriptions: [String]
    public var rows: [Row]
}

public struct MatchPartnerships: Codable, Hashable, Sendable {
    public struct Batter: Codable, Hashable, Sendable { public var name: String, runs: String }
    public struct Row: Codable, Hashable, Sendable { public var wicket: String, runs: String, overs: String; public var players: [Batter] }
    public var teamId: String
    public var innings: Int
    public var rows: [Row]
}

public struct FighterProfile: Codable, Hashable, Sendable {
    public var age: String, height: String, weight: String, reach: String, stance: String, fullImage: String
}

public struct BaseballSituation: Codable, Hashable, Sendable {
    public var balls: Int?, strikes: Int?, outs: Int?
    public var pitcherId: String?, batterId: String?, onFirstId: String?, onSecondId: String?, onThirdId: String?
}

public struct FootballSituation: Codable, Hashable, Sendable {
    public var source: String
    public var down: Int
    public var distance: Int?
    public var possessionTeamId: String?
    public var yardLine: Int?
    public var yardLineText: String?
    public var clock: String?
    public var period: Int?
    public var lastPlayId: String?
}

/// Everything a match's own page shows, beside the game itself.
public struct MatchDetail: Codable, Hashable, Sendable {
    public var game: SportsGame
    public var baseball: BaseballSituation?
    public var football: FootballSituation?
    public var homeFormation: String?
    public var awayFormation: String?
    public var homeRoster: [MatchPlayer] = []
    public var awayRoster: [MatchPlayer] = []
    public var homeStats = MatchTeamStats()
    public var awayStats = MatchTeamStats()
    public var allStats: [MatchStatRow] = []
    public var playerStats: [MatchPlayerTable]?
    public var partnerships: [MatchPartnerships]?
    public var events: [MatchEvent] = []
    public var homeProfile: FighterProfile?
    public var awayProfile: FighterProfile?
}

/// A match's summary, as ESPN gives it (espn-summary*.ts, football-situation.ts, baseball.ts).
enum SummaryParse {
    /// The first of these that has something in it (JavaScript's `||`).
    static func first(_ values: JSON?...) -> String {
        for v in values { if let s = v?.text, !s.isEmpty, s != "0" || v?.string != nil, s != "false" { return s } }
        return ""
    }

    private static func headerSide(_ c: JSON, _ group: String) -> SportsSide {
        var s = SportsSide(id: ESPNParse.id(c["team"]?["id"]), name: first(c["team"]?["displayName"]), abbr: first(c["team"]?["abbreviation"]),
                           logo: first(c["team"]?["logos"]?[0]?["href"]), score: ESPNParse.score(c["score"]), winner: c["winner"]?.bool == true)
        ESPNParse.periods(c, group: group, into: &s)
        return s
    }

    static func roster(_ rows: [JSON]?) -> [MatchPlayer] {
        (rows ?? []).filter { $0.object != nil }.map { p in
            func stat(_ n: String) -> Int { ESPNParse.number(p["stats"]?.array?.first { $0["name"]?.string == n }?["value"]).map { Int($0) } ?? 0 }
            func positive(_ k: String) -> Int? { ESPNParse.number(p[k]).flatMap { $0 > 0 ? Int($0) : nil } }
            let a = p["athlete"]
            var m = MatchPlayer(id: ESPNParse.id(a?["id"]), name: first(a?["displayName"]), jersey: first(p["jersey"], a?["jersey"]),
                                position: first(p["position"]?["abbreviation"], a?["position"]?["abbreviation"], a?["position"]?["name"]), starter: p["starter"]?.bool == true)
            m.active = p["active"]?.bool
            m.batOrder = positive("batOrder")
            m.substitutedIn = p["subbedIn"]?.bool == true
            m.substitutedOut = p["subbedOut"]?.bool == true
            m.formationPlace = positive("formationPlace")
            m.goals = stat("totalGoals"); m.yellowCards = stat("yellowCards"); m.redCards = stat("redCards")
            m.image = first(a?["headshot"]?["href"])
            return m
        }
    }

    private static func stats(_ box: JSON?) -> MatchTeamStats {
        guard let rows = box?["statistics"]?.array else { return MatchTeamStats() }
        func s(_ names: String...) -> String {
            for n in names { if let v = rows.first(where: { $0["name"]?.string == n })?["displayValue"]?.text?.nilIfEmpty { return v } }
            return "—"
        }
        return MatchTeamStats(possession: s("possessionPct", "possession"), shots: s("totalShots", "shotsTotal", "shots"), shotsOnTarget: s("shotsOnTarget", "shotsOnGoal"),
                              corners: s("wonCorners", "corners", "cornerKicks"), fouls: s("foulsCommitted", "fouls"), yellowCards: s("yellowCards", "totalYellowCards"), redCards: s("redCards", "totalRedCards"))
    }

    private static func keyEvents(_ rows: [JSON]) -> [MatchEvent] {
        rows.map { e in
            let kind = JS.lowercased(e["type"]?["text"]?.string ?? "")
            let type = kind.contains("goal") ? "goal" : kind.contains("yellow") ? "yellow_card" : kind.contains("red") ? "red_card" : kind.contains("substitution") ? "substitution" : "other"
            return MatchEvent(id: first(e["id"]), time: first(e["clock"]?["displayValue"]), type: type, text: first(e["shortText"], e["text"]),
                              teamId: e["team"]?["id"]?.text, participantName: e["participants"]?[0]?["athlete"]?["displayName"]?.string)
        }
    }

    static func team(_ league: SportsLeague, _ eventId: String, _ data: JSON, _ days: SportsDays) -> MatchDetail? {
        let header = data["header"]?["competitions"]?[0], teams = header?["competitors"]?.array ?? []
        guard let h = teams.first(where: { $0["homeAway"]?.string == "home" }) ?? teams.first,
              let a = teams.first(where: { $0["homeAway"]?.string == "away" }) ?? teams.dropFirst().first else { return nil }
        let group = league.group, type = header?["status"]?["type"]
        var game = SportsGame(eventId: eventId, league: league.tag, state: .init(rawValue: type?["state"]?.string ?? "") ?? .pre,
                              detail: first(type?["shortDetail"], type?["detail"]), home: headerSide(h, group), away: headerSide(a, group), startMs: days.parse(header?["date"]?.string))
        if SportsKinds.field.contains(group), teams.count > 2 { game.field = teams.map { ESPNParse.side($0, group: group) } }
        let rosters = data["rosters"]?.array ?? [], boxes = data["boxscore"]?["teams"]?.array ?? []
        func own(_ rows: [JSON], _ side: String, _ id: JSON?) -> JSON? { rows.first { $0["homeAway"]?.string == side || $0["team"]?["id"] == id } }
        func box(_ id: JSON?) -> JSON? { boxes.first { $0["team"]?["id"] == id } }
        // Some sports name who took part only in the box score.
        func players(_ roster: JSON?, _ id: JSON?) -> [MatchPlayer] {
            var all: [MatchPlayer] = []
            func put(_ p: MatchPlayer) { if let i = all.firstIndex(where: { $0.id == p.id }) { all[i] = p } else { all.append(p) } }
            self.roster(roster?["roster"]?.array).forEach(put)
            let mine = data["boxscore"]?["players"]?.array?.first { ESPNParse.id($0["team"]?["id"]) == ESPNParse.id(id) }
            for p in self.roster((mine?["statistics"]?.array ?? []).flatMap { $0["athletes"]?.array ?? [] }) where !p.id.isEmpty {
                guard var old = all.first(where: { $0.id == p.id }) else { put(p); continue }
                guard group == "basketball" || group == "hockey" else { continue }
                old.starter = p.starter
                old.active = p.active ?? old.active
                old.position = p.position.nilIfEmpty ?? old.position
                old.image = p.image?.nilIfEmpty ?? old.image
                put(old)
            }
            return all
        }
        let hr = own(rosters, "home", h["team"]?["id"]), ar = own(rosters, "away", a["team"]?["id"])
        var d = MatchDetail(game: game)
        d.homeRoster = players(hr, h["team"]?["id"]); d.awayRoster = players(ar, a["team"]?["id"])
        d.homeFormation = hr?["formation"]?.string; d.awayFormation = ar?["formation"]?.string
        d.baseball = group == "baseball" ? baseball(data["situation"]) : nil
        d.football = group == "football" ? football(data) : nil
        let hb = box(h["team"]?["id"]), ab = box(a["team"]?["id"])
        d.homeStats = stats(hb); d.awayStats = stats(ab)
        d.allStats = (group == "volleyball" ? volleyballSets(data, eventId) : []) + BoxScore.teamRows(hb, ab)
        if group == "cricket" {
            d.partnerships = BoxScore.partnerships(data, [game.home, game.away])
            d.playerStats = BoxScore.cricket(data, [(game.home, d.homeRoster), (game.away, d.awayRoster)])
        } else { d.playerStats = BoxScore.players(data["boxscore"]) }
        d.events = group == "football" ? plays(data) : keyEvents(data["keyEvents"]?.array ?? [])
        return d
    }

    private static let points = JSRegex(#"^\d+(?:[./:]\d+)*$"#)
    /// `parseEspnVolleyballSets`: the points of each set, from the header.
    static func volleyballSets(_ data: JSON, _ eventId: String) -> [MatchStatRow] {
        let header = data["header"]
        guard header?["id"]?.text == eventId, let comp = header?["competitions"]?.array?.prefix(5).first(where: { $0["id"]?.text == eventId }) else { return [] }
        let sides = (comp["competitors"]?.array ?? []).prefix(8)
        guard let h = sides.first(where: { $0["homeAway"]?.string == "home" }), let a = sides.first(where: { $0["homeAway"]?.string == "away" }) else { return [] }
        func sets(_ c: JSON) -> [String?] {
            (c["linescores"]?.array ?? []).prefix(5).map { s in [s["displayValue"], s["value"]].lazy.compactMap { $0?.text.map(JS.trim) }.first { points.test($0) } }
        }
        let hs = sets(h), at = sets(a)
        return (0..<max(hs.count, at.count)).compactMap { i in
            let x = i < hs.count ? hs[i] : nil, y = i < at.count ? at[i] : nil
            return x == nil && y == nil ? nil : MatchStatRow(label: "Set \(i + 1)", homeValue: x ?? "—", awayValue: y ?? "—")
        }
    }

    // MARK: Baseball, American football

    static func baseball(_ raw: JSON?) -> BaseballSituation? {
        guard raw?.object != nil || raw?.array != nil else { return nil }
        func count(_ k: String, _ top: Int) -> Int? { raw?[k]?.int.flatMap { (0...top).contains($0) ? $0 : nil } }
        func who(_ k: String) -> String? { let v = raw?[k]?["playerId"]; return v?.bool == nil ? v?.text : nil }
        return BaseballSituation(balls: count("balls", 4), strikes: count("strikes", 3), outs: count("outs", 3), pitcherId: who("pitcher"), batterId: who("batter"),
                                 onFirstId: who("onFirst"), onSecondId: who("onSecond"), onThirdId: who("onThird"))
    }

    private static func within(_ v: JSON?, _ r: ClosedRange<Int>) -> Int? { v?.int.flatMap { r.contains($0) ? $0 : nil } }
    private static func said(_ v: JSON?) -> String? { v?.string.flatMap { JS.trim($0).isEmpty ? nil : $0 } }
    private static func ident(_ v: JSON?) -> String? { v?.string != nil ? said(v) : v?.double != nil ? v?.text : nil }
    private static let clockShape = JSRegex(#"^(\d+):(\d{2})$"#)

    private static func ordered(_ plays: [JSON]) -> [(id: String, play: JSON)] {
        var out: [(id: String, play: JSON)] = []
        for p in plays where said(p["text"]) != nil || said(p["shortText"]) != nil {
            let key = ident(p["id"]) ?? "\(p["period"]?["number"]?.text ?? "")|\(p["clock"]?["displayValue"]?.text ?? "")|\(p["text"]?.text ?? p["shortText"]?.text ?? "")"
            if let i = out.firstIndex(where: { $0.id == key }) { out[i] = (key, p) } else { out.append((key, p)) }
        }
        func seconds(_ p: JSON) -> Int? {
            let h = JSHaystack(p["clock"]?["displayValue"]?.string ?? "")
            return clockShape.firstMatch(h).map { Int(h.string($0.range(1)!))! * 60 + Int(h.string($0.range(2)!))! }
        }
        return out.stableSorted { a, b in
            if let x = ESPNParse.number(a.play["sequenceNumber"]), let y = ESPNParse.number(b.play["sequenceNumber"]) { return x < y }
            let p = within(a.play["period"]?["number"], 1...20) ?? 0, q = within(b.play["period"]?["number"], 1...20) ?? 0
            if p != q { return p < q }
            if let x = seconds(a.play), let y = seconds(b.play) { return y < x }
            return false
        }
    }

    static func plays(_ data: JSON) -> [MatchEvent] {
        let drives = data["drives"]
        let all = (drives?["previous"]?.array ?? []).flatMap { $0["plays"]?.array ?? [] } + (drives?["current"]?["plays"]?.array ?? [])
        var rows = ordered(all)
        if rows.isEmpty { rows = ordered(data["scoringPlays"]?.array ?? []) }
        return rows.suffix(80).map { id, p in
            let period = within(p["period"]?["number"], 1...20).map { $0 <= 4 ? "Q\($0)" : "OT\($0 - 4)" }
            return MatchEvent(id: id, time: [period, said(p["clock"]?["displayValue"])].compactMap { $0 }.joined(separator: " · "), type: "other",
                              text: said(p["text"]) ?? said(p["shortText"]) ?? "",
                              teamId: ident(p["team"]?["id"]) ?? ident(p["teamParticipants"]?.array?.first { $0["type"]?.string == "offense" }?["id"]) ?? ident(p["start"]?["team"]?["id"]),
                              participantName: said(p["participants"]?[0]?["athlete"]?["displayName"]))
        }
    }

    static func football(_ data: JSON) -> FootballSituation? {
        let header = data["header"]?["competitions"]?[0]
        guard header?["status"]?["type"]?["state"]?.string == "in" else { return nil }
        func present(_ v: JSON?) -> JSON? { v.flatMap { $0.isNull ? nil : $0 } }
        let direct = present(data["situation"]) ?? present(header?["situation"])
        let last = ordered(data["drives"]?["current"]?["plays"]?.array ?? []).last
        // A play that ended the possession says nothing about the next down.
        guard let v = direct ?? last?.play["end"], let down = within(v["down"], 1...4) else { return nil }
        return FootballSituation(source: direct != nil ? "situation" : "last-play", down: down, distance: within(v["distance"], 0...100),
                                 possessionTeamId: ident(v["possession"]?["id"]) ?? ident(v["possession"]) ?? ident(v["team"]?["id"]), yardLine: within(v["yardLine"], 0...100),
                                 yardLineText: said(v["possessionText"]), clock: said(direct != nil ? header?["status"]?["displayClock"] : last?.play["clock"]?["displayValue"]),
                                 period: within(direct != nil ? header?["status"]?["period"] : last?.play["period"]?["number"], 1...20), lastPlayId: direct != nil ? nil : last?.id)
    }

    // MARK: Fighting, tennis

    static func fight(_ league: SportsLeague, _ eventId: String, _ data: JSON, _ days: SportsDays) -> (detail: MatchDetail, fighters: [String])? {
        let ids = JS.split(eventId, "|")
        guard let ev = data["events"]?.array?.first(where: { $0["id"]?.text == ids[0] }), let comp = ev["competitions"]?.array?.first(where: { $0["id"]?.text == (ids.count > 1 ? ids[1] : "") }) else { return nil }
        var cs = comp["competitors"]?.array ?? []
        if cs.contains(where: { $0["type"]?.string == "athlete" }) { cs = cs.stableSorted { (ESPNParse.number($0["order"]) ?? 0).orElse(99) < (ESPNParse.number($1["order"]) ?? 0).orElse(99) } }
        guard cs.count > 1 else { return nil }
        func side(_ c: JSON) -> SportsSide {
            let id = ESPNParse.id(c["id"])
            return SportsSide(id: id, name: first(c["athlete"]?["displayName"]), abbr: first(c["athlete"]?["shortName"]), logo: id.isEmpty ? "" : "https://a.espncdn.com/i/headshots/mma/players/full/\(id).png",
                              score: c["score"]?.string ?? first(c["score"]), winner: c["winner"]?.bool == true)
        }
        let t = comp["status"]?["type"]
        var d = MatchDetail(game: SportsGame(eventId: eventId, league: league.tag, state: .init(rawValue: t?["state"]?.string ?? "") ?? .pre, detail: first(t?["shortDetail"], t?["detail"]),
                                             home: side(cs[0]), away: side(cs[1]), startMs: days.parse(ev["date"]?.string)))
        d.allStats = (cs[0]["records"]?.array ?? []).map { r in
            let other = cs[1]["records"]?.array?.first { $0["name"] == r["name"] }
            let name = r["name"]?.string ?? ""
            return MatchStatRow(label: name == "overall" ? "Overall Record" : name, homeValue: first(r["summary"]).nilIfEmpty ?? "0", awayValue: first(other?["summary"]).nilIfEmpty ?? "0")
        }
        return (d, cs.prefix(2).map { ESPNParse.id($0["id"]) })
    }

    static func fighter(_ d: JSON, _ id: String) -> FighterProfile {
        func s(_ v: JSON?) -> String { first(v).nilIfEmpty ?? "-" }
        return FighterProfile(age: s(d["age"]), height: s(d["displayHeight"]), weight: s(d["displayWeight"]), reach: s(d["displayReach"]), stance: s(d["stance"]?["text"]),
                              fullImage: first(d["images"]?[0]?["href"]).nilIfEmpty ?? "https://a.espncdn.com/i/headshots/mma/players/full/\(id).png")
    }

    static func tennis(_ league: SportsLeague, _ eventId: String, _ data: JSON, _ days: SportsDays) -> MatchDetail? {
        let ids = JS.split(eventId, "|")
        guard ids.count > 1, let ev = data["events"]?.array?.first(where: { ESPNParse.id($0["id"]) == ids[0] }) else { return nil }
        for g in ev["groupings"]?.array ?? [] {
            guard let comp = g["competitions"]?.array?.first(where: { ESPNParse.id($0["id"]) == ids[1] }) else { continue }
            let cs = (comp["competitors"]?.array ?? []).stableSorted { (ESPNParse.number($0["order"]) ?? 0).orElse(99) < (ESPNParse.number($1["order"]) ?? 0).orElse(99) }
            guard cs.count > 1 else { return nil }
            let t = comp["status"]?["type"], round = first(comp["round"]?["displayName"], comp["type"]?["text"]), tour = first(ev["shortName"], ev["name"])
            var game = SportsGame(eventId: eventId, league: league.tag, state: .init(rawValue: t?["state"]?.string ?? "") ?? .pre,
                                  detail: [tour, round, first(t?["shortDetail"], t?["detail"])].filter { !$0.isEmpty }.joined(separator: " · "),
                                  home: ESPNParse.side(cs[0], group: "tennis"), away: ESPNParse.side(cs[1], group: "tennis"), startMs: days.parse(comp["date"]?.string?.nilIfEmpty ?? ev["date"]?.string))
            game.context = SportsContext(id: ESPNParse.id(ev["id"]), name: tour, round: round, draw: first(g["grouping"]?["displayName"], comp["type"]?["text"]), venue: first(ev["venue"]?["displayName"]),
                                         major: ev["major"]?.bool == true, court: comp["court"]?.string ?? first(comp["court"]?["displayName"]),
                                         bestOf: ESPNParse.whole(comp["format"]?["regulation"]?["periods"]).flatMap { $0 == 0 ? nil : $0 })
            var d = MatchDetail(game: game)
            let h = cs[0]["linescores"]?.array ?? [], a = cs[1]["linescores"]?.array ?? []
            func set(_ rows: [JSON], _ i: Int) -> String {
                guard i < rows.count else { return "-" }
                let v = rows[i]["value"].flatMap { $0.isNull ? nil : $0 } ?? rows[i]["displayValue"]
                return v?.double.map(JS.string) ?? v?.text ?? "-"
            }
            d.allStats = (0..<max(h.count, a.count)).map { MatchStatRow(label: "Set \($0 + 1)", homeValue: set(h, $0), awayValue: set(a, $0)) }
            return d
        }
        return nil
    }
}

private extension Double {
    /// JavaScript's `x || fallback`.
    func orElse(_ fallback: Double) -> Double { self == 0 || isNaN ? fallback : self }
}
