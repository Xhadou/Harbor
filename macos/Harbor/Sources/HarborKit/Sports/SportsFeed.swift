import Foundation

/// Where Sports gets its answers. Every request says it is Harbor.
public struct SportsHTTP: Sendable {
    let http: any HTTPClient
    static let agent = "Harbor"

    public init(_ http: any HTTPClient = URLSessionHTTP()) { self.http = http }

    /// `sportsJson`: an answer within the time, or an error.
    func json(_ url: String, seconds: Double = 9, headers: [String: String] = [:]) async throws -> JSON {
        try JSON(parsing: await data(url, seconds: seconds, headers: headers.merging(["Accept": "application/json"]) { a, _ in a }))
    }
    func text(_ url: String, seconds: Double = 9, headers: [String: String] = [:]) async throws -> String {
        String(decoding: try await data(url, seconds: seconds, headers: headers), as: UTF8.self)
    }
    func data(_ url: String, seconds: Double, headers: [String: String]) async throws -> Data {
        try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { try await http.get(url, headers: headers.merging(["User-Agent": Self.agent]) { a, _ in a }) }
            group.addTask { try await Task.sleep(for: .seconds(seconds)); throw Unreachable() }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
    /// The same, with nil for an answer that is none.
    func jsonOrNil(_ url: String, seconds: Double = 9) async -> JSON? { try? await json(url, seconds: seconds) }
}

/// TheSportsDB's free door takes one caller at a time: requests keep a distance, an answer is good
/// for a while, and after "too many" nothing is asked for a minute (motorsport-schedule-cache.ts).
public actor SportsDbQueue {
    static let base = "https://www.thesportsdb.com/api/v1/json/123"
    private let http: SportsHTTP
    private let spacing: Int, now: @Sendable () -> Int
    private var kept: [String: (at: Int, value: JSON)] = [:]
    private var next = 0, blocked = 0
    /// Requests of an opened page or a search, waiting now.
    private var ahead = 0

    init(_ http: SportsHTTP, spacing: Int = 2200, now: @escaping @Sendable () -> Int = { nowMs() }) { self.http = http; self.spacing = spacing; self.now = now }

    /// `later`: for the schedules, which let what someone has just opened go first.
    func get(_ path: String, keep: Int = 900_000, later: Bool = false) async throws -> JSON {
        if let hit = kept[path], now() - hit.at < keep { return hit.value }
        if !later { ahead += 1 }
        defer { if !later { ahead -= 1 } }
        while true {
            try Task.checkCancellation()
            if now() < blocked { throw HTTPStatus(status: 429) }
            let wait = max(next - now(), later && ahead > 0 ? spacing / 4 : 0)
            if wait <= 0 { break }
            try await Task.sleep(for: .milliseconds(wait))
        }
        // Another page may have asked for the same while this one waited.
        if let hit = kept[path], now() - hit.at < keep { return hit.value }
        next = now() + spacing
        do {
            let value = try await http.json("\(Self.base)/\(path)", seconds: 10)
            kept[path] = (now(), value)
            if kept.count > 64, let oldest = kept.min(by: { $0.value.at < $1.value.at }) { kept[oldest.key] = nil }
            return value
        } catch let e as HTTPStatus where e.status == 429 {
            blocked = now() + 60_000
            throw e
        }
    }
}

/// The schedules and scores (hub-data.ts `fetchHubSlice`). A slice is asked for by "LEAGUE@20261223@day",
/// with day, live or upcoming.
public struct SportsFeed: Sendable {
    static let site = "https://site.api.espn.com/apis/site/v2/sports"
    static let web = "https://site.web.api.espn.com/apis"
    static let core = "https://sports.core.api.espn.com/v2/sports"

    public let http: SportsHTTP
    public internal(set) var db: SportsDbQueue
    public var days: SportsDays
    public var data: SportsData
    /// The account's own key for API-Sports, when there is one.
    public var account: SportsAccount?

    public init(_ http: SportsHTTP = SportsHTTP(), days: SportsDays = SportsDays(), data: SportsData = .current, account: SportsAccount? = nil) {
        self.http = http; db = SportsDbQueue(http, now: days.now); self.days = days; self.data = data; self.account = account
    }

    struct Bad: Error {}
    private func rows(_ j: JSON) throws -> [JSON] { guard let a = j["events"]?.array else { throw Bad() }; return a }

