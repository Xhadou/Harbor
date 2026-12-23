import Foundation

/// ESPN's scoreboard, read as the released app reads it (espn-parse.ts, score-detail.ts, card-context.ts).
enum ESPNParse {
    /// `publishedScore`
    static func score(_ v: JSON?) -> String {
        switch v {
        case .string(let s): s
        case .number(let n): JS.string(Double(n) ?? 0)
        case .object(let o): score((o["displayValue"].flatMap { $0.isNull ? nil : $0 }) ?? o["value"])
        default: ""
        }
    }

    /// `String(value ?? "")`
    static func id(_ v: JSON?) -> String { v?.text ?? "" }
    /// `Number(value)`, nil for what is no number.
    static func number(_ v: JSON?) -> Double? {
        switch v {
        case .number(let n): Double(n)
        case .string(let s): JS.trim(s).isEmpty ? 0 : Double(JS.trim(s))
        case .bool(let b): b ? 1 : 0
        case .null: 0
        default: nil
        }
    }
    static func whole(_ v: JSON?) -> Int? { number(v).flatMap { Int(exactly: $0) } }

    /// `publishedScoreDetail`: periods as published, and who serves; nothing is worked out.
    static func periods(_ raw: JSON?, group: String?, into side: inout SportsSide) {
        if let lines = raw?["linescores"]?.array {
            let read = lines.prefix(30).enumerated().compactMap { i, line -> SportsSide.Period? in
                guard line.object != nil else { return nil }
                let value = score(line["displayValue"].flatMap { $0.isNull ? nil : $0 } ?? line["value"])
                guard !value.isEmpty else { return nil }
                let period = number(line["period"]) ?? 0
                return .init(period: period > 0 ? Int(period) : i + 1, value: value, winner: line["winner"]?.bool, tiebreak: score(line["tiebreak"]).nilIfEmpty)
            }
            side.periods = read.isEmpty ? nil : read
        }
        guard group == "tennis" else { return }
        side.currentPoint = score(raw?["currentScore"]).nilIfEmpty
        side.serving = raw?["possession"]?.bool
    }

    /// `publishedSideContext`: the record overall, and a place among the 25 ranked.
    static func standing(_ raw: JSON?, into side: inout SportsSide) {
        let overall = (raw?["records"]?.array ?? []).prefix(12).first { $0["type"]?.string == "total" || $0["name"]?.string == "overall" }
        side.record = overall?["summary"]?.string.map { String(JS.trim($0).take(40)) }?.nilIfEmpty
        side.rank = whole(raw?["curatedRank"]?["current"]).flatMap { (1...25).contains($0) ? $0 : nil }
    }

    static func ordinal(_ v: Int) -> String {
        if (11...13).contains(v % 100) { return "\(v)th" }
        let end = switch v % 10 { case 1: "st"; case 2: "nd"; case 3: "rd"; default: "th" }
        return "\(v)\(end)"
    }

