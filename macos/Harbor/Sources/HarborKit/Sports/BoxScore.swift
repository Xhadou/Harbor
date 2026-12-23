import Foundation

/// The tables of a box score (match-boxscore.ts).
enum BoxScore {
    private static func text(_ v: JSON?) -> String { v?.string.map { JS.trim($0).take(300) } ?? v?.double.map(JS.string) ?? "" }
    private static func rows(_ v: JSON?, _ cap: Int = 200) -> [JSON] { Array((v?.array ?? []).prefix(cap)) }
    private static func values(_ v: JSON?) -> [String] { rows(v, 40).map { text($0) } }
    private static func stat(_ v: JSON?) -> String { text(v?["displayValue"]).nilIfEmpty ?? text(v?["value"]).nilIfEmpty ?? "—" }

    /// Both teams' figures side by side; what only one has stays, and a zero is a figure.
    static func teamRows(_ home: JSON?, _ away: JSON?) -> [MatchStatRow] {
        func flat(_ box: JSON?) -> (keys: [String], byKey: [String: (label: String, value: String)]) {
            var keys: [String] = [], out: [String: (label: String, value: String)] = [:]
            func visit(_ items: JSON?, _ prefix: String, _ depth: Int) {
                guard depth <= 4, out.count < 200 else { return }
                for s in rows(items) {
                    guard let name = text(s["name"]).nilIfEmpty ?? text(s["label"]).nilIfEmpty ?? text(s["displayName"]).nilIfEmpty else { continue }
                    let key = prefix + "/" + name
                    if s["stats"]?.array != nil { visit(s["stats"], key, depth + 1); continue }
                    if out.updateValue((text(s["label"]).nilIfEmpty ?? text(s["displayName"]).nilIfEmpty ?? name, stat(s)), forKey: key) == nil { keys.append(key) }
                }
            }
            visit(box?["statistics"], "", 0)
            return (keys, out)
        }
        let h = flat(home), a = flat(away)
        return (h.keys + a.keys.filter { h.byKey[$0] == nil }).prefix(200).map {
            MatchStatRow(label: (h.byKey[$0] ?? a.byKey[$0])!.label, homeValue: h.byKey[$0]?.value ?? "—", awayValue: a.byKey[$0]?.value ?? "—")
        }
    }

    static func players(_ box: JSON?) -> [MatchPlayerTable] {
        rows(box?["players"], 4).flatMap { team -> [MatchPlayerTable] in
            let teamId = text(team["team"]?["id"])
            guard !teamId.isEmpty else { return [] }
            return rows(team["statistics"], 30).compactMap { cat in
                let labels = values(cat["labels"]), told = values(cat["descriptions"])
                guard !labels.isEmpty, !labels.contains("") else { return nil }
                var seen = Set<String>()
                let entries = rows(cat["athletes"]).compactMap { e -> MatchPlayerTable.Row? in
                    let a = e["athlete"], id = text(a?["id"])
                    guard let name = text(a?["displayName"]).nilIfEmpty ?? text(a?["fullName"]).nilIfEmpty, !id.isEmpty, !seen.contains(id), e["stats"]?.array != nil, e["didNotPlay"]?.bool != true else { return nil }
                    seen.insert(id)
                    let stats = values(e["stats"]), pos = e["position"]?.object != nil ? e["position"] : a?["position"], face = text(a?["headshot"]?["href"])
                    var p = MatchPlayer(id: id, name: name, jersey: text(e["jersey"]).nilIfEmpty ?? text(a?["jersey"]),
                                        position: text(pos?["abbreviation"]).nilIfEmpty ?? text(pos?["displayName"]).nilIfEmpty ?? text(pos?["name"]), starter: e["starter"]?.bool == true)
                    p.active = e["active"]?.bool
                    p.substitutedIn = false; p.substitutedOut = false
                    p.image = JS.lowercased(face).hasPrefix("https://") ? face : nil
                    return .init(player: p, values: labels.indices.map { $0 < stats.count ? stats[$0].nilIfEmpty ?? "—" : "—" })
                }
                guard !entries.isEmpty else { return nil }
                return MatchPlayerTable(teamId: teamId, name: text(cat["text"]).nilIfEmpty ?? text(cat["displayName"]).nilIfEmpty ?? text(cat["name"]), labels: labels,
                                        descriptions: labels.indices.map { $0 < told.count ? told[$0].nilIfEmpty ?? labels[$0] : labels[$0] }, rows: entries)
            }
        }
    }

    private static let batting = (keys: ["runs", "ballsFaced", "fours", "sixes", "dismissal"], labels: [trKey("Runs"), trKey("Balls faced"), trKey("Fours"), trKey("Sixes"), trKey("Dismissal")])
    private static let bowling = (keys: ["overs", "maidens", "conceded", "wickets", "economyRate"], labels: [trKey("Overs"), trKey("Maidens"), trKey("Runs conceded"), trKey("Wickets"), trKey("Economy")])
    private static func named(_ card: JSON, _ side: SportsSide) -> Bool { [side.abbr, side.name].contains { !$0.isEmpty && $0 == text(card["teamName"]) } }