    public func slice(_ key: String) async throws -> [SportsGame] {
        let p = JS.split(key, "@")
        guard p.count == 3 else { return [] }
        let day = p[1], mode = p[2]
        func fits(_ g: SportsGame) -> Bool { mode == "upcoming" ? g.state != .post && days.stamp(g.startMs) >= day : days.isOn(g, day) }
        switch p[0] {
        case "ONE": return try await OneSchedule.games(http, days).filter(fits)
        case "DOTA2": return try await dota(day, mode)
        case "SOCCER_ALL":
            let events = mode == "live" ? try await live("\(Self.site)/soccer/all/scoreboard", day) : try rows(await http.json("\(Self.site)/soccer/all/scoreboard?dates=\(day)&limit=1000"))
            return SportsDbParse.soccer(events, data, days)
        default: break
        }
        guard let league = data.league(p[0]), league.path != "esports-feed" else { return [] }
        if mode != "upcoming", let account, let games = await account.board(league, day, live: mode == "live", days) { return games }
        if p[0] == "BOXING" {
            async let own = result { try await BoxingSchedule.games(http, days) }
            async let more = result { try await calendar(league, day, mode) }
            let (a, b) = await (own, more)
            try Task.checkCancellation()
            if a == nil, b == nil { throw Bad() }
            return BoxingSchedule.merge(a ?? [], b ?? [], days).filter { BoxingSchedule.isOn($0, day, upcoming: mode == "upcoming", days) }
        }
        if league.isDb { return SportsBoard.unique(try await calendar(league, day, mode)).filter(fits) }

        let yearly = ["combat", "motorsport", "golf", "tennis"].contains(league.group), board = "\(Self.site)/\(league.path)/scoreboard"
        let events: [JSON]
        if mode == "live" {
            events = try await live(board, day)
        } else if mode == "upcoming", !yearly {
            events = try await withThrowingTaskGroup(of: (Int, [JSON]).self) { group in
                for (i, month) in SportsDays.months(from: day, days: 30).enumerated() {
                    group.addTask { (i, try await http.json("\(board)?dates=\(month)&limit=200")["events"]?.array ?? []) }
                }
                return try await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.flatMap(\.1)
            }
        } else {
            events = try rows(await http.json("\(board)?dates=\(mode == "upcoming" ? String(day.prefix(4)) : day)&limit=200"))
        }
        let games = ESPNParse.events(events, league, days)
        if mode == "upcoming" { let start = days.start(of: day); return games.filter { $0.startMs >= start && $0.state != .post } }
        return league.group == "tennis" && mode != "live" ? games.filter { days.isOn($0, day) } : games
    }

    private func result<T: Sendable>(_ run: @Sendable () async throws -> T) async -> T? { try? await run() }

    private func calendar(_ league: SportsLeague, _ day: String, _ mode: String) async throws -> [SportsGame] {
        let paths = mode == "upcoming" ? ["eventsnextleague.php?id=\(league.path)"] : days.utcDates(day).map { "eventsday.php?d=\($0)&l=\(league.path)" }
        var out: [SportsGame] = []
        for path in paths {
            let j = try await db.get(path, later: true)
            guard let events = j["events"], events.isNull || events.array != nil else { throw Bad() }
            out += SportsDbParse.events(events.array ?? [], league, days)
        }
        return out
    }

    private func dota(_ day: String, _ mode: String) async throws -> [SportsGame] {
        if mode == "upcoming" { return [] }
        async let done = http.jsonOrNil("https://api.opendota.com/api/proMatches")
        async let on = day == days.today ? http.jsonOrNil("https://api.opendota.com/api/live") : nil
        let (a, b) = await (done?.array, on?.array)
        if a == nil, b == nil { throw Bad() }
        return SportsDbParse.dota(a ?? [], live: false, now: days.now()).filter { days.isOn($0, day) } + SportsDbParse.dota(b ?? [], live: true, now: days.now())
    }

    /// `fetchLiveScoreboardEvents`: ranges are refused, so the days are asked for one by one and put together.
    private func live(_ board: String, _ range: String) async throws -> [JSON] {
        let ends = JS.split(range, "-")
        var day = ends[0], order: [String] = [], byId: [String: JSON] = [:]
        for _ in 0..<4 {
            let page = try rows(await http.json("\(board)?dates=\(day)&limit=1000"))
            guard page.count < 1000 else { throw Bad() }
            for e in page {
                guard let id = e["id"]?.string else { throw Bad() }
                if let old = byId[id] { byId[id] = Self.merge(old, e) } else { order.append(id); byId[id] = e }
            }
            if day >= ends.last! { break }
            day = SportsDays.adding(1, to: day)
        }
        return order.map { byId[$0]! }
    }

    static func merge(_ a: JSON, _ b: JSON) -> JSON {
        func competitions(_ x: JSON?, _ y: JSON?) -> JSON {
            var order: [String] = [], found: [String: JSON] = [:]
            for row in (x?.array ?? []) + (y?.array ?? []) { if let id = row["id"]?.text, found.updateValue(row, forKey: id) == nil { order.append(id) } }
            return .array(order.map { found[$0]! })
        }
        var order: [String] = [], groups: [String: JSON.Object] = [:]
        for g in (a["groupings"]?.array ?? []) + (b["groupings"]?.array ?? []) {
            let own = g["grouping"], key = own?["id"]?.text ?? own?["uid"]?.text ?? own?["slug"]?.text ?? own?["displayName"]?.text ?? ""
            guard let o = g.object else { continue }
            guard let old = groups[key] else { order.append(key); groups[key] = o; continue }
            var new = old.merging(o)
            new["competitions"] = competitions(old["competitions"], o["competitions"])
            groups[key] = new
        }
        var out = (a.object ?? .init()).merging(b.object ?? .init())
        out["competitions"] = competitions(a["competitions"], b["competitions"])
        if !groups.isEmpty { out["groupings"] = .array(order.map { .object(groups[$0]!) }) }
        return .object(out)
    }