    private static let portraitPaths: [(hosts: Set<String>, path: JSRegex)] = [
        (["a.espncdn.com"], JSRegex(#"^\/i\/headshots\/[a-z0-9-]+\/players\/(?:full|[a-z0-9-]+)\/[^/]+\.(?:png|jpe?g|webp)$"#, "i")),
        (["r2.thesportsdb.com", "www.thesportsdb.com"], JSRegex(#"^\/images\/media\/player\/(?:thumb|cutout)\/[^/]+\.(?:png|jpe?g|webp)$"#, "i")),
        (["thumb.wikimedia.org", "upload.wikimedia.org"], JSRegex(#"^\/wikipedia\/(?:commons|en)\/.*\.(?:[pP][nN][gG]|[jJ][pP][eE]?[gG]|[wW][eE][bB][pP])$"#)),
    ]
    /// `publishedPortraitUrl`: a flag or a team's badge is no portrait.
    static func portrait(_ v: JSON?) -> String {
        guard let text = v?.string, let url = httpsURL(text) else { return "" }
        return portraitPaths.contains { $0.hosts.contains(url.hostname) && $0.path.test(url.path) } ? url.text : ""
    }
    /// A plain https address, without a name, a password or a port in it.
    static func httpsURL(_ text: String?) -> WebURL? {
        guard let text, let url = WebURL(text), url.scheme == "https", url.host == url.hostname, !(URLComponents(string: text)?.percentEncodedUser != nil) else { return nil }
        return url
    }

    private static let athleteUid = JSRegex(#"(?:^|~)a:(\d{1,20})(?:~|$)"#)
    private static let digits = JSRegex(#"^\d{1,20}$"#)
    /// `espnPublishedAthleteId`
    static func athleteId(_ raw: JSON?) -> String {
        let direct = id(raw?["athlete"]?["id"])
        if digits.test(direct) { return direct }
        guard raw?["type"]?.string == "athlete", let uid = raw?["uid"]?.string else { return "" }
        let h = JSHaystack(JS.trim(uid).take(400))
        guard let found = athleteUid.firstMatch(h)?.range(1).map(h.string) else { return "" }
        let own = id(raw?["id"])
        return own.isEmpty || own == found ? found : ""
    }

    static func side(_ c: JSON?, group: String?) -> SportsSide {
        let team = c?["team"], athlete = c?["athlete"], roster = c?["roster"]
        var out = SportsSide()
        standing(c, into: &out)
        periods(c, group: group, into: &out)
        var points = score(c?["score"])
        if points.isEmpty, group == "tennis" {
            let sets = c?["linescores"]?.array ?? []
            points = sets.isEmpty ? "" : String(sets.count { $0["winner"]?.bool == true })
        }
        if points.isEmpty, SportsKinds.field.contains(group ?? ""), let order = c?["order"]?.int { points = ordinal(order) }
        out.score = points
        out.winner = c?["winner"]?.bool == true

        if c?["type"]?.string == "athlete" {
            let headshot = athlete?["headshot"]?.object != nil ? athlete?["headshot"]?["href"] : athlete?["headshot"]
            let face = portrait(headshot)
            out.logo = face.nilIfEmpty ?? athlete?["flag"]?["href"]?.string ?? ""
            if portrait(.string(out.logo)).isEmpty, group == "combat", let own = c?["id"]?.text?.nilIfEmpty {
                out.logo = "https://a.espncdn.com/i/headshots/mma/players/full/\(own).png"
            }
            out.id = athlete?["id"]?.string ?? id(c?["id"])
            out.name = athlete?["displayName"]?.string ?? athlete?["fullName"]?.string ?? ""
            out.abbr = athlete?["shortName"]?.string ?? ""
            out.athleteId = athleteId(c)
            out.athleteSource = "espn"
            out.athleteImage = face.nilIfEmpty
            return out
        }
        // A doubles pair comes as a team without a team, but with a roster.
        if let pair = roster?["displayName"]?.string.map({ JS.trim($0) })?.nilIfEmpty {
            let members = (roster?["athletes"]?.array ?? []).compactMap { entry -> SportsSide.Member? in
                let person = entry["athlete"].flatMap { $0.isNull ? nil : $0 } ?? entry
                let name = JS.trim(person["displayName"]?.string ?? person["fullName"]?.string ?? "")
                return name.isEmpty ? nil : .init(id: id(person["id"]), name: name, flag: person["flag"]?["href"]?.string ?? "")
            }
            out.id = id(c?["id"])
            out.name = pair
            out.abbr = roster?["shortDisplayName"]?.string ?? ""
            out.logo = members.first?.flag ?? ""
            out.members = members.isEmpty ? nil : members
            return out
        }
        out.id = id(team?["id"])
        out.name = team?["displayName"]?.string ?? team?["name"]?.string ?? ""
        out.abbr = team?["abbreviation"]?.string ?? ""
        out.logo = team?["logo"]?.string ?? ""
        return out
    }

    private static let lesserTennis = JSRegex("challenger|itf|futures|utr", "i")
    private static let womens = JSRegex("^women['’]?s", "i")
    private static let mens = JSRegex("^men['’]?s", "i")
    private static let tbd = JSRegex("^tbd$", "i")

    /// The competition of a weekend that stands for it.
    private static func main(_ all: [JSON], _ league: SportsLeague) -> JSON? {
        if let featured = all.first(where: { $0["featured"]?.bool == true }) { return featured }
        guard league.key == "F1" || league.key == "NASCAR" else { return all.first }
        func kind(_ c: JSON) -> String { JS.uppercased(c["type"]?["abbreviation"]?.string ?? "") }
        return all.first { ["RACE", "R"].contains(kind($0)) || kind($0).contains("MAIN") }
            ?? all.first { kind($0).contains("QUAL") || kind($0) == "Q" }
            ?? all.first { kind($0).contains("SPRINT") || kind($0) == "S" }
            ?? all.last
    }

    static func events(_ events: [JSON], _ league: SportsLeague, _ days: SportsDays) -> [SportsGame] {
        var out: [SportsGame] = []
        let group = league.group, isField = SportsKinds.field.contains(group), isTennis = group == "tennis"
        for ev in events where ev.object != nil {
            if isTennis, lesserTennis.test(id(ev["name"])) { continue }
            var grouped: [(JSON, String)] = []
            for g in ev["groupings"]?.array ?? [] {
                let draw = g["grouping"]?["displayName"]?.string ?? ""
                // The majors give both tours in each answer.
                if isTennis, (league.path == "tennis/atp" && womens.test(draw)) || (league.path == "tennis/wta" && mens.test(draw)) { continue }
                grouped += (g["competitions"]?.array ?? []).map { ($0, draw) }
            }
            let all: [(JSON, String?)] = grouped.isEmpty ? (ev["competitions"]?.array ?? []).map { ($0, nil) } : grouped.map { ($0, $1) }
            guard !all.isEmpty else { continue }
            let chosen: [(JSON, String?)]
            if group == "combat" || isTennis {
                chosen = all
            } else if let one = main(all.map(\.0), league) {
                chosen = [(one, all.first { $0.0 == one }?.1)]
            } else { chosen = [] }

            for (comp, draw) in chosen {
                let cs = comp["competitors"]?.array ?? []
                if cs.count < 2, !isField { continue }
                let home: JSON?, away: JSON?
                if cs.contains(where: { $0["type"]?.string == "athlete" }) {
                    let sorted = cs.stableSorted { order($0, 99) < order($1, 99) }
                    home = sorted.first
                    away = sorted.count > 1 ? sorted[1] : nil
                } else {
                    home = cs.first { $0["homeAway"]?.string == "home" } ?? cs.first
                    away = cs.first { $0["homeAway"]?.string == "away" } ?? cs.dropFirst().first
                }
                if home == nil || away == nil, !isField { continue }
                if id(home?["id"]).hasPrefix("-"), id(away?["id"]).hasPrefix("-") { continue }
                let h = side(home, group: group), a = side(away, group: group)
                if isTennis, [h, a].contains(where: { JS.trim($0.name).isEmpty || tbd.test(JS.trim($0.name)) }) { continue }

                let type = comp["status"]?["type"]
                let own = group == "combat" || isTennis ? "\(ev["id"]?.text ?? "undefined")|\(comp["id"]?.text ?? "undefined")" : ev["id"]?.text ?? "\(league.key)-\(out.count)"
                var game = SportsGame(eventId: own, league: league.tag, state: .init(rawValue: type?["state"]?.string ?? "") ?? .pre,
                                      detail: type?["shortDetail"]?.string ?? type?["detail"]?.string ?? "", home: h, away: a,
                                      startMs: days.parse(comp["date"]?.string?.nilIfEmpty ?? ev["date"]?.string))
                if isField, cs.count > 2 {
                    game.field = cs.stableSorted { order($0, 999) < order($1, 999) }.map { side($0, group: group) }.filter { !JS.trim($0.name).isEmpty }
                }
                game.broadcasts = (comp["broadcasts"]?.array ?? []).flatMap { ($0["names"]?.array ?? []).compactMap(\.string) }
                let round = comp["round"]?["displayName"]?.string ?? ""
                let venue = comp["venue"]?["fullName"]?.string?.nilIfEmpty ?? ev["venue"]?["displayName"]?.string ?? ""
                let named = isTennis || group == "combat" || isField
                if named || !venue.isEmpty || !round.isEmpty {
                    game.context = SportsContext(id: id(ev["id"]), name: named ? ev["name"]?.string?.nilIfEmpty ?? ev["shortName"]?.string ?? "" : "", round: round,
                                                 draw: draw ?? comp["type"]?["text"]?.string ?? "", venue: venue, major: ev["major"]?.bool == true)
                }
                out.append(game)
            }
        }
        return out
    }
    static func order(_ c: JSON, _ fallback: Double) -> Double { c["order"].flatMap { $0.isNull ? nil : number($0) } ?? fallback }
}
