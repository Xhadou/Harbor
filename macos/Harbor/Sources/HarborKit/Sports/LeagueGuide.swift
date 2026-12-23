import Foundation

/// Reads what the sources of a competition's facts publish, without taking anything for granted.
enum Published {
    static func str(_ v: JSON?, _ max: Int = 500) -> String { v?.string.map { JS.trim($0).take(max) } ?? "" }
    /// A number says something too.
    static func text(_ v: JSON?, _ max: Int = 500) -> String { v?.string.map { JS.trim($0).take(max) } ?? v?.double.map(JS.string) ?? "" }
    static func number(_ v: JSON?) -> Double? { text(v).isEmpty ? nil : ESPNParse.number(v) }
    static func rows(_ v: JSON?, _ max: Int = 200) -> [JSON] { Array((v?.array ?? []).prefix(max)) }

    private static let digits = JSRegex(#"^\d{1,16}$"#), www = JSRegex(#"^www\."#, "i"), bare = JSRegex(#"^[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:\/|$)"#, "i")
    private static let local = JSRegex(#"(^[\d.]+$|:|\.local$|\.localhost$)"#, "i")
    static func id(_ v: JSON?) -> String { let t = text(v); return digits.test(t) ? t : "" }

    /// `publicCompetitionUrl`: a page of the open internet, asked over https.
    static func page(_ v: JSON?, bare allowed: Bool = false) -> String? {
        let t = str(v, 2000)
        guard !t.isEmpty, let u = WebURL(www.test(t) || (allowed && bare.test(t)) ? "https://\(t)" : t), ["http", "https"].contains(u.scheme), u.host == u.hostname, u.hostname.contains("."),
              !local.test(u.hostname), var c = URLComponents(string: u.text), c.percentEncodedUser == nil, c.percentEncodedPassword == nil else { return nil }
        c.scheme = "https"
        return c.string
    }
    private static let db = JSRegex(#"^(?:r2\.|www\.)?thesportsdb\.com$"#), cdn = JSRegex(#"(?:^|\.)espncdn\.com$"#)
    /// Artwork that is the database's own.
    static func artwork(_ v: JSON?) -> String? { page(v).flatMap { u in WebURL(u).flatMap { db.test($0.hostname) ? u : nil } } }
    static func eventImage(_ v: JSON?) -> String? {
        page(v).flatMap { u in WebURL(u).flatMap { (db.test($0.hostname) && $0.path.hasPrefix("/images/media/")) || (cdn.test($0.hostname) && $0.path.hasPrefix("/i/teamlogos/")) ? u : nil } }
    }
    private static let tube = JSRegex(#"^(?:www\.|m\.)?youtube\.com$"#), videoId = JSRegex("^[a-zA-Z0-9_-]{11}$")
    static func video(_ v: JSON?) -> String? {
        guard let u = page(v).flatMap({ WebURL($0) }), let id = u.hostname == "youtu.be" ? String(u.path.dropFirst()) : tube.test(u.hostname) && u.path == "/watch" ? u.parameter("v") : nil, videoId.test(id) else { return nil }
        return "https://www.youtube.com/watch?v=\(id)"
    }
}

/// Somebody who competes, as the source names them.
public struct SportsAthlete: Codable, Hashable, Sendable, Identifiable {
    /// Empty where the source gives none.
    public var athleteId: String
    public var name: String
    /// espn, thesportsdb
    public var source: String
    public var image: String?
    public var id: String { "\(source):\(athleteId.isEmpty ? name : athleteId)" }
    enum CodingKeys: String, CodingKey { case athleteId = "id", name, source, image }
    public init(athleteId: String, name: String, source: String, image: String? = nil) { self.athleteId = athleteId; self.name = name; self.source = source; self.image = image }
}

/// A race, a tournament, a day of cycling: when, who and how it ended (competition-metadata.ts).
public struct CompetitionInfo: Codable, Hashable, Sendable {
    public struct Session: Codable, Hashable, Sendable, Identifiable { public var id: String, name: String; public var startMs: Int; public var status: String }
    public struct Entrant: Codable, Hashable, Sendable, Identifiable {
        public var id: String, name: String
        public var position: Int?
        public var result: String
        public var team: String?
        public var athletes: [SportsAthlete]?
    }
    public struct Place: Codable, Hashable, Sendable { public var name: String; public var location: String?, image: String?, website: String? }
    public var source: String
    public var sessions: [Session]
    public var entrants: [Entrant] = []
    public var results = false
    public var resultText: String?, description: String?
    public var venue: Place?
    public var website: String?, sourceUrl: String?
    public var partial: Bool?

    /// What the schedule already says.
    public init(_ g: SportsGame, _ league: SportsLeague?) {
        source = league?.isDb == true ? "thesportsdb" : "schedule"
        sessions = [Session(id: g.eventId, name: g.context?.name.nilIfEmpty ?? g.home.name, startMs: g.startMs, status: g.detail)]
        venue = (g.context?.venue).flatMap(\.nilIfEmpty).map { Place(name: $0) }
    }

    private static let line = JSRegex(#"\r?\n"#, "g"), tab = JSRegex(#"\t+"#, "g"), digits = JSRegex(#"^\d+$"#)

    /// Two at the same place drove together.
    static func results(_ j: JSON?, _ event: String) -> [Entrant] {
        var order: [String] = [], groups: [String: Entrant] = [:]
        for r in Published.rows(j) {
            let name = Published.str(r["strPlayer"])
            guard Published.str(r["idEvent"]) == event, !name.isEmpty else { continue }
            let n = ESPNParse.whole(r["intPosition"]).flatMap { $0 > 0 ? $0 : nil }
            let key = n.map { "position:\($0)" } ?? "result:\(Published.str(r["idResult"]).nilIfEmpty ?? Published.str(r["idPlayer"]))"
            let detail = Published.str(r["strDetail"]), result = (detail == name ? "" : detail).nilIfEmpty ?? Published.str(r["strResult"])
            let who = SportsAthlete(athleteId: Published.id(r["idPlayer"]), name: name, source: "thesportsdb", image: ESPNParse.portrait(r["strCutout"]).nilIfEmpty ?? ESPNParse.portrait(r["strThumb"]).nilIfEmpty)
            if var had = groups[key] {
                if !JS.split(had.name, " / ").contains(name) { had.name += " / \(name)" }
                if had.result.isEmpty { had.result = result }
                if had.athletes?.contains(where: { $0.athleteId == who.athleteId && $0.name == name }) == false { had.athletes?.append(who) }
                groups[key] = had
            } else { order.append(key); groups[key] = Entrant(id: key, name: name, position: n, result: result, athletes: [who]) }
        }
        return order.map { groups[$0]! }.stableSorted { ($0.position ?? 999) < ($1.position ?? 999) }
    }

    /// The whole classification, written as a table in the event's text.
    static func classification(_ text: String?) -> [Entrant] {
        var at: [Int: Entrant] = [:]
        for l in JS.split(line.replacingAll(in: JS.trim(text ?? "").take(12000), with: "\u{1}"), "\u{1}").prefix(200) {
            let c = JS.split(tab.replacingAll(in: l, with: "\u{1}"), "\u{1}").map { let t = JS.trim($0); return t.hasPrefix("/") ? String(t.dropFirst()) : t }
            guard c.count >= 3, digits.test(c[0]), !c[1].isEmpty, let n = Int(c[0]), (1...200).contains(n) else { continue }
            at[n] = Entrant(id: "position:\(n)", name: JS.split(c[1], "/").map { JS.trim($0) }.filter { !$0.isEmpty }.joined(separator: " / "), position: n, result: c.last!, team: c.count > 3 ? c[2] : nil)
        }
        return at.keys.sorted().map { at[$0]! }
    }

    private static let mark = JSRegex(#"\p{M}"#, "gu"), space = JSRegex(#"\s+"#, "g")
    private static func person(_ n: String) -> String { JS.trim(space.replacingAll(in: JS.lowercased(mark.replacingAll(in: JS.normalizedNFKD(n), with: "")), with: " ")) }
    /// `mergeCompetitionEntrants`: the longer list, with the people the shorter one knows.
    static func merge(_ published: [Entrant], _ structured: [Entrant]) -> [Entrant] {
        guard published.count > structured.count else { return structured }
        let people = structured.flatMap { $0.athletes ?? [] }
        return published.map { e in
            let who = JS.split(e.name, " / ").compactMap { n -> SportsAthlete? in
                let same = people.filter { person($0.name) == person(n) }
                return Set(same.map { "\($0.source):\($0.athleteId)" }).count == 1 ? same[0] : nil
            }
            var e = e
            if !who.isEmpty { e.athletes = who }
            return e
        }
    }

    static func db(_ g: SportsGame, _ league: SportsLeague, event e: JSON, venue v: JSON? = nil, league l: JSON? = nil, results r: JSON? = nil) -> CompetitionInfo {
        typealias P = Published
        var out = CompetitionInfo(g, league)
        guard P.str(e["idEvent"]) == g.eventId, P.str(e["idLeague"]) == league.path else { return out }
        let here = !P.id(e["idVenue"]).isEmpty && P.str(v?["idVenue"]) == P.str(e["idVenue"])
        out.source = "thesportsdb"
        out.sessions[0].name = P.str(e["strEvent"]).nilIfEmpty ?? out.sessions[0].name
        out.sessions[0].status = P.str(e["strStatus"]).nilIfEmpty ?? g.detail
        out.entrants = merge(classification(e["strResult"]?.string), results(r, g.eventId))
        let said = P.str(e["strResult"], 12000)
        out.results = !out.entrants.isEmpty || !said.isEmpty
        out.resultText = out.entrants.isEmpty ? said.nilIfEmpty : nil
        out.description = P.str(e["strDescriptionEN"], 5000).nilIfEmpty
        out.venue = (P.str(e["strVenue"]).nilIfEmpty ?? (here ? P.str(v?["strVenue"]).nilIfEmpty : nil) ?? g.context?.venue.nilIfEmpty).map {
            Place(name: $0, location: (here ? P.str(v?["strLocation"]).nilIfEmpty : nil) ?? [P.str(e["strCity"]), P.str(e["strCountry"])].filter { !$0.isEmpty }.joined(separator: ", ").nilIfEmpty,
                  image: here ? P.artwork(v?["strThumb"]) : nil, website: here ? P.page(v?["strWebsite"]) : nil)
        }
        out.website = P.str(l?["idLeague"]) == league.path ? P.page(l?["strWebsite"]) : nil
        out.sourceUrl = "https://www.thesportsdb.com/event/\(g.eventId)"
        return out
    }

    static func espn(_ g: SportsGame, _ data: JSON, _ days: SportsDays) -> CompetitionInfo {
        typealias P = Published
        let parts = JS.split(g.eventId, "|"), id = g.context?.id.nilIfEmpty ?? parts[0]
        let all = P.rows(P.rows(data["events"]).first { P.str($0["id"]) == id }?["competitions"])
        var out = CompetitionInfo(g, nil)
        guard !all.isEmpty else { return out }
        let one = all.first { parts.count > 1 && P.str($0["id"]) == parts[1] } ?? all.first { $0["type"]?["abbreviation"]?.string == "Race" } ?? all.last { !P.rows($0["competitors"]).isEmpty }
        out.source = "espn"
        out.sessions = all.map { c in
            Session(id: P.str(c["id"]), name: P.str(c["type"]?["text"]).nilIfEmpty ?? P.str(c["type"]?["abbreviation"]).nilIfEmpty ?? g.context?.name ?? "", startMs: { let ms = days.parse(P.str(c["date"])); return ms == 0 ? g.startMs : ms }(), status: P.str(c["status"]?["type"]?["shortDetail"]))
        }
        out.entrants = P.rows(one?["competitors"]).compactMap { c in
            let own = P.str(c["athlete"]?["displayName"])
            guard let name = own.nilIfEmpty ?? P.str(c["team"]?["displayName"]).nilIfEmpty else { return nil }
            let head = c["athlete"]?["headshot"]
            return Entrant(id: P.str(c["id"]), name: name, position: ESPNParse.whole(c["order"]).flatMap { $0 == 0 ? nil : $0 }, result: P.str(c["score"]),
                           athletes: own.isEmpty || c["type"]?.string == "team" ? nil : [SportsAthlete(athleteId: ESPNParse.athleteId(c), name: own, source: "espn", image: ESPNParse.portrait(head?["href"] ?? head).nilIfEmpty)])
        }.stableSorted { ($0.position ?? 999) < ($1.position ?? 999) }
        out.results = one?["status"]?["type"]?["completed"]?.bool == true
        return out
    }
}

/// An event of TheSportsDB in full (event-enrichment.ts). Nothing the source didn't say is guessed at.
public struct PublishedEvent: Hashable, Sendable {
    public var game: SportsGame
    public var sourceUrl: String
    public var description: String?, resultText: String?
    public var entrants: [CompetitionInfo.Entrant]?
    public var venue: String?
    public var season: String?, round: String?
    public var square: String?, banner: String?
    /// A page with a video, opened outside.
    public var videoUrl: String?
    public var partial = false

    private static let points = JSRegex(#"^\d+(?:[./:]\d+)*$"#), digits = JSRegex(#"^\d+$"#)
    private static func score(_ v: JSON?) -> String? { let t = Published.text(v, 24); return points.test(t) ? t : nil }

    init?(_ g: SportsGame, _ league: SportsLeague, _ e: JSON, _ days: SportsDays) {
        typealias P = Published
        guard !P.id(.string(g.eventId)).isEmpty, league.isDb, P.id(e["idEvent"]) == g.eventId, P.id(e["idLeague"]) == league.path else { return nil }
        func side(_ s: String, _ was: SportsSide) -> SportsSide {
            let id = P.id(e["id\(s)Team"]), name = P.str(e["str\(s)Team"])
            let same = !id.isEmpty && !was.id.isEmpty ? id == was.id : name.isEmpty || JS.lowercased(name) == JS.lowercased(was.name)
            return SportsSide(id: id.nilIfEmpty ?? (same ? was.id : ""), name: name.nilIfEmpty ?? was.name, abbr: same ? was.abbr : "",
                              logo: P.eventImage(e["str\(s)TeamBadge"]) ?? (same ? P.eventImage(.string(was.logo)) : nil) ?? "",
                              score: Self.score(e["int\(s)Score"]) ?? (same ? Self.score(.string(was.score)) : nil) ?? "")
        }
        let status = P.str(e["strStatus"], 100).nilIfEmpty ?? g.detail
        let done = SportsDays.isFinished(status) || !P.str(e["strResult"]).isEmpty
        var home = side("Home", g.home), away = side("Away", g.away)
        if done, let a = Int(home.score), let b = Int(away.score), Self.digits.test(home.score), Self.digits.test(away.score) { home.winner = a > b; away.winner = b > a }
        round = P.str(e["strRound"], 80).nilIfEmpty
        venue = P.str(e["strVenue"]).nilIfEmpty ?? g.context?.venue.nilIfEmpty
        var out = g
        out.source = "thesportsdb-hub"; out.state = done ? .post : .pre; out.detail = status; out.home = home; out.away = away
        out.startMs = days.dbTime(timestamp: e["strTimestamp"]?.string, date: e["dateEvent"]?.string, time: e["strTime"]?.string) ?? g.startMs
        out.artwork = P.eventImage(e["strThumb"]) ?? P.eventImage(e["strFanart"]) ?? P.eventImage(g.artwork.map { .string($0) })
        out.poster = P.eventImage(e["strPoster"]) ?? P.eventImage(g.poster.map { .string($0) })
        var c = SportsContext(id: g.eventId, name: P.str(e["strEvent"]).nilIfEmpty ?? g.context?.name.nilIfEmpty ?? home.name, round: round ?? g.context?.round ?? "", venue: venue ?? "")
        c.draw = P.str(e["strGroup"]).nilIfEmpty ?? g.context?.draw ?? ""; c.major = g.context?.major ?? false
        out.context = c
        game = out
        sourceUrl = "https://www.thesportsdb.com/event/\(g.eventId)"
        description = P.str(e["strDescriptionEN"], 8000).nilIfEmpty
        resultText = P.str(e["strResult"], 12000).nilIfEmpty
        season = P.str(e["strSeason"], 80).nilIfEmpty
        square = P.eventImage(e["strSquare"]); banner = P.eventImage(e["strBanner"]); videoUrl = P.video(e["strVideo"])
    }

    /// The people of a result, else the table in its text.
    public var classification: [CompetitionInfo.Entrant] { entrants ?? CompetitionInfo.classification(resultText) }
}

/// A competition with its teams, people and table (league-metadata.ts).
public struct LeagueGuide: Sendable, Hashable {
    public struct Team: Sendable, Hashable, Identifiable {
        public var team: SportsTeam
        public var location: String?, country: String?
        public var venue: String?
        public var website: String?, sourceUrl: String?
        public var id: String { team.id }
    }
    public var key: String
    public var name: String
    /// espn, thesportsdb, catalog
    public var provider: String
    public var logo: String?, banner: String?, description: String?, country: String?, season: String?, website: String?, sourceUrl: String?
    public var founded: Int?
    public var teams: [Team] = []
    public var athletes: [SportsAthlete] = []
    public var standings: SportsStandings?
    public var partial = false
    /// The open door shows only a part of it.
    public var limited = false

    private static let espnPath = JSRegex(#"^[a-z-]+\/[a-z0-9._-]+$"#)
    public init(_ l: SportsLeague) {
        key = l.key; name = l.labelEn.nilIfEmpty ?? l.label
        provider = l.isDb ? "thesportsdb" : Self.espnPath.test(l.path) ? "espn" : "catalog"
        logo = Published.page(.string(l.logo), bare: true); website = Published.page(l.site.map { .string($0) }, bare: true)
    }

    private static func link(_ v: JSON?, _ rel: String) -> String? {
        Published.rows(v, 2000).filter { $0["rel"]?.array?.contains { $0.string == rel } == true }.lazy.compactMap { Published.page($0["href"], bare: true) }.first
    }
    private static func image(_ v: JSON?) -> String? {
        let l = Published.rows(v, 2000)
        return Published.page(l.first { $0["rel"]?.array?.contains { $0.string == "default" } == true }?["href"], bare: true) ?? Published.page(l.first?["href"], bare: true)
    }
    private static let leagueUid = JSRegex(#"(?:^|~)l:(\d+)(?:~|$)"#)
    private static func league(in uid: String) -> String? { let h = JSHaystack(uid); return leagueUid.firstMatch(h)?.range(1).map(h.string) }

    static func espn(_ l: SportsLeague, info raw: JSON, teams teamData: JSON, table: JSON, _ data: SportsData) -> LeagueGuide {
        typealias P = Published
        var out = LeagueGuide(l)
        let slug = JS.lowercased(JS.split(l.path, "/").last ?? "")
        func own(_ j: JSON) -> JSON? {
            (P.rows(j["leagues"], 2000) + P.rows(j["sports"], 2000).flatMap { P.rows($0["leagues"], 2000) }).first { JS.lowercased(P.text($0["slug"])) == slug }
        }
        let info = own(raw), candidate = own(teamData), a = P.text(info?["id"]), b = P.text(candidate?["id"])
        let catalog = !a.isEmpty && !b.isEmpty && a != b ? nil : candidate
        let id = a.nilIfEmpty ?? P.text(catalog?["id"]), tableId = league(in: P.text(table["uid"]))
        let foreign = !id.isEmpty && tableId != nil && tableId != id, table = foreign ? JSON.object([:]) : table
        out.standings = SportsStandings.parse(table, l)
        func season(_ v: JSON?) -> String? { P.text(v?["displayName"]).nilIfEmpty ?? P.text(v?["year"]).nilIfEmpty }
        out.season = out.standings?.season.nilIfEmpty ?? season(info?["season"]) ?? season(catalog?["season"])
        out.name = P.text(info?["name"]).nilIfEmpty ?? P.text(catalog?["name"]).nilIfEmpty ?? out.standings?.leagueName.nilIfEmpty ?? out.name
        out.logo = image(info?["logos"]) ?? image(catalog?["logos"]) ?? out.logo
        out.description = P.text(info?["description"], 6000).nilIfEmpty
        out.country = P.text(info?["country"]?["name"]).nilIfEmpty
        out.sourceUrl = link(info?["links"], "standings") ?? link(info?["links"], "index") ?? link(table["links"], "standings")
        out.website = P.page(info?["officialWebsite"], bare: true) ?? out.website
        var details: [String: JSON] = [:], teams: [String: SportsTeam] = [:]
        func visit(_ d: JSON, _ depth: Int, _ found: inout [String: JSON]) {
            guard depth <= 8 else { return }
            for r in P.rows(d["teams"], 2000) + P.rows(d["standings"]?["entries"], 2000) {
                let t = r["team"].flatMap(\.given) ?? r, id = P.text(t["id"])
                if !id.isEmpty, found[id] == nil, found.count < 2000 { found[id] = t }
            }
            for c in P.rows(d["children"], 2000) { visit(c, depth + 1, &found) }
        }
        for part in [table, catalog ?? .object([:])] {
            var found: [String: JSON] = [:]
            visit(part, 0, &found)
            details.merge(found) { $1 }
            for t in TeamParse.teams(part, l, data) { teams[t.teamId] = t }
        }
        out.teams = teams.values.map { t in
            let r = details[t.teamId], link = link(r?["links"], "clubhouse")
            var t = t
            t.logo = P.page(.string(t.logo), bare: true) ?? ""
            return Team(team: t, location: P.text(r?["location"]).nilIfEmpty, country: P.text(r?["country"]?["name"]).nilIfEmpty, venue: P.text(r?["venue"]?["fullName"]).nilIfEmpty, website: P.page(r?["officialWebsite"], bare: true), sourceUrl: link)
        }.sorted { JS.localeBefore($0.team.name, $1.team.name) || ($0.team.name == $1.team.name && $0.team.teamId < $1.team.teamId) }
        var people: [String: SportsAthlete] = [:]
        for r in out.standings?.groups.flatMap(\.rows) ?? [] where r.athleteId != nil {
            let who = SportsAthlete(athleteId: r.athleteId!, name: r.name, source: "espn", image: r.athleteImage)
            people[who.athleteId.nilIfEmpty ?? who.name] = who
        }
        if info != nil {
            for c in P.rows(raw["events"], 2000).flatMap({ P.rows($0["competitions"], 2000) }) {
                for e in P.rows(c["competitors"], 2000) where e["type"]?.string == "athlete" {
                    if let own = league(in: P.text(e["uid"])), !id.isEmpty, own != id { continue }
                    guard let name = P.text(e["athlete"]?["displayName"]).nilIfEmpty ?? P.text(e["athlete"]?["fullName"]).nilIfEmpty else { continue }
                    let who = ESPNParse.athleteId(e), key = who.nilIfEmpty ?? name, head = e["athlete"]?["headshot"]
                    if people[key] == nil { people[key] = SportsAthlete(athleteId: who, name: name, source: "espn", image: ESPNParse.portrait(head?["href"] ?? head).nilIfEmpty) }
                }
            }
        }
        out.athletes = Array(people.values.sorted { JS.localeBefore($0.name, $1.name) || ($0.name == $1.name && $0.athleteId < $1.athleteId) }.prefix(2000))
        out.partial = (raw.object?.isEmpty == false && info == nil) || (teamData.object?.isEmpty == false && catalog == nil) || foreign
        return out
    }

    private static let stats = [("intPlayed", "gamesPlayed", "Played", "P"), ("intWin", "wins", "Wins", "W"), ("intDraw", "ties", "Draws", "D"), ("intLoss", "losses", "Losses", "L"),
                                ("intGoalsFor", "pointsFor", "For", "F"), ("intGoalsAgainst", "pointsAgainst", "Against", "A"), ("intGoalDifference", "pointDifferential", "Difference", "DIFF"), ("intPoints", "points", "Points", "PTS")]
    private static let digits = JSRegex(#"^\d+$"#)

    static func db(_ l: SportsLeague, info: JSON, teams teamData: JSON, table: JSON) -> LeagueGuide {
        typealias P = Published
        var out = LeagueGuide(l)
        out.limited = true
        let league = P.rows(info["leagues"], 2000).first { P.text($0["idLeague"]) == l.path }
        func page(_ v: JSON?) -> String? { P.page(v, bare: true) }
        if let league {
            out.name = P.text(league["strLeague"]).nilIfEmpty ?? out.name
            out.description = P.text(league["strDescriptionEN"], 6000).nilIfEmpty
            out.country = P.text(league["strCountry"]).nilIfEmpty
            out.season = P.text(league["strCurrentSeason"]).nilIfEmpty
            out.website = page(league["strWebsite"]) ?? out.website
            out.sourceUrl = "https://www.thesportsdb.com/league/\(l.path)"
            out.logo = page(league["strBadge"]) ?? page(league["strLogo"]) ?? out.logo
            out.banner = page(league["strFanart1"]) ?? page(league["strBanner"])
            out.founded = P.number(league["intFormedYear"]).map { Int($0) }
        }
        let keys = ["idLeague"] + (2...7).map { "idLeague\($0)" }, raw = P.rows(teamData["teams"], 2000)
        var teams: [String: Team] = [:]
        for r in raw where keys.contains(where: { P.text(r[$0]) == l.path }) {
            let id = P.text(r["idTeam"]), name = P.text(r["strTeam"]), short = P.text(r["strTeamShort"])
            guard digits.test(id), !name.isEmpty else { continue }
            teams[id] = Team(team: SportsTeam(teamId: id, leagueKey: l.key, group: l.group, name: name, abbr: short, logo: page(r["strBadge"]) ?? page(r["strTeamBadge"]) ?? "", shortName: short.nilIfEmpty ?? name),
                             location: P.text(r["strLocation"]).nilIfEmpty, country: P.text(r["strCountry"]).nilIfEmpty, venue: P.text(r["strStadium"]).nilIfEmpty, website: page(r["strWebsite"]), sourceUrl: "https://www.thesportsdb.com/team/\(id)")
        }
        let rows = P.rows(table["table"], 2000).filter { P.text($0["idLeague"]) == l.path && out.season != nil && P.text($0["strSeason"]) == out.season && digits.test(P.text($0["idTeam"])) && !P.text($0["strTeam"]).isEmpty }
        var order: [String] = [], groups: [String: [JSON]] = [:]
        for r in rows {
            let id = P.text(r["idTeam"]), name = P.text(r["strTeam"])
            let t = teams[id] ?? Team(team: SportsTeam(teamId: id, leagueKey: l.key, group: l.group, name: name, logo: page(r["strBadge"]) ?? "", shortName: name), sourceUrl: "https://www.thesportsdb.com/team/\(id)")
            teams[id] = t
            var cells: [JSON] = stats.compactMap { f, n, label, abbr in
                P.number(r[f]).map { ["name": .string(n), "displayName": .string(label), "abbreviation": .string(abbr), "value": .number(JS.string($0)), "displayValue": .string(P.text(r[f]))] }
            }
            if let rank = P.number(r["intRank"]) { cells.insert(["name": "rank", "value": .number(JS.string(rank)), "displayValue": .string(P.text(r["intRank"]))], at: 0) }
            let g = P.text(r["strGroup"]).nilIfEmpty ?? out.name
            if groups[g] == nil { order.append(g) }
            groups[g, default: []].append(["team": ["id": .string(id), "displayName": .string(t.team.name), "shortDisplayName": .string(t.team.shortName ?? t.team.name), "abbreviation": .string(t.team.abbr),
                                                    "logos": t.team.logo.isEmpty ? .array([]) : .array([["href": .string(t.team.logo)]])], "stats": .array(cells), "note": ["description": .string(P.text(r["strDescription"]))]])
        }
        out.standings = SportsStandings.parse(["name": .string(out.name), "season": ["displayName": .string(out.season ?? "")], "children": .array(order.map { ["id": .string($0), "name": .string($0), "standings": ["entries": .array(groups[$0]!)]] })], l)
        out.teams = teams.values.sorted { JS.localeBefore($0.team.name, $1.team.name) || ($0.team.name == $1.team.name && $0.team.teamId < $1.team.teamId) }
        out.partial = (!P.rows(info["leagues"]).isEmpty && league == nil) || raw.contains { r in !keys.contains { P.text(r[$0]) == l.path } } || (!P.rows(table["table"]).isEmpty && rows.isEmpty)
        return out
    }
}

/// The pages' lookups, each kept for as long as it is good.
public actor SportsGuides {
    private let feed: SportsFeed
    private var competitions: [String: (until: Int, value: CompetitionInfo)] = [:], events: [String: (until: Int, value: PublishedEvent?)] = [:], leagues: [String: (at: Int, value: LeagueGuide)] = [:]
    public init(_ feed: SportsFeed) { self.feed = feed }

    private static let racing = JSRegex(#"^(racing|golf)\/[a-z0-9-]+$"#), year = JSRegex(#"^\d{4}(?:[-/]\d{2,4})?$"#)

    /// nil when nobody answered.
    public func competition(_ g: SportsGame, _ l: SportsLeague, force: Bool = false) async -> CompetitionInfo? {
        let key = "\(l.path):\(g.id)", now = feed.days.now()
        if !force, let hit = competitions[key], hit.until > now { return hit.value }
        guard var out = await ask(g, l) else { return competitions[key]?.value }
        let partial = out.partial == true
        if !partial { out.partial = nil }
        competitions[key] = (now + (partial ? 30_000 : g.state == .live ? 25_000 : 600_000), out)
        return out
    }
    private func ask(_ g: SportsGame, _ l: SportsLeague) async -> CompetitionInfo? {
        guard l.isDb else {
            guard Self.racing.test(l.path) else { return CompetitionInfo(g, l) }
            // The day's board has the whole weekend.
            let day = isoOf(g.startMs).prefix(10).replacingOccurrences(of: "-", with: "")
            return await feed.http.jsonOrNil("\(SportsFeed.site)/\(l.path)/scoreboard?dates=\(day)&limit=100").map { CompetitionInfo.espn(g, $0, feed.days) }
        }
        guard !Published.id(.string(g.eventId)).isEmpty else { return CompetitionInfo(g, l) }
        guard let data = try? await feed.db.get("lookupevent.php?id=\(g.eventId)", keep: 25_000) else { return nil }
        guard let e = Published.rows(data["events"]).first(where: { Published.str($0["idEvent"]) == g.eventId && Published.str($0["idLeague"]) == l.path }) else { return CompetitionInfo(g, l) }
        let venue = Published.id(e["idVenue"]), done = SportsDays.isFinished(e["strStatus"]?.string) || !Published.str(e["strResult"]).isEmpty
        async let place: JSON? = venue.isEmpty ? .object([:]) : try? feed.db.get("lookupvenue.php?id=\(venue)", keep: 86_400_000)
        async let league: JSON? = try? feed.db.get("lookupleague.php?id=\(l.path)", keep: 86_400_000)
        async let results: JSON? = done ? try? feed.db.get("eventresults.php?id=\(g.eventId)", keep: 25_000) : .object([:])
        let (p, q, r) = await (place, league, results)
        var out = CompetitionInfo.db(g, l, event: e, venue: p?["venues"]?[0], league: q?["leagues"]?[0], results: r?["results"])
        out.partial = p == nil || q == nil || r == nil
        return out
    }

    public enum Failure: Error { case unanswered }

    public func event(_ g: SportsGame, _ l: SportsLeague, force: Bool = false) async throws -> PublishedEvent? {
        guard l.isDb, !Published.id(.string(g.eventId)).isEmpty else { return nil }
        let key = "\(l.path):\(g.eventId)", now = feed.days.now()
        if !force, let hit = events[key], hit.until > now { return hit.value }
        guard let data = try? await feed.db.get("lookupevent.php?id=\(g.eventId)", keep: 25_000), data["events"]?.array != nil || data["events"]?.isNull == true else { throw Failure.unanswered }
        var out = Published.rows(data["events"], 20).first { Published.id($0["idEvent"]) == g.eventId && Published.id($0["idLeague"]) == l.path }.flatMap { PublishedEvent(g, l, $0, feed.days) }
        if let e = out, SportsPeople.individual.contains(l.group), e.game.state == .post {
            if let r = try? await feed.db.get("eventresults.php?id=\(g.eventId)", keep: 25_000) {
                out?.entrants = CompetitionInfo.merge(CompetitionInfo.classification(e.resultText), CompetitionInfo.results(r["results"], g.eventId))
            } else { out?.partial = true }
        }
        events[key] = (now + (out?.partial == false ? 600_000 : 30_000), out)
        return out
    }

    public func known(_ l: SportsLeague) -> LeagueGuide? { leagues[l.key].flatMap { feed.days.now() - $0.at < 86_400_000 ? $0.value : nil } }

    public func league(_ l: SportsLeague, force: Bool = false) async -> LeagueGuide {
        let had = leagues[l.key], now = feed.days.now(), old = known(l)
        if !force, let had, now - had.at < (had.value.partial ? 30_000 : 300_000) { return had.value }
        var out = LeagueGuide(l), answers = 0, failed = false
        func take(_ j: JSON?) -> JSON { if let j { answers += 1; return j }; failed = true; return .object([:]) }
        switch out.provider {
        case "espn":
            let site = "\(SportsFeed.web)/site/v2/sports/\(l.path)"
            async let a = feed.http.jsonOrNil("\(site)/scoreboard?limit=1"), b = feed.http.jsonOrNil("\(site)/teams?limit=1000"), c = feed.http.jsonOrNil("\(SportsFeed.web)/v2/sports/\(l.path)/standings")
            let (info, teams, table) = await (a, b, c)
            out = .espn(l, info: take(info), teams: take(teams), table: take(table), feed.data)
        case "thesportsdb":
            let info = take(try? await feed.db.get("lookupleague.php?id=\(l.path)")), row = info["leagues"]?.array?.first { Published.text($0["idLeague"]) == l.path }
            var teams = JSON.object([:]), table = JSON.object([:])
            if let name = Published.text(row?["strLeague"]).nilIfEmpty { teams = take(try? await feed.db.get("search_all_teams.php?l=\(JS.encodeURIComponent(name))")) }
            if let s = Published.text(row?["strCurrentSeason"]).nilIfEmpty, Self.year.test(s) { table = take(try? await feed.db.get("lookuptable.php?l=\(l.path)&s=\(JS.encodeURIComponent(s))")) }
            out = .db(l, info: info, teams: teams, table: table)
        default: return out
        }
        if failed, let old {
            if answers == 0 { var o = old; o.partial = true; return o }
            if out.teams.isEmpty { out.teams = old.teams }
            if out.athletes.isEmpty, out.season == nil || out.season == old.season { out.athletes = old.athletes }
            if out.standings == nil, out.season == nil || out.season == old.standings?.season { out.standings = old.standings }
            out.banner = out.banner ?? old.banner; out.description = out.description ?? old.description; out.country = out.country ?? old.country
            out.website = out.website ?? old.website; out.sourceUrl = out.sourceUrl ?? old.sourceUrl; out.founded = out.founded ?? old.founded
        }
        out.partial = out.partial || failed
        leagues[l.key] = (now, out)
        return out
    }
}

public enum SportsPeople {
    /// `isIndividualCompetition`: sports of persons rather than of teams.
    public static let individual: Set<String> = ["motorsport", "golf", "tennis", "boxing", "combat", "cycling", "athletics", "swimming", "winter", "snooker", "darts", "badminton", "tabletennis"]
}