    // MARK: Search

    public func search(_ query: String) async -> [SportsHit] {
        let q = JS.trim(query), wanted = SportsText.search(q)
        guard q.length >= 3, !wanted.isEmpty else { return [] }
        let base = SportsDbQueue.base, asked = JS.encodeURIComponent(q)
        async let named = http.jsonOrNil("\(base)/searchevents.php?e=\(asked)")
        // A team is asked for by itself, and the door answers loosely: its name has to hold the words.
        async let teams = http.jsonOrNil("\(base)/searchteams.php?t=\(asked)")
        var hits = (await named?["event"]?.array ?? []).compactMap { SportsDbParse.hit($0, badge: nil, days) }
        let team = await teams?["teams"]?.array?.first { [$0["strTeam"], $0["strTeamAlternate"]].contains { SportsText.search($0?.string ?? "").contains(wanted) } }
        if let id = team?["idTeam"]?.string.map({ JS.trim($0) })?.nilIfEmpty, let next = await http.jsonOrNil("\(base)/eventsnext.php?id=\(JS.encodeURIComponent(id))") {
            hits += (next["events"]?.array ?? []).compactMap { SportsDbParse.hit($0, badge: team?["strBadge"]?.string?.nilIfEmpty, days) }
        }
        var seen = Set<String>()
        return Array(hits.filter { seen.insert($0.id).inserted }.stableSorted { $0.startMs > $1.startMs }.prefix(8))
    }

    // MARK: One event, one league

    public func detail(_ g: SportsGame) async -> MatchDetail? {
        if g.source == "api-sports" { return await account?.detail(g, days) }
        guard g.source == nil || g.source == "espn", let league = data.espnLeagues.first(where: { $0.tag == g.league }) else { return nil }
        let board = "\(Self.site)/\(league.path)/scoreboard", start = g.startMs > 0 ? g.startMs : days.now()
        if league.group == "combat" {
            guard let data = await http.jsonOrNil("\(board)?dates=\(days.stamp(start).prefix(4))&limit=1000", seconds: 10), let found = SummaryParse.fight(league, g.eventId, data, days) else { return nil }
            var d = found.0
            async let a = fighter(found.1[0]), b = fighter(found.1[1])
            (d.homeProfile, d.awayProfile) = await (a, b)
            return d
        }
        if league.group == "tennis", g.eventId.contains("|") {
            let span = 21 * 86_400_000
            for dates in [days.stamp(start), "\(days.stamp(start - span))-\(days.stamp(start + span))"] {
                if let data = await http.jsonOrNil("\(board)?dates=\(dates)", seconds: 10), let d = SummaryParse.tennis(league, g.eventId, data, days) { return d }
            }
            return nil
        }
        return await http.jsonOrNil("\(Self.site)/\(league.path)/summary?event=\(g.eventId)", seconds: 10).flatMap { SummaryParse.team(league, g.eventId, $0, days) }
    }

    private func fighter(_ id: String) async -> FighterProfile? {
        id.isEmpty ? nil : await http.jsonOrNil("\(Self.core)/mma/leagues/ufc/athletes/\(id)", seconds: 8).map { SummaryParse.fighter($0, id) }
    }

    public func standings(_ tag: String, season: Int? = nil) async -> SportsStandings? {
        guard let league = data.espnLeagues.first(where: { $0.tag == tag }) else { return nil }
        return await http.jsonOrNil("\(Self.web)/v2/sports/\(league.path)/standings\(season.map { "?season=\($0)" } ?? "")").flatMap { SportsStandings.parse($0, league) }
    }

    private func schedule(_ tag: String, _ team: String, _ season: Int? = nil) async -> HeadToHead.Schedule? {
        guard !team.isEmpty, let league = data.espnLeagues.first(where: { $0.tag == tag }) else { return nil }
        return await http.jsonOrNil("\(Self.web)/site/v2/sports/\(league.path)/teams/\(team)/schedule\(season.map { "?season=\($0)" } ?? "")").flatMap { HeadToHead.schedule($0, days) }
    }

    /// The last three seasons of two teams.
    public func headToHead(_ tag: String, _ a: String, _ b: String) async -> HeadToHead? {
        guard !a.isEmpty, !b.isEmpty, a != b, let now = await schedule(tag, a) else { return nil }
        var all = [now]
        if now.seasonYear > 0 {
            async let one = schedule(tag, a, now.seasonYear - 1), two = schedule(tag, a, now.seasonYear - 2)
            all += await [one, two].compactMap { $0 }
        }
        var out = HeadToHead(a, b, all)
        if out.isOtherUnnamed, let other = await schedule(tag, b) { out.teamB = other.team }
        return out
    }
}
