import Foundation

/// The viewer's own API-Sports key, which adds a few leagues. Its free plan allows a hundred
/// requests a day, so answers are kept and one question is asked at a time per sport.
public actor SportsAccount {
    public enum Status: String, Sendable { case ready, missingKey, invalidKey, quota, rateLimit, unavailable }
    struct Answer: Sendable { var status: Int, headers: [String: String], body: Data }
    typealias Reach = @Sendable (_ url: String, _ key: String) async throws -> Answer
    struct Refused: Error { var status: Status }

    enum Sport: String, Sendable {
        case football, hockey
        var host: String { self == .football ? "https://v3.football.api-sports.io" : "https://v1.hockey.api-sports.io" }
    }

    private let key: String, reach: Reach, leagues: [SportsLeague], now: @Sendable () -> Int
    private var states: [Sport: (status: Status, until: Int?)] = [:], left: [Sport: (count: Int, until: Int)] = [:]
    private var rejected = false, busy: [Sport: Task<Void, Never>] = [:]
    private var boards: [String: (until: Int, games: [SportsGame])] = [:], details: [String: (until: Int, detail: MatchDetail)] = [:]

    public init(key: String, data: SportsData = .current) { self.init(key: key, data: data, reach: Self.network) }
    init(key: String, data: SportsData, now: @escaping @Sendable () -> Int = { nowMs() }, reach: @escaping Reach) {
        self.key = JS.trim(key); leagues = data.apiSports; self.reach = reach; self.now = now
    }

    /// `HUB_TO_API`: which of Harbor's leagues the account answers for.
    static let covered = ["EGYPT": "EGY", "QATAR": "QSL", "UAE": "UAE", "KHL": "KHL"]
    private func league(_ tag: String) -> SportsLeague? { Self.covered[tag].flatMap { k in leagues.first { $0.key == k } } }
    private func sport(_ l: SportsLeague) -> Sport { l.path.hasPrefix("hockey/") ? .hockey : .football }

    /// What Settings says about the key.
    public func status(football: Bool = true) -> Status {
        if key.isEmpty { return .missingKey }
        if rejected { return .invalidKey }
        guard let s = states[football ? .football : .hockey] else { return .ready }
        return s.until.map { $0 <= now() } == true ? .ready : s.status
    }

    /// `optionalApiHubSlice`: nil when the account can't answer, and the public calendar does instead.
    func board(_ league: SportsLeague, _ day: String, live: Bool, _ days: SportsDays) async -> [SportsGame]? {
        guard let own = self.league(league.tag), !key.isEmpty else { return nil }
        var out: [SportsGame] = []
        for date in days.utcDates(day) {
            guard let games = try? await board(sport(own), date, days) else { return nil }
            out += games.filter { $0.league == own.tag }.map { var g = $0; g.league = league.tag; return g }
        }
        return SportsBoard.unique(out).filter { days.isOn($0, day) && (!live || $0.state == .live) }
    }

    private func board(_ sport: Sport, _ date: String, _ days: SportsDays) async throws -> [SportsGame] {
        let name = "\(sport.rawValue)@\(date)"
        if let hit = boards[name], now() < hit.until { return hit.games }
        let games = try AccountParse.board(try await ask(sport, sport == .hockey ? "/games?date=\(date)" : "/fixtures?date=\(date)"), sport, leagues, now())
        let hot = games.contains { $0.state == .live || ($0.state == .pre && abs($0.startMs - now()) < 900_000) }
        let today = days.today, iso = "\(today.prefix(4))-\(today.dropFirst(4).prefix(2))-\(today.suffix(2))"
        boards[name] = (now() + (hot ? liveKeep(sport) : date == iso ? 600_000 : 1_800_000), games)
        if boards.count > 120, let oldest = boards.min(by: { $0.value.until < $1.value.until })?.key { boards[oldest] = nil }
        return games
    }

    /// The fewer questions are left for the day, the longer an answer stands.
    private func liveKeep(_ sport: Sport) -> Int {
        guard let l = left[sport], l.until > now() else { return 60_000 }
        return l.count > 400 ? 60_000 : l.count > 120 ? 120_000 : l.count > 30 ? 300_000 : 900_000
    }

    private static let number = JSRegex(#"^\d+$"#)
    func detail(_ g: SportsGame, _ days: SportsDays) async -> MatchDetail? {
        guard let own = league(g.league), !key.isEmpty, Self.number.test(g.eventId) else { return nil }
        let name = "\(own.key)#\(g.eventId)", sport = sport(own)
        if let hit = details[name], now() < hit.until { return hit.detail }
        guard let row = try? await ask(sport, sport == .hockey ? "/games?id=\(g.eventId)" : "/fixtures?ids=\(g.eventId)").first,
              var d = AccountParse.detail(row, sport, own, g.eventId, now()) else { return details[name]?.detail }
        if sport == .hockey, row["events"]?.bool == true { d.events = AccountParse.hockeyEvents((try? await ask(sport, "/games/events?game=\(g.eventId)")) ?? []) }
        d.game.league = g.league
        details[name] = (now() + (d.game.state == .live ? max(60_000, liveKeep(sport)) : 600_000), d)
        return d
    }

    // MARK: The door

    private func ask(_ sport: Sport, _ path: String) async throws -> [JSON] {
        while let before = busy[sport] { await before.value }
        try Task.checkCancellation()
        let (done, finish) = AsyncStream<Void>.makeStream()
        busy[sport] = Task { for await _ in done {} }
        defer { finish.finish(); busy[sport] = nil }
        let s = status(football: sport == .football)
        guard s == .ready || s == .unavailable else { throw Refused(status: s) }
        func refuse(_ status: Status, _ until: Int? = nil) -> Refused { states[sport] = (status, until); return Refused(status: status) }

        guard let r = try? await reach(sport.host + path, key) else { throw refuse(.unavailable) }
        let day = 86_400_000, tomorrow = (now() / day + 1) * day, minute = now() + 60_000
        let daily = r.headers["x-ratelimit-requests-remaining"].flatMap { Double($0) }, short = r.headers["x-ratelimit-remaining"].flatMap { Double($0) }
        if let daily, daily >= 0 { left[sport] = (Int(daily), tomorrow) }
        var next: (Status, Int?) = daily.map { $0 <= 0 } == true ? (.quota, tomorrow) : short.map { $0 <= 0 } == true ? (.rateLimit, minute) : (.ready, nil)
        if r.status == 401 { rejected = true; throw refuse(.invalidKey) }
        if r.status == 429 {
            if next.0 != .quota { next = (.rateLimit, r.headers["retry-after"].flatMap { Double($0) }.map { now() + max(1000, Int($0 * 1000)) } ?? minute) }
            throw refuse(next.0, next.1)
        }
        guard (200...299).contains(r.status), let j = try? JSON(parsing: r.body), let errors = j["errors"], errors.array != nil || errors.object != nil else { throw refuse(.unavailable) }
        if errors.array?.isEmpty == false || errors.object?.isEmpty == false {
            // The words of the answer are only looked at, never shown: they may repeat the key.
            let said = errors.serialized.lowercased()
            func says(_ p: String) -> Bool { JSRegex(p).test(said) }
            if says("token|authentication|api.?key") { rejected = true; throw refuse(.invalidKey) }
            if says("ratelimit|rate_limit|per.minute|too many") { throw refuse(.rateLimit, minute) }
            if says("requests|quota|daily") { throw refuse(.quota, tomorrow) }
            throw refuse(.unavailable)
        }
        guard let rows = j["response"]?.array, rows.allSatisfy({ $0.object != nil }), (j["paging"]?["total"]?.double ?? 1) <= 1 else { throw refuse(.unavailable) }
        states[sport] = next
        return rows
    }

    /// The key goes to API-Sports and nowhere a redirect may point.
    private static let network: Reach = { url, key in
        guard let u = URL(string: url) else { throw Unreachable() }
        var r = URLRequest(url: u, timeoutInterval: 12)
        r.setValue(key, forHTTPHeaderField: "x-apisports-key")
        r.setValue(SportsHTTP.agent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: r)
        guard let h = response as? HTTPURLResponse else { throw Unreachable() }
        return Answer(status: h.statusCode, headers: Dictionary(h.allHeaderFields.map { ("\($0.key)".lowercased(), "\($0.value)") }) { a, _ in a }, body: data)
    }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        return URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
    }()
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { Meter.shared.count(metrics, of: task, as: .other) }
    }
}