    /// Cricket keeps its innings apart, and who only stands in the roster didn't play in them.
    static func cricket(_ raw: JSON, _ teams: [(side: SportsSide, roster: [MatchPlayer])]) -> [MatchPlayerTable] {
        var keys: [String] = [], tables: [String: MatchPlayerTable] = [:]
        func add(_ t: MatchPlayerTable) {
            let key = "\(t.teamId):\(t.innings.map(String.init) ?? "unknown"):\(t.name)"
            guard var old = tables[key] else { keys.append(key); tables[key] = t; return }
            for r in t.rows where !old.rows.contains(where: { $0.player.id == r.player.id }) { old.rows.append(r) }
            tables[key] = old
        }
        for card in rows(raw["matchcards"], 12) {
            let head = JS.lowercased(text(card["headline"]))
            guard let team = teams.first(where: { named(card, $0.side) }), head == "batting" || head == "bowling" else { continue }
            let shape = head == "batting" ? batting : bowling
            var seen = Set<String>()
            let players = rows(card["playerDetails"], 30).compactMap { e -> MatchPlayerTable.Row? in
                guard let p = team.roster.first(where: { $0.id == text(e["playerID"]) }), seen.insert(p.id).inserted else { return nil }
                return .init(player: p, values: shape.keys.map { text(e[$0]).nilIfEmpty ?? "—" })
            }
            guard !players.isEmpty else { continue }
            add(MatchPlayerTable(teamId: team.side.id, name: head == "batting" ? trKey("Batting") : trKey("Bowling"), innings: ESPNParse.whole(card["inningsNumber"]).flatMap { (1...4).contains($0) ? $0 : nil },
                                 summary: text(card["total"]).nilIfEmpty, labels: shape.labels, descriptions: shape.labels, rows: players))
        }
        for roster in rows(raw["rosters"], 4) {
            guard let team = teams.first(where: { $0.side.id == text(roster["team"]?["id"]) }) else { continue }
            var order: [String] = [], found: [String: [(row: MatchPlayerTable.Row, place: Double)]] = [:]
            for e in rows(roster["roster"], 40) {
                guard let p = team.roster.first(where: { $0.id == text(e["athlete"]?["id"]) }) else { continue }
                for line in rows(e["linescores"], 4) {
                    var stats: [String: JSON] = [:]
                    for c in rows(line["statistics"]?["categories"], 12) { for s in rows(c["stats"], 100) { if let n = text(s["name"]).nilIfEmpty { stats[n] = s } } }
                    guard let innings = Int(text(stats["inningsNumber"]?["value"]).nilIfEmpty ?? text(line["period"])), (1...4).contains(innings) else { continue }
                    if let period = line["period"], !period.isNull, ESPNParse.number(period) != Double(innings) { continue }
                    for bat in [true, false] where ESPNParse.number(stats[bat ? "batted" : "inningsBowled"]?["value"]) == 1 {
                        let name = bat ? "Batting" : "Bowling", labels = bat ? batting.labels : bowling.labels
                        let names = bat ? batting.keys.dropLast() + ["dismissalCard"] : bowling.keys[...]
                        let key = "\(team.side.id):\(innings):\(name)"
                        if tables[key] == nil { keys.append(key); tables[key] = MatchPlayerTable(teamId: team.side.id, name: name, innings: innings, labels: labels, descriptions: labels, rows: []) }
                        let place = ESPNParse.number(stats[bat ? "battingPosition" : "bowlingPosition"]?["value"]) ?? 0
                        if found[key] == nil { order.append(key) }
                        if !(found[key] ?? []).contains(where: { $0.row.player.id == p.id }) { found[key, default: []].append((.init(player: p, values: names.map { stat(stats[$0]) }), place > 0 ? place : 100)) }
                    }
                }
            }
            for key in order {
                for (row, _) in found[key]!.stableSorted(by: { $0.place < $1.place }) where !tables[key]!.rows.contains(where: { $0.player.id == row.player.id }) { tables[key]!.rows.append(row) }
            }
        }
        return keys.compactMap { tables[$0] }.filter { !$0.rows.isEmpty }.stableSorted { a, b in
            if (a.innings ?? 5) != (b.innings ?? 5) { return (a.innings ?? 5) < (b.innings ?? 5) }
            return a.name != "Bowling" && b.name == "Bowling"
        }
    }

    static func partnerships(_ raw: JSON, _ sides: [SportsSide]) -> [MatchPartnerships] {
        var out: [MatchPartnerships] = []
        for card in rows(raw["matchcards"], 12) where JS.lowercased(text(card["headline"])) == "partnerships" {
            guard let side = sides.first(where: { named(card, $0) }), let innings = ESPNParse.whole(card["inningsNumber"]), (1...4).contains(innings) else { continue }
            let i = out.firstIndex { $0.teamId == side.id && $0.innings == innings }
            var t = i.map { out[$0] } ?? MatchPartnerships(teamId: side.id, innings: innings, rows: [])
            for e in rows(card["playerDetails"], 30) {
                let a = text(e["player1Name"]), b = text(e["player2Name"]), w = text(e["partnershipWicketName"])
                if a.isEmpty || b.isEmpty || w.isEmpty || t.rows.contains(where: { $0.wicket == w && $0.players[0].name == a && $0.players[1].name == b }) { continue }
                func v(_ k: String) -> String { text(e[k]).nilIfEmpty ?? "—" }
                t.rows.append(.init(wicket: w, runs: v("partnershipRuns"), overs: v("partnershipOvers"), players: [.init(name: a, runs: v("player1Runs")), .init(name: b, runs: v("player2Runs"))]))
            }
            if let i { out[i] = t } else if !t.rows.isEmpty { out.append(t) }
        }
        return out.stableSorted { $0.innings < $1.innings }
    }
}
