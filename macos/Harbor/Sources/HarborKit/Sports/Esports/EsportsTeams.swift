import Foundation

/// The teams of esports: a dated ranking, OpenDota's records, and whoever plays in the schedules
/// (esports-rankings.ts, esports-profiles.ts, esports-team-directory.ts, esports-team-identity.ts).
extension Esports {
    public struct RankedTeam: Hashable, Sendable, Identifiable {
        public var id: String, name: String
        public var logo: String?
        public var rank: Int
        /// As the ranking of that day has them.
        public var points: Double?, change: Int?
        var slug: String?
        public var players: [TeamProfile.Player]
        public var page: String? { slug.map { "https://bo3.gg/teams/\($0)" } }
    }
    public struct Rankings: Hashable, Sendable {
        public var teams: [RankedTeam]
        /// The day it was made, "2026-12-21".
        public var asOf: String
        public var isOfficial: Bool, stale: Bool
        public var source: String { "Bo3.gg" }
        public var page: String { Rankings.page }
        static let page = "https://bo3.gg/teams/valve-rankings/world"

        /// The places right above and below, where the points say how far away they are.
        public func beside(_ id: String) -> [RankedTeam] {
            guard let own = teams.first(where: { $0.id == id }), let points = own.points else { return [] }
            return teams.filter { t in t.points.map { abs(t.rank - own.rank) == 1 && (t.rank < own.rank ? $0 >= points : $0 <= points) } ?? false }
        }
    }
    /// A Dota 2 team with its record.
    public struct RatedTeam: Hashable, Sendable, Identifiable {
        public var id: String, name: String, tag: String
        public var logo: String?
        public var rating: Double?, wins: Int?, losses: Int?
        var last: Int
    }
    /// A team of the directory: where it ranks, what its record is, and what it plays.
    public struct Squad: Hashable, Sendable, Identifiable {
        public var title: Title
        public var teamId: String, name: String
        public var logo: String?
        public var matches: [Match] = []
        public var ranking: RankedTeam?
        public var rated: RatedTeam?
        public var id: String { "\(title.rawValue):\(teamId)" }
        public var team: SportsTeam { SportsTeam(title, id: teamId, name: name, logo: logo) }

        func answers(_ q: String) -> Bool { q.isEmpty || JS.lowercased("\(name) \(rated?.tag ?? "") \(ranking?.players.map(\.name).joined(separator: " ") ?? "")").contains(q) }
    }