/// API-Sports' answers (providers/shared.ts, api-sports.ts, api-sports-detail.ts).
enum AccountParse {
    private static let notStarted: Set<String> = ["", "NS", "TBD", "NOT STARTED", "SCHEDULED"]
    private static let finished: Set<String> = ["FT", "AET", "PEN", "AOT", "AP", "AWD", "AW", "WO", "MATCH FINISHED", "FINISHED"]
    private static let off: Set<String> = ["PST", "POST", "CANC", "ABD", "SUSP", "POSTPONED", "CANCELLED", "ABANDONED"]
    private static let clocked: Set<String> = ["1H", "2H", "ET", "LIVE"]
    private static let words = ["FT": "", "AET": "AET", "PEN": "PEN", "AOT": "OT", "AP": "SO", "PT": "SO", "P": "PEN", "BT": "BT", "HT": "HT", "ET": "ET", "LIVE": "", "PST": "Postponed", "POST": "Postponed",
                                "CANC": "Cancelled", "ABD": "Abandoned", "SUSP": "Suspended", "INT": "Interrupted", "INTR": "Interrupted", "AWD": "Awarded", "AW": "Awarded", "WO": "Walkover"]
    private static let known: [SportsAccount.Sport: Set<String>] = [
        .football: Set("TBD NS 1H HT 2H ET BT P SUSP INT FT AET PEN PST CANC ABD AWD WO LIVE".components(separatedBy: " ")),
        .hockey: Set("NS P1 P2 P3 OT PT BT AW POST CANC INTR ABD AOT AP FT".components(separatedBy: " ")),
    ]

