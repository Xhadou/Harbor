import Foundation

/// TheSportsDB's and OpenDota's schedules, and ESPN's one board for all of football (hub-data.ts, opendota.ts).
enum SportsDbParse {
    static func events(_ rows: [JSON], _ league: SportsLeague, _ days: SportsDays) -> [SportsGame] {
        rows.compactMap { e in
            func s(_ k: String) -> String { e[k]?.text ?? "" }
            if league.isDb, let own = e["idLeague"]?.text?.nilIfEmpty, own != league.path { return nil }
            guard let id = e["idEvent"]?.text?.nilIfEmpty,
                  let ms = days.dbTime(timestamp: e["strTimestamp"]?.text, date: e["dateEvent"]?.text, time: e["strTime"]?.text) else { return nil }
            // A schedule is no live score: what the clock says never makes a game live.
            let done = SportsDays.isFinished(s("strStatus")) || !JS.trim(s("strResult")).isEmpty
            var g = SportsGame(eventId: id, league: league.tag, state: done ? .post : .pre, detail: s("strStatus"), startMs: ms)
            g.home = SportsSide(id: s("idHomeTeam"), name: s("strHomeTeam").nilIfEmpty ?? s("strEvent").nilIfEmpty ?? league.labelEn, logo: s("strHomeTeamBadge"), score: s("intHomeScore"))
            g.away = SportsSide(id: s("idAwayTeam"), name: s("strAwayTeam"), logo: s("strAwayTeamBadge"), score: s("intAwayScore"))
            g.source = "thesportsdb-hub"
            g.dateOnly = SportsDays.dateOnly(timestamp: e["strTimestamp"]?.text, date: e["dateEvent"]?.text, time: e["strTime"]?.text)
            g.artwork = s("strThumb").nilIfEmpty
            g.poster = s("strPoster").nilIfEmpty
            g.context = SportsContext(id: id, name: s("strEvent").nilIfEmpty ?? league.labelEn, round: s("strRound"), venue: s("strVenue"))
            return g
        }
    }

    static func dota(_ rows: [JSON], live: Bool, now: Int) -> [SportsGame] {
        rows.compactMap { m in
            func text(_ k: String) -> String { m[k]?.text.flatMap { $0 == "0" || $0 == "false" ? nil : $0 } ?? "" }
            func number(_ k: String) -> Double { ESPNParse.number(m[k]) ?? 0 }
            let id = text("match_id"), home = text(live ? "team_name_radiant" : "radiant_name"), away = text(live ? "team_name_dire" : "dire_name")
            guard !id.isEmpty, !home.isEmpty, !away.isEmpty, number(live ? "league_id" : "leagueid") != 0 else { return nil }
            if live, number("last_update_time") == 0 || Double(now) - number("last_update_time") * 1000 > 300_000 { return nil }
            let start = number(live ? "activate_time" : "start_time") * 1000
            guard start != 0 else { return nil }
            let seconds = Int(number(live ? "game_time" : "duration"))
            func side(_ name: String, _ radiant: Bool) -> SportsSide {
                SportsSide(id: text(live ? (radiant ? "team_id_radiant" : "team_id_dire") : (radiant ? "radiant_team_id" : "dire_team_id")), name: name, abbr: name,
                           score: m[radiant ? "radiant_score" : "dire_score"]?.text ?? "", winner: !live && m["radiant_win"]?.bool == radiant)
            }
            var g = SportsGame(eventId: id, league: "DOTA2", state: live ? .live : .post,
                               detail: "\(max(0, Int((Double(seconds) / 60).rounded(.down)))):" + String(format: "%02d", max(0, seconds % 60)),
                               home: side(home, true), away: side(away, false), startMs: Int(start))
            g.source = "opendota"
            g.context = SportsContext(id: id, name: text("league_name").nilIfEmpty ?? "\(home) vs \(away)")
            g.artwork = "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/570/header.jpg"
            return g
        }
    }

    /// `parseSoccerBoard`: one answer in place of dozens, each event sorted to its league by name.
    static func soccer(_ events: [JSON], _ data: SportsData, _ days: SportsDays) -> [SportsGame] {
        events.flatMap { e -> [SportsGame] in
            let name = JS.split(e["competitions"]?[0]?["altGameNote"]?.string ?? "", ",")[0]
            let league = data.soccerNames[name].flatMap { key in data.espnLeagues.first { $0.key == key } }
                ?? data.espnLeagues.first { $0.group == "soccer" && JS.lowercased($0.labelEn) == JS.lowercased(name) }
            return league.map { ESPNParse.events([e], $0, days) } ?? []
        }
    }

    // MARK: Search

    /// An event search found (search-events.ts).
    static func hit(_ row: JSON, badge: String?, _ days: SportsDays) -> SportsHit? {
        func s(_ k: String) -> String { JS.trim(row[k]?.string ?? "") }
        let id = s("idEvent"), name = s("strEvent"), day = s("dateEvent")
        var ms: Int?
        if !s("strTimestamp").isEmpty { ms = days.parseOrNil(s("strTimestamp").hasSuffix("Z") ? s("strTimestamp") : s("strTimestamp") + "Z") }
        if ms == nil, !day.isEmpty { ms = days.parseOrNil("\(day)T\(s("strTime").nilIfEmpty ?? "00:00:00")Z") ?? days.parseOrNil("\(day)T00:00:00Z") }
        guard !id.isEmpty, !name.isEmpty, let ms else { return nil }
        return SportsHit(id: id, name: name, league: s("strLeague"), startMs: ms, poster: row["strPoster"]?.string?.nilIfEmpty, thumb: row["strThumb"]?.string?.nilIfEmpty, badge: badge)
    }
}

public struct SportsHit: Codable, Hashable, Sendable, Identifiable {
    public var id: String, name: String, league: String
    public var startMs: Int
    public var poster: String?, thumb: String?, badge: String?
}

public enum SportsText {
    private static let marks = JSRegex(#"\p{M}"#, "gu")
    private static let other = JSRegex(#"[^\p{L}\p{N}]+"#, "gu")
    static func plain(_ s: String) -> String { JS.trim(other.replacingAll(in: marks.replacingAll(in: JS.normalizedNFKD(s), with: ""), with: " ")) }
    /// `normalizeSportsSearch`: accents and Arabic vowel marks don't count.
    public static func search(_ s: String) -> String {
        let bare = marks.replacingAll(in: JS.normalizedNFKD(s), with: "").replacingOccurrences(of: "\u{640}", with: "").replacingOccurrences(of: "\u{649}", with: "\u{64a}")
        return JS.trim(other.replacingAll(in: JS.lowercased(bare), with: " "))
    }
}