    static let rankingsAddress = "https://api.bo3.gg/api/v2/team_rankings?with=team,players&filter%5Bdiscipline_id%5D%5Beq%5D=1&per_page=100&page=1"
    private static let isoDay = JSRegex(#"^\d{4}-\d{2}-\d{2}$"#), page = JSRegex(#"^[a-z0-9][a-z0-9-]{0,180}$"#), identity = JSRegex(#"^\d{1,15}$"#)
    private static func id(_ v: JSON?) -> String? { let t = text(v); return identity.test(t) && Double(t)! > 0 ? t : nil }
    private static func slug(_ v: JSON?) -> String? { let t = text(v); return page.test(t) ? t : nil }

    /// `parseEsportsRankings`: by the rank its source gives, never by the order of the rows; nil for anything but the world's of CS2.
    static func rankings(_ j: JSON, now: Int) -> Rankings? {
        let meta = j["meta"], on = text(meta?["ranking_date"])
        guard whole(meta?["discipline_id"]) == 1, meta?["region"]?.string == "worldwide", isoDay.test(on), let at = JS.parseDate(on, timeZone: .gmt).map({ Int($0) }), isoOf(at).hasPrefix(on), at <= now + 86_400_000 else { return nil }
        var order: [String] = [], kept: [String: RankedTeam] = [:]
        for r in (j["data"]?.array ?? []).prefix(100) {
            let t = r["team"], name = text(t?["name"])
            guard let own = id(t?["id"]), !name.isEmpty, let rank = whole(r["rank"]), (1...100).contains(rank), text(r["ranking_date"]) == on, id(r["team_id"]) ?? own == own else { continue }
            if let had = kept[own] { if had.rank <= rank { continue } } else { order.append(own) }
            var seen = Set<String>()
            kept[own] = RankedTeam(id: own, name: name, logo: EsportsDetail.own(t?["image_url"]), rank: rank, points: number(r["score"]).flatMap { $0 >= 0 ? $0 : nil }, change: whole(r["rank_diff"]), slug: slug(t?["slug"]),
                                   players: (r["roster_players"]?.array ?? []).prefix(10).compactMap { p in
                                       guard let who = id(p["id"]), !text(p["nickname"]).isEmpty, seen.insert(who).inserted else { return nil }
                                       return .init(id: who, name: text(p["nickname"]), image: EsportsDetail.own(p["image_url"]), profileUrl: slug(p["slug"]).map { "https://bo3.gg/players/\($0)" }, source: "bo3")
                                   })
        }
        guard !kept.isEmpty else { return nil }
        return Rankings(teams: order.map { kept[$0]! }.stableSorted { $0.rank < $1.rank }, asOf: on, isOfficial: meta?["is_official"]?.bool == true, stale: now - at > 14 * 86_400_000)
    }

    /// `parseEsportsTeams`: who has played within three months, the best rated first.
    static func rated(_ rows: [JSON], now: Int) -> [RatedTeam] {
        var order: [String] = [], kept: [String: RatedTeam] = [:]
        func count(_ v: JSON?) -> Double? { v?.double.flatMap { $0 >= 0 ? $0 : nil } }
        for r in rows.prefix(1000) {
            guard let n = count(r["team_id"]).flatMap({ Int(exactly: $0) }), n > 0, let name = r["name"]?.string?.nilIfEmpty, let last = count(r["last_match_time"]).map({ Int($0 * 1000) }), last > 0, last >= now - 90 * 86_400_000, last <= now + 86_400_000 else { continue }
            let own = String(n)
            if kept[own] == nil { order.append(own) }
            kept[own] = RatedTeam(id: own, name: name.take(200), tag: r["tag"]?.string?.take(200) ?? "", logo: image(r["logo_url"]), rating: count(r["rating"]), wins: count(r["wins"]).map { Int($0) }, losses: count(r["losses"]).map { Int($0) }, last: last)
        }
        return Array(order.map { kept[$0]! }.stableSorted { ($0.rating ?? -1) > ($1.rating ?? -1) }.prefix(200))
    }

    /// `esportsTeamDirectory`: ranked teams lead even when they have no match today.
    static func directory(_ matches: [Match], _ ranked: [RankedTeam] = []) -> [Squad] {
        var order: [String] = [], kept: [String: Squad] = [:]
        func add(_ s: Squad) { if kept[s.id] == nil { order.append(s.id); kept[s.id] = s } }
        for t in ranked.stableSorted(by: { $0.rank < $1.rank }) { add(Squad(title: .cs2, teamId: t.id, name: t.name, logo: t.logo, ranking: t)) }
        for m in matches {
            for side in m.teams where !side.id.isEmpty {
                let s = Squad(title: m.title, teamId: side.id, name: side.name, logo: side.logo)
                add(s)
                if kept[s.id]!.logo == nil { kept[s.id]!.logo = side.logo }
                if !kept[s.id]!.matches.contains(where: { $0.matchId == m.matchId }) { kept[s.id]!.matches.append(m) }
            }
        }
        return order.map { kept[$0]! }
    }

    /// The directory of each title: Dota 2's from its records, where they answered.
    public static func squads(_ feeds: [Feed], _ rankings: Rankings?, _ rated: [RatedTeam], titles: [Title], query: String, now: Int) -> [(title: Title, squads: [Squad])] {
        let q = JS.lowercased(JS.trim(query)), all = directory(current(feeds.flatMap { f in f.matches.filter { $0.state != .live || !f.failed } }, now: now), rankings?.teams ?? [])
        return titles.compactMap { t in
            var mine = all.filter { $0.title == t }
            if t == .dota2 {
                let known = Dictionary(mine.map { ($0.teamId, $0.matches) }) { a, _ in a }
                let records = rated.map { Squad(title: t, teamId: $0.id, name: $0.name, logo: $0.logo, matches: known[$0.id] ?? [], rated: $0) }
                if !records.isEmpty { mine = records }
            }
            mine = mine.filter { $0.answers(q) }
            return mine.isEmpty ? nil : (t, mine)
        }
    }

    /// `esportsTeamLeague`: an organisation's name alone doesn't say which of its squads is meant.
    public static func league(of title: Title, _ matches: [Match]) -> String? {
        if title == .rocketleague { return matches.contains { $0.title == title && rlcs.test($0.event.name) } ? "RLCS" : nil }
        guard title == .lol else { return nil }
        let found = Set(matches.filter { $0.title == title }.map { JS.uppercased(JS.trim(JS.split($0.event.name, "·").first ?? "")) }).intersection(["LCK", "LEC", "LPL"])
        return found.count == 1 ? found.first : nil
    }
    private static let rlcs = JSRegex(#"\bRLCS\b"#, "i")

    /// What a team plays, as the schedules have it now: live, to come, then played.
    public static func matches(of team: SportsTeam, _ feed: Feed, now: Int) -> [Match] {
        let mine = feed.matches.filter { m in m.title == team.title && team.isIn(m) && (m.state != .live || !feed.failed) }
        return current(mine, now: now)
    }
    /// How a match went for a team; nil while it isn't told.
    public static func outcome(_ m: Match, for team: SportsTeam) -> SportsTeam.Outcome? {
        guard m.state == .post, let i = m.teams.firstIndex(where: team.isSquad), m.teams.count == 2 else { return nil }
        let own = m.teams[i], other = m.teams[1 - i]
        if own.winner == true { return .win }
        if other.winner == true { return .loss }
        guard let a = own.score, let b = other.score, a != b else { return nil }
        return a > b ? .win : .loss
    }
    /// The matches still to be played, or on, of the teams somebody follows.
    static func followed(_ feeds: [Feed], _ teams: [SportsTeam], now: Int) -> [Match] {
        let teams = teams.filter { $0.title != nil }
        guard !teams.isEmpty else { return [] }
        return current(feeds.flatMap { f in f.matches.filter { m in m.state != .post && (m.state != .live || !f.failed) && teams.contains { $0.title == m.title && $0.isIn(m) } } }, now: now)
    }
    /// Those among the other sports' games of followed teams.
    public static func followed(_ feeds: [Feed], _ teams: [SportsTeam], beside games: [SportsGame], now: Int) -> [SportsGame] {
        let had = Set(games.map(\.id)), more = followed(feeds, teams, now: now).map(\.game).filter { !had.contains($0.id) }
        return more.isEmpty ? games : (games + more).stableSorted { a, b in (a.state == .live) != (b.state == .live) ? a.state == .live : a.startMs < b.startMs }
    }
}

extension SportsTeam {
    /// A team of the esports schedules, as it is followed: under its title, and without its letters, which other sports' teams have too.
    public init(_ title: Esports.Title, id: String, name: String, logo: String?) {
        self.init(teamId: id, leagueKey: title.league, group: "esports", name: name, logo: logo ?? "")
    }

    /// The title it plays, when it is a team of the esports schedules rather than one of TheSportsDB's.
    public var title: Esports.Title? {
        guard group == "esports", !teamId.isEmpty, let t = Esports.Title(league: leagueKey), t.league == leagueKey else { return nil }
        let isNumber = Esports.digits.test(teamId)
        return t == .rocketleague ? (isNumber ? nil : t) : t == .dota2 && (!isNumber || teamId == "0") ? nil : t
    }
    func isSquad(_ t: Esports.Team) -> Bool { t.id == teamId || (!name.isEmpty && JS.lowercased(t.name) == JS.lowercased(name)) }
    func isIn(_ m: Esports.Match) -> Bool { m.teams.contains(where: isSquad) }
}