    static func state(_ code: String, scored: Bool, _ startMs: Int, _ now: Int) -> SportsGame.State {
        let c = JS.trim(code).uppercased()
        if finished.contains(c) || off.contains(c) { return .post }
        if !notStarted.contains(c) { return .live }
        return scored && startMs > 0 && now - startMs > 3 * 3_600_000 ? .post : .pre
    }

    static func detail(_ code: String, elapsed: Double?, clock: String?) -> String {
        let c = JS.trim(code).uppercased()
        if notStarted.contains(c) { return "" }
        if clocked.contains(c), let elapsed, elapsed > 0 { return "\(JS.string(elapsed))'" }
        return words[c] ?? (clock?.nilIfEmpty.map { "\(c) \($0)" } ?? c)
    }

    private static func text(_ j: JSON?) -> String { j?.text ?? "" }

    static func game(_ row: JSON, _ sport: SportsAccount.Sport, _ league: SportsLeague, _ now: Int) -> SportsGame? {
        let football = sport == .football
        guard let head = football ? row["fixture"] : row, let id = head["id"]?.text, text(row["league"]?["id"]) == JS.split(league.path, "/").last,
              let home = row["teams"]?["home"], let away = row["teams"]?["away"], [home, away].allSatisfy({ !["", "0"].contains(text($0["id"])) && !text($0["name"]).isEmpty }) else { return nil }
        let code = text(head["status"]?["short"])
        let start = head["timestamp"]?.double.map { Int($0 * 1000) } ?? head["date"]?.string.flatMap { JS.parseDate($0, timeZone: .gmt) }.map { Int($0) } ?? 0
        guard known[sport]!.contains(code), start > 0 else { return nil }
        let a = row[football ? "goals" : "scores"]?["home"]?.text, b = row[football ? "goals" : "scores"]?["away"]?.text
        let state = state(code, scored: a != nil && b != nil, start, now)
        var decided = (a, b)
        if football, a == b, let p = row["score"]?["penalty"], let h = p["home"]?.text { decided = (h, p["away"]?.text) }
        func side(_ t: JSON, _ score: String?, _ won: Bool) -> SportsSide { SportsSide(id: text(t["id"]), name: t["name"]?.string ?? "", logo: t["logo"]?.string ?? "", score: score ?? "", winner: won) }
        var won = (false, false)
        if state == .post, let h = decided.0.flatMap(Double.init), let w = decided.1.flatMap(Double.init) { won = (h > w, w > h) }
        var g = SportsGame(eventId: id, league: league.tag, state: state,
                           detail: football ? detail(code, elapsed: head["status"]?["elapsed"]?.double, clock: nil) : detail(code, elapsed: nil, clock: row["timer"]?.string),
                           home: side(home, a, won.0), away: side(away, b, won.1), startMs: start)
        g.source = "api-sports"
        return g
    }

