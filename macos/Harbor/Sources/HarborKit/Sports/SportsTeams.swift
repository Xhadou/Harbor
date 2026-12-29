import Foundation

/// The teams of a league (team-catalog.ts) and what a team plays (favourites.ts `fetchTeamSchedule`).
public actor SportsTeams {
    public enum Status: String, Sendable { case ready, notPublished, unavailable }
    struct Entry: Codable, Sendable { var at: Int; var teams: [SportsTeam]; var partial: Bool? }
    public struct Answer: Sendable, Hashable {
        public var teams: [SportsTeam] = []
        public var status = Status.unavailable
        /// The free source names only some of the league's teams.
        public var partial = false
        public init(teams: [SportsTeam] = [], status: Status = .unavailable, partial: Bool = false) { self.teams = teams; self.status = status; self.partial = partial }
    }

    private static let file = "teams.json", fresh = 6 * 3_600_000, keep = 30 * 86_400_000
    private let feed: SportsFeed, shelf: SportsShelf
    private var kept: [String: Entry]?
    private var running: [String: Task<Answer, Never>] = [:]
    private var schedules: [String: (at: Int, games: [SportsGame])] = [:]

    public init(_ feed: SportsFeed, folder: URL? = nil) { self.feed = feed; shelf = SportsShelf(folder: folder) }

    private var now: Int { feed.days.now() }
    private func known(_ key: String) -> Entry? {
        if kept == nil { kept = shelf.read([String: Entry].self, Self.file) ?? [:] }
        return kept?[key].flatMap { (0...Self.keep).contains(now - $0.at) && !$0.teams.isEmpty ? $0 : nil }
    }

    public func teams(_ league: SportsLeague, force: Bool = false) async -> Answer {
        if !force, let e = known(league.key), now - e.at < Self.fresh { return Answer(teams: e.teams, status: .ready, partial: e.partial == true) }
        if let task = running[league.key] { return await task.value }
        let task = Task { await load(league) }
        running[league.key] = task
        defer { running[league.key] = nil }
        return await task.value
    }

    private func load(_ league: SportsLeague) async -> Answer {
        let (teams, partial, empty) = league.isDb ? await fromDb(league) : await fromBoard(league)
        if !teams.isEmpty {
            _ = known(league.key)
            kept?[league.key] = Entry(at: now, teams: teams, partial: partial ? true : nil)
            while let all = kept, all.count > 96, let old = all.min(by: { $0.value.at < $1.value.at })?.key { kept?[old] = nil }
            shelf.write(kept ?? [:], Self.file)
            return Answer(teams: teams, status: .ready, partial: partial)
        }
        guard let e = known(league.key) else { return Answer(status: empty ? .notPublished : .unavailable) }
        return Answer(teams: e.teams, status: .ready, partial: e.partial == true)
    }

    private static let season = JSRegex(#"^\d{4}(?:[-/]\d{2,4})?$"#)
    private func fromDb(_ league: SportsLeague) async -> ([SportsTeam], Bool, Bool) {
        var teams: [SportsTeam] = [], failed = false, answered = false
        if let j = try? await feed.db.get("search_all_teams.php?l=\(JS.encodeURIComponent(league.labelEn))") {
            teams = TeamParse.teams(j, league, feed.data)
            answered = !teams.isEmpty || j["teams"]?.isNull == true || j["teams"]?.array?.isEmpty == true
        }
        failed = !answered
        if let info = try? await feed.db.get("lookupleague.php?id=\(league.path)"), let row = info["leagues"]?.array?.first(where: { $0["idLeague"]?.string == league.path }) {
            if let season = row["strCurrentSeason"]?.string, Self.season.test(season) {
                if let table = try? await feed.db.get("lookuptable.php?l=\(league.path)&s=\(JS.encodeURIComponent(season))") {
                    let have = Set(teams.map(\.teamId))
                    teams += TeamParse.table(table, league, season).filter { !have.contains($0.teamId) }
                } else { failed = true }
            }
        } else { failed = true }
        return (teams.stableSorted { JS.localeBefore($0.name, $1.name) }, true, answered && !failed)
    }

    private func fromBoard(_ league: SportsLeague) async -> ([SportsTeam], Bool, Bool) {
        let table = "https://site.api.espn.com/apis/v2/sports/\(league.path)/standings", site = "\(SportsFeed.site)/\(league.path)"
        var empty = 0
        for url in league.group == "cricket" ? [table, "\(site)/scoreboard?limit=1000"] : ["\(site)/teams?limit=1000", table] {
            guard let j = await feed.http.jsonOrNil(url, seconds: 10) else { continue }
            let teams = TeamParse.teams(j, league, feed.data)
            if !teams.isEmpty { return (teams, false, false) }
            if ["sports", "children", "teams"].contains(where: { j[$0]?.array != nil }) { empty += 1 }
        }
        return ([], false, empty == 2)
    }

    /// The season of one team: results and what is to come.
    public func schedule(_ team: SportsTeam) async -> [SportsGame] {
        guard let league = feed.data.anyLeague(team.leagueKey), !team.teamId.isEmpty else { return [] }
        if let hit = schedules[team.id], now - hit.at < 900_000 { return hit.games }
        var games: [SportsGame] = []
        if league.isDb {
            var order: [String] = [], rows: [String: JSON] = [:]
            for path in ["eventsnext.php", "eventslast.php"] {
                guard team.teamId.utf8.allSatisfy({ (0x30...0x39).contains($0) }), let j = try? await feed.db.get("\(path)?id=\(team.teamId)") else { continue }
                for r in (j["events"]?.array ?? j["results"]?.array ?? []).prefix(100) {
                    guard r["idLeague"]?.string == league.path, [r["idHomeTeam"], r["idAwayTeam"]].contains(where: { $0?.string == team.teamId }), let id = r["idEvent"]?.string?.nilIfEmpty else { continue }
                    if rows.updateValue(r, forKey: id) == nil { order.append(id) }
                }
            }
            games = SportsDbParse.events(order.map { rows[$0]! }, league, feed.days)
        } else {
            let url = "\(SportsFeed.site)/\(league.path)/teams/\(JS.encodeURIComponent(team.teamId))/schedule"
            games = await feed.http.jsonOrNil(url).map { TeamParse.schedule($0, league, feed.days) } ?? []
            if games.isEmpty { games = await feed.http.jsonOrNil("\(url)?season=\(feed.days.today.prefix(4))").map { TeamParse.schedule($0, league, feed.days) } ?? [] }
        }
        guard !games.isEmpty else { return schedules[team.id]?.games ?? [] }
        schedules[team.id] = (now, SportsBoard.sorted(games))
        return schedules[team.id]!.games
    }
}

enum TeamParse {
    private static let web = JSRegex("^https?://", "i"), names = JSRegex("[,;|]", "g")
    private static func address(_ s: String) -> String { web.test(s) ? s : "" }
    private static func s(_ j: JSON?) -> String { j?.string ?? "" }

    /// `parseCatalogTeams`: a list of teams, a table in groups, or cricket's scoreboard.
    static func teams(_ j: JSON, _ league: SportsLeague, _ data: SportsData) -> [SportsTeam] {
        var seen = Set<String>(), out: [SportsTeam] = []
        func keep(_ t: SportsTeam) { if out.count < 2000, seen.insert(t.teamId).inserted { out.append(t) } }
        if league.isDb {
            for r in j["teams"]?.array ?? [] {
                guard (["idLeague"] + (2...7).map { "idLeague\($0)" }).contains(where: { s(r[$0]) == league.path }), !s(r["idTeam"]).isEmpty, !s(r["strTeam"]).isEmpty else { continue }
                var own = Set<String>()
                let aliases = JS.split(names.replacingAll(in: s(r["strAlternate"]).nilIfEmpty ?? s(r["strTeamAlternate"]), with: "\u{1}"), "\u{1}").map { JS.trim($0) }.filter { !$0.isEmpty && own.insert($0).inserted }
                keep(SportsTeam(teamId: s(r["idTeam"]), leagueKey: league.key, group: league.group, name: s(r["strTeam"]), abbr: s(r["strTeamShort"]),
                                logo: address(s(r["strBadge"]).nilIfEmpty ?? s(r["strTeamBadge"])), shortName: s(r["strTeamShort"]).nilIfEmpty ?? s(r["strTeam"]), aliases: aliases))
            }
        } else {
            func add(_ r: JSON) {
                let t = r["team"].flatMap(\.given) ?? r
                guard let id = t["id"]?.text?.nilIfEmpty, let name = s(t["displayName"]).nilIfEmpty ?? s(t["name"]).nilIfEmpty else { return }
                keep(SportsTeam(teamId: id, leagueKey: league.key, group: league.group, name: name, abbr: s(t["abbreviation"]), logo: address(s(t["logo"]).nilIfEmpty ?? s(t["logos"]?[0]?["href"])),
                                shortName: s(t["shortDisplayName"]).nilIfEmpty ?? name, aliases: aliases(league.key, id, data)))
            }
            func visit(_ r: JSON, _ depth: Int) {
                guard depth <= 8 else { return }
                (r["teams"]?.array ?? []).forEach(add)
                (r["standings"]?["entries"]?.array ?? []).forEach(add)
                for k in ["sports", "leagues", "children"] { for c in r[k]?.array ?? [] { visit(c, depth + 1) } }
            }
            visit(j, 0)
        }
        return out.stableSorted { JS.localeBefore($0.name, $1.name) }
    }

    /// `saudiTeamAliases`
    static func aliases(_ league: String, _ id: String, _ data: SportsData) -> [String] { ["ROSHN", "KINGSCUP"].contains(league) ? data.clubNames[id] ?? [] : [] }

    static func table(_ j: JSON, _ league: SportsLeague, _ season: String) -> [SportsTeam] {
        var seen = Set<String>()
        return (j["table"]?.array ?? []).compactMap { r in
            guard s(r["idLeague"]) == league.path, s(r["strSeason"]) == season, let id = s(r["idTeam"]).nilIfEmpty, let name = s(r["strTeam"]).nilIfEmpty, seen.insert(id).inserted else { return nil }
            return SportsTeam(teamId: id, leagueKey: league.key, group: league.group, name: name, logo: address(s(r["strBadge"])), shortName: name)
        }
    }

    /// `parseScheduleEvents`
    static func schedule(_ j: JSON, _ league: SportsLeague, _ days: SportsDays) -> [SportsGame] {
        func side(_ c: JSON) -> SportsSide {
            let t = c["team"], score = c["score"]
            return SportsSide(id: s(t?["id"]), name: s(t?["displayName"]).nilIfEmpty ?? s(t?["shortDisplayName"]).nilIfEmpty ?? s(t?["name"]), abbr: s(t?["abbreviation"]),
                              logo: t?["logo"]?.string ?? s(t?["logos"]?[0]?["href"]), score: score?.object == nil ? score?.text ?? "" : score?["displayValue"]?.string ?? score?["value"]?.double.map { JS.string($0) } ?? "",
                              winner: c["winner"]?.bool == true || score?["winner"]?.bool == true)
        }
        return (j["events"]?.array ?? []).compactMap { e in
            guard let c = e["competitions"]?[0], let both = c["competitors"]?.array, let home = both.first(where: { $0["homeAway"]?.string == "home" }) ?? both.first,
                  let away = both.first(where: { $0["homeAway"]?.string == "away" }) ?? both.dropFirst().first, let id = s(e["id"]).nilIfEmpty ?? s(c["id"]).nilIfEmpty else { return nil }
            let type = c["status"]?["type"]
            return SportsGame(eventId: id, league: league.tag, state: SportsGame.State(rawValue: s(type?["state"])) ?? .pre,
                              detail: s(type?["shortDetail"]).nilIfEmpty ?? s(type?["detail"]).nilIfEmpty ?? s(type?["description"]), home: side(home), away: side(away),
                              startMs: days.parse(s(e["date"]).nilIfEmpty ?? s(c["date"])))
        }
    }
}