    static func board(_ rows: [JSON], _ sport: SportsAccount.Sport, _ leagues: [SportsLeague], _ now: Int) throws -> [SportsGame] {
        try rows.compactMap { row in
            let id = text(row["league"]?["id"])
            guard !["", "0"].contains(id), !["", "0"].contains(text(sport == .football ? row["fixture"]?["id"] : row["id"])) else { throw SportsAccount.Refused(status: .unavailable) }
            guard let league = leagues.first(where: { $0.path == "\(sport.rawValue)/\(id)" }) else { return nil }
            guard let g = game(row, sport, league, now) else { throw SportsAccount.Refused(status: .unavailable) }
            return g
        }
    }

    static func detail(_ row: JSON, _ sport: SportsAccount.Sport, _ league: SportsLeague, _ id: String, _ now: Int) -> MatchDetail? {
        guard let g = game(row, sport, league, now), g.eventId == id else { return nil }
        var d = MatchDetail(game: g)
        guard sport == .football else { return d }
        func of(_ list: String, _ side: SportsSide) -> JSON? { row[list]?.array?.first { text($0["team"]?["id"]) == side.id } }
        let events = row["events"]?.array ?? []
        var photos: [String: String] = [:]
        for team in row["players"]?.array ?? [] { for e in team["players"]?.array ?? [] { if let id = e["player"]?["id"]?.text, let p = e["player"]?["photo"]?.string { photos[id] = p } } }
        let homeLine = of("lineups", g.home), awayLine = of("lineups", g.away), homeBox = of("statistics", g.home), awayBox = of("statistics", g.away)
        d.homeFormation = homeLine?["formation"]?.string; d.awayFormation = awayLine?["formation"]?.string
        d.homeRoster = roster(homeLine, events, photos); d.awayRoster = roster(awayLine, events, photos)
        d.homeStats = stats(homeBox); d.awayStats = stats(awayBox)
        d.allStats = rows(homeBox, awayBox)
        let on = Set((d.homeRoster + d.awayRoster).filter { $0.substitutedIn == true }.map(\.id))
        d.events = events.enumerated().map { event($1, $0, on) }
        return d
    }

    private struct Marks { var goals = 0, yellow = 0, red = 0, on = false, off = false }

    private static func marks(_ events: [JSON], _ team: String, _ starters: [String]) -> [String: Marks] {
        var out: [String: Marks] = [:], field = Set(starters)
        func minute(_ e: JSON) -> Double { (e["time"]?["elapsed"]?.double ?? 0) + (e["time"]?["extra"]?.double ?? 0) / 100 }
        for e in events.filter({ text($0["team"]?["id"]) == team }).stableSorted(by: { minute($0) < minute($1) }) {
            let detail = text(e["detail"]).lowercased(), p = text(e["player"]?["id"]), a = text(e["assist"]?["id"])
            switch text(e["type"]).lowercased() {
            case "goal": if !p.isEmpty, !detail.contains("missed"), !detail.contains("own") { out[p, default: Marks()].goals += 1 }
            case "card" where !p.isEmpty:
                if detail.contains("red") { out[p, default: Marks()].red += 1; continue }
                out[p, default: Marks()].yellow += 1
                if detail.contains("second") { out[p]!.red += 1 }
            case "subst":
                let gone = field.contains(p) || !field.contains(a) ? p : a, came = gone == p ? a : p
                if !gone.isEmpty { out[gone, default: Marks()].off = true; field.remove(gone) }
                if !came.isEmpty { out[came, default: Marks()].on = true; field.insert(came) }
            default: break
            }
        }
        return out
    }

    private static func roster(_ line: JSON?, _ events: [JSON], _ photos: [String: String]) -> [MatchPlayer] {
        guard let line else { return [] }
        let first = line["startXI"]?.array ?? [], bench = line["substitutes"]?.array ?? []
        typealias Place = (id: String, row: Double, col: Double)
        var places: [Place] = []
        for (i, s) in first.enumerated() {
            let grid: [Double?] = JS.split(text(s["player"]?["grid"]), ":").map { $0.isEmpty ? 0 : Double($0) }
            let col: Double? = grid.count > 1 ? grid[1] : nil
            places.append((text(s["player"]?["id"]), grid.first.flatMap { $0 } ?? 99, col ?? Double(i)))
        }
        places = places.stableSorted { (a: Place, b: Place) -> Bool in a.row == b.row ? a.col < b.col : a.row < b.row }
        let marks = marks(events, text(line["team"]?["id"]), places.map { $0.id })
        func build(_ e: JSON, _ starter: Bool) -> MatchPlayer {
            let p = e["player"], id = text(p?["id"]), m = marks[id] ?? Marks()
            return MatchPlayer(source: "api-sports", id: id, name: p?["name"]?.string ?? "", jersey: text(p?["number"]), position: p?["pos"]?.string ?? "", starter: starter,
                               substitutedIn: m.on, substitutedOut: m.off, formationPlace: starter ? places.lastIndex { $0.id == id }.map { $0 + 1 } : nil,
                               goals: m.goals, yellowCards: m.yellow, redCards: m.red, image: photos[id] ?? "")
        }
        return first.map { build($0, true) } + bench.map { build($0, false) }
    }

    private static func value(_ box: JSON?, _ type: String) -> String? { box?["statistics"]?.array?.first { $0["type"]?.string == type }?["value"]?.text }

    private static func stats(_ box: JSON?) -> MatchTeamStats {
        MatchTeamStats(possession: value(box, "Ball Possession"), shots: value(box, "Total Shots"), shotsOnTarget: value(box, "Shots on Goal"), corners: value(box, "Corner Kicks"),
                       fouls: value(box, "Fouls"), yellowCards: value(box, "Yellow Cards"), redCards: value(box, "Red Cards"))
    }

    private static func rows(_ home: JSON?, _ away: JSON?) -> [MatchStatRow] {
        var seen = Set<String>()
        return ((home?["statistics"]?.array ?? []) + (away?["statistics"]?.array ?? [])).compactMap { s in
            guard let type = s["type"]?.string?.nilIfEmpty, seen.insert(type).inserted else { return nil }
            let h = value(home, type), a = value(away, type)
            guard h != nil || a != nil else { return nil }
            return MatchStatRow(label: ["Ball Possession": "Possession", "Goalkeeper Saves": "Saves"][type] ?? type, homeValue: h ?? "—", awayValue: a ?? "—")
        }
    }

    private static func event(_ e: JSON, _ i: Int, _ on: Set<String>) -> MatchEvent {
        let kind = text(e["type"]).lowercased(), detail = text(e["detail"]), lower = detail.lowercased()
        let type = kind == "goal" && !lower.contains("missed") ? "goal" : kind == "card" ? (lower.contains("red") || lower.contains("second") ? "red_card" : "yellow_card") : kind == "subst" ? "substitution" : "other"
        var player = e["player"]?["name"]?.string ?? "", assist = e["assist"]?["name"]?.string ?? ""
        if type == "substitution", on.contains(text(e["assist"]?["id"])) { swap(&player, &assist) }
        let minute = text(e["time"]?["elapsed"]), extra = e["time"]?["extra"]?.double ?? 0
        return MatchEvent(id: "\(minute)-\(i)", time: minute.isEmpty ? "" : "\(minute)\(extra > 0 ? "+\(JS.string(extra))" : "")'", type: type,
                          text: assist.isEmpty ? detail : "\(detail) (\(assist))", teamId: text(e["team"]?["id"]).nilIfEmpty, participantName: player.nilIfEmpty)
    }

    static func hockeyEvents(_ rows: [JSON]) -> [MatchEvent] {
        rows.enumerated().map { i, e in
            let goal = text(e["type"]).lowercased() == "goal"
            return MatchEvent(id: "\(text(e["game_id"]))-\(i)", time: [e["period"], e["minute"]].compactMap { $0?.text?.nilIfEmpty }.joined(separator: " "), type: goal ? "goal" : "other",
                              text: goal ? (e["assists"]?.array ?? []).compactMap(\.text).joined(separator: ", ") : text(e["comment"]),
                              teamId: text(e["team"]?["id"]).nilIfEmpty, participantName: e["players"]?.array?.first?.text)
        }
    }
}
