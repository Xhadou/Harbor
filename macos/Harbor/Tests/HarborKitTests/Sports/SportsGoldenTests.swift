import Foundation
import Testing
@testable import HarborKit

/// Answers from a list, and none for what isn't on it.
struct CannedHTTP: HTTPClient {
    var answers: [String: String]
    let asked = Locked<[HTTPRequest]>([])
    init(_ answers: JSON) { self.answers = Dictionary(uniqueKeysWithValues: answers.object!.map { ($0.key, $0.value.string ?? $0.value.serialized) }) }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        asked.withLock { $0.append(request) }
        return answers[request.url].map { HTTPResponse(200, $0) } ?? HTTPResponse(404, "no")
    }
}

enum SportsFixture {
    static let lists = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Lists")
    static let golden = Result { try Golden.load("sports") }
    static let ready: Void = SportsData.use(BundledFiles(folder: lists))
}

/// Sports' rules against what the TypeScript answered (scripts/native-sports-goldens.mjs).
struct SportsGoldenTests {
    let g: JSON, days: SportsDays, data: SportsData
    init() throws {
        g = try SportsFixture.golden.get()
        _ = SportsFixture.ready
        let now = g["now"]!.int!
        days = SportsDays(zone: TimeZone(identifier: g["zone"]!.string!)!, now: { now })
        data = .current
    }

    /// Without what says nothing: both sides leave out different empty fields.
    static func tidy(_ j: JSON) -> JSON {
        switch j {
        case .array(let a): return .array(a.map(tidy))
        case .object(let o):
            return .object(JSON.Object(o.compactMap { k, v in
                let t = tidy(v)
                if t.isNull || t == "" || t == false || t == .array([]) || t.object?.isEmpty == true { return nil }
                return (k, t)
            }))
        default: return j
        }
    }
    func same(_ expected: JSON?, _ actual: JSON, _ what: String = "") {
        if let d = jsonDifference(Self.tidy(expected ?? .null), Self.tidy(actual)) { Issue.record("\(what) \(d)") }
    }
    static func games(_ j: JSON?) -> [SportsGame] { try! JSONDecoder().decode([SportsGame].self, from: Data(j!.serialized.utf8)) }
    static func game(_ j: JSON?) -> SportsGame { games(.array([j!]))[0] }
    static func strings(_ a: [String]) -> JSON { .array(a.map { .string($0) }) }
    func league(_ key: String?) -> SportsLeague { data.anyLeague(key!)! }
    var feed: SportsFeed { SportsFeed(SportsHTTP(CannedHTTP(g["answers"]!)), days: days, data: data) }

    @Test func scoreboards() {
        for b in g["scoreboards"]!.array! {
            let key = b["key"]!.string!
            same(b["games"], ESPNParse.events(b["events"]!.array!, league(key), days).asJSON(), key)
        }
        for b in g["dbCases"]!.array! { same(b["games"], SportsDbParse.events(g["dbEvents"]!.array!, league(b["key"]?.string), days).asJSON(), b["key"]!.string!) }
        let dota = g["dota"]!
        same(dota["games"], SportsDbParse.dota(dota["done"]!.array!, live: false, now: days.now()).asJSON(), "dota")
        same(dota["liveGames"], SportsDbParse.dota(dota["live"]!.array!, live: true, now: days.now()).asJSON(), "dota live")
        same(g["soccer"]?["games"], SportsDbParse.soccer(g["soccer"]!["events"]!.array!, data, days).asJSON(), "soccer")
    }

    @Test func slices() async {
        var feed = feed
        feed.db = SportsDbQueue(feed.http, spacing: 0, now: days.now)
        for s in g["slices"]!.array! {
            let key = s["key"]!.string!, games = try? await feed.slice(key)
            if s["games"]!.isNull { #expect(games == nil, "\(key)") } else { same(s["games"], games?.asJSON() ?? .null, key) }
        }
    }

    @Test func calendarDays() {
        for d in g["days"]!.array! {
            let day = d["day"]!.string!
            #expect(SportsDays.adding(1, to: day) == d["plus"]!.string)
            #expect(SportsDays.adding(-7, to: day) == d["minus"]!.string)
            same(d["months"], Self.strings(SportsDays.months(from: day, days: 30)))
            #expect(days.liveRange(day) == d["live"]!.string)
            #expect(days.stamp(days.start(of: day)) == d["stamp"]!.string)
        }
    }

    @Test func lists() {
        let l = g["lists"]!, pool = Self.games(l["pool"])
        let slices = l["splits"]!.array!.map { SportsSlice(at: $0["at"]!.int!, games: Self.games($0["games"])) }
        same(l["merged"], SportsBoard.merge(slices, days).asJSON(), "merged")
        same(l["cards"], SportsBoard.cards(pool).asJSON(), "cards")
        same(l["sorted"], SportsBoard.sorted(pool).asJSON(), "sorted")
        same(l["varied"], SportsPicks.varied(pool, 6).asJSON(), "varied")
        same(l["featured"], SportsPicks.featured(live: pool.filter { $0.state == .live }, upcoming: pool.filter { $0.state == .pre }).asJSON(), "featured")
        same(l["liveKeys"], Self.strings(SportsPicks.liveKeys(data.leagues)), "live keys")
        same(l["hot"], .array(SportsPicks.hot(pool, days, data).map { ["game": .string($0.game.eventId), "reason": .string($0.reason), "icon": .string($0.icon), "score": JSON($0.score), "group": .string($0.group)] }), "hot")
        for (g, c) in zip(pool, l["context"]!.array!) {
            let rows = SportsPicks.context(g, now: days.now()).map { r -> JSON in ["kind": .string(r.kind.rawValue), "value": r.ms.map { JSON($0) } ?? .string(r.text)] }
            same(.array(c.array!.map { ["kind": $0["kind"]!, "value": $0["value"]!] }), .array(rows), "context \(g.id)")
        }
        for s in g["scopes"]!.array! {
            let a = s["answer"]!
            let mine = SportsPicks.scope(data.leagues, selected: s["selected"]!.array!.map { $0.string! }, group: s["group"]!.string!, browsing: s["browsing"]!.bool!, league: s["one"]!.string!)
            #expect(mine.group == a["group"]!.string)
            #expect(mine.groups.sorted() == a["groups"]!.array!.map { $0.string! })
            #expect(mine.options.map(\.key) == a["options"]!.array!.map { $0.string! })
            #expect(mine.league == a["leagueFilter"]!.string)
            #expect(mine.keys == a["leagues"]!.array!.map { $0.string! })
        }
    }

    @Test func channels() {
        let m = g["matching"]!, all = m["channels"]!.array!.map(LiveGoldenTests.channel), index = SportsChannels(all), names = ChannelNames(data)
        #expect(index.channels.map(\.channel.id) == m["prepared"]!.array!.map { $0.string! })
        for (i, c) in all.enumerated() {
            #expect(names.normal(c.name) == m["normal"]![i]!.string!, "\(c.name)")
            #expect(names.label(c.name) == m["chips"]![i]!.string!, "\(c.name)")
        }
        func shown(_ a: [ChannelMatch]) -> JSON { .array(a.map { ["id": .string($0.id), "tier": .string($0.tier.rawValue), "score": JSON($0.score), "attached": JSON($0.attached)] }) }
        for one in m["games"]!.array! {
            let game = Self.game(one["game"]), judge = EventMatch(game)
            for (i, c) in all.enumerated() {
                let e = judge.evidence(c.name), was = one["evidence"]![i]!
                #expect(e.both == was["both"]!.bool && e.conflict == was["conflict"]!.bool && e.numberMatch == was["numberMatch"]!.bool && e.score == was["score"]!.int, "\(game.id) \(c.name)")
            }
            same(one["matches"], shown(index.matches(game, limit: 10)), game.id)
            same(one["attached"], shown(index.matches(game, attached: ["s:26", "s:7"], limit: 4)), "attached \(game.id)")
        }
        for s in m["search"]!.array! { #expect(index.search(s["q"]!.string!, limit: 5).map(\.channel.id) == s["ids"]!.array!.map { $0.string! }) }
    }

    @Test func details() async {
        for d in g["details"]!.array! {
            let key = d["key"]!.string!, league = league(key)
            let asked = SportsGame(eventId: d["id"]!.string!, league: league.tag, state: .live, startMs: d["startMs"]!.int!)
            guard let mine = await feed.detail(asked)?.asJSON().object else { #expect(d["detail"]!.isNull, "\(key)"); continue }
            var flat = mine["game"]!.object!
            for (k, v) in mine where k != "game" { flat[k] = v }
            same(d["detail"], .object(flat), "\(key) \(d["id"]!.string!)")
        }
    }

    @Test func tables() async {
        for t in g["tables"]!.array! {
            let mine = await feed.standings(t["tag"]!.string!)?.asJSON() ?? .null
            guard var o = t["table"]!.object else { #expect(mine.isNull); continue }
            o["groups"] = .array(o["groups"]!.array!.map { group in
                var g = group.object!
                g["rows"] = .array(g["rows"]!.array!.map { row in
                    var r = row.object!
                    for k in ["scoredFor", "scoredAgainst", "difference"] { r[k] = nil }
                    r["athleteId"] = r["athlete"]?["id"]; r["athleteImage"] = r["athlete"]?["image"]
                    r["athlete"] = nil
                    return .object(r)
                })
                return .object(g)
            })
            same(.object(o), mine, t["tag"]!.string!)
        }
        var met = g["meetings"]!.object!
        met["leagueTag"] = nil
        same(.object(met), await feed.headToHead(league("EPL").tag, "12", "13")?.asJSON() ?? .null, "meetings")
    }

    @Test func teams() async {
        let t = g["teams"]!, catalogue = SportsTeams(feed)
        same(t["board"], await catalogue.teams(league("EPL")).teams.asJSON(), "board")
        same(t["table"], await catalogue.teams(league("NBA")).teams.asJSON(), "table")
        #expect(await catalogue.teams(league("NFL")).status == .unavailable)
        same(t["db"]!["teams"], TeamParse.teams(t["db"]!["data"]!, league(t["db"]!["key"]?.string), data).asJSON(), "db")
        let rovers = SportsTeam(teamId: "12", leagueKey: "EPL", group: "soccer", name: "East Rovers", abbr: "EAS")
        let games = await catalogue.schedule(rovers)
        same(t["schedule"], games.asJSON(), "schedule")
        same(t["form"]!["outcomes"], .array(games.map { rovers.outcome($0).map { .string($0.rawValue) } ?? .null }))
        same(t["form"]!["recent"], Self.strings(rovers.form(games).map(\.rawValue)))
    }

    @Test func calendars() throws {
        let c = g["calendars"]!
        func page(_ n: String) -> PageNode { PageNode.read(c["pages"]![n]!.string!) }
        same(c["one"], try OneSchedule.parse(page("one")).asJSON(), "one")
        let cards = try #require(BoxingSchedule.matchroomCards(page("matchroom")))
        same(c["cards"], .array(cards.map { ["url": .string($0.url), "title": .string($0.title), "venue": .string($0.venue), "image": JSON($0.image)] }), "cards")
        let matchroom = [BoxingSchedule.matchroomGame(page("matchroomA"), cards[0], days), BoxingSchedule.matchroomGame(page("matchroomB"), cards[1], days)].compactMap { $0 }
        same(c["matchroom"], matchroom.asJSON(), "matchroom")
        let pbc = try #require(BoxingSchedule.pbcGames(page("pbc"), days)), qb = try #require(BoxingSchedule.queensberryGames(page("queensberry"), days))
        same(c["pbc"], pbc.asJSON(), "pbc")
        same(c["pbcA"], BoxingSchedule.pbcPeople(page("pbcA"), pbc[0]).asJSON(), "pbc people")
        same(c["queensberry"], qb.asJSON(), "queensberry")
        same(c["queensberryA"], BoxingSchedule.queensberryPeople(page("queensberryA"), qb[0]).asJSON(), "queensberry people")
        let all = matchroom + pbc + qb
        same(c["addresses"], .array(all.map { JSON(BoxingSchedule.address($0)) }), "addresses")
        same(c["merged"], BoxingSchedule.merge(all, Self.games(c["supplement"]), days).asJSON(), "merged")
        for d in c["dates"]!.array! {
            #expect(BoxingSchedule.calendarDate(d["d"]!.string!) == d["iso"]!.string, "\(d)")
            #expect(BoxingSchedule.date(inside: d["d"]!.string!) == d["inside"]!.string, "\(d)")
        }
        for t in c["times"]!.array! { #expect(BoxingSchedule.eastern(t["d"]!.string!, t["time"]!.string!) == t["ms"]!.int, "\(t)") }
    }

    @Test func ownKey() async {
        let o = g["ownKey"]!, answers = o["answers"]!, asked = Locked<[String]>([]), now = days.now
        let account = SportsAccount(key: " a-key ", data: data, now: now) { url, key in
            asked.withLock { $0.append("\(key) \(url)") }
            return .init(status: 200, headers: ["x-ratelimit-requests-remaining": "50"], body: JSON.object(["errors": [], "response": answers[url] ?? []]).data)
        }
        func plain(_ j: JSON?, _ tag: String) -> JSON { .array(j!.array!.map { var o = $0.object!; o["league"] = .string(tag); return .object(o) }) }
        // The viewer's day touches two UTC dates; the second has nothing.
        let egypt = league("EGYPT"), khl = league("KHL")
        // The other game of the answer was yesterday's for this viewer; who shows the board leaves it out.
        let football = plain(o["football"], egypt.tag).array!.filter { days.isOn(Self.game($0), "20261223") }
        same(.array(football), .array((await account.board(egypt, "20261223", live: false, days) ?? []).asJSON().array!), "football")
        same(plain(o["hockey"], khl.tag), (await account.board(khl, "20261223", live: true, days) ?? []).asJSON(), "hockey")
        #expect(await account.board(league("EPL"), "20261223", live: false, days) == nil)
        for (key, tag, id) in [("footballDetail", egypt.tag, "100"), ("hockeyDetail", khl.tag, "200")] {
            var game = SportsGame(eventId: id, league: tag, state: .live)
            game.source = "api-sports"
            var flat: JSON.Object = [:]
            for (k, v) in await account.detail(game, days)?.asJSON().object ?? [:] { if k == "game" { for (a, b) in v.object! { flat[a] = b } } else { flat[k] = v } }
            var was = o[key]!.object!
            was["league"] = .string(tag)
            same(.object(was), .object(flat), key)
        }
        let before = asked.withLock { $0.count }
        _ = await account.board(egypt, "20261223", live: false, days)
        #expect(asked.withLock { $0.count } == before)
        #expect(asked.withLock { $0.allSatisfy { $0.hasPrefix("a-key https://v") } })

        let refused = SportsAccount(key: "k", data: data, now: now) { _, _ in .init(status: 200, headers: [:], body: Data(#"{"errors":{"token":"Error/Missing application key."},"response":[]}"#.utf8)) }
        #expect(await refused.board(egypt, "20261223", live: false, days) == nil)
        #expect(await refused.status() == .invalidKey)
        #expect(await SportsAccount(key: "", data: data).status() == .missingKey)
    }

    @Test func addons() {
        let a = g["addons"]!, addons = a["addons"]!.array!
        for c in a["cases"]!.array! {
            let game = Self.game(c["game"]), requests = SportsAddons.requests(addons, game, sport: c["group"]?.string)
            #expect(requests.map { SportsAddons.address($0) } == c["urls"]!.array!.map { $0.string! }, "\(game.id)")
            if let r = requests.first { #expect(SportsAddons.address(r, skip: 100) == c["skip"]!.string) }
            let rows = SportsAddons.merge(SportsAddons.listings(addons[0], addons[0]["manifest"]!["catalogs"]![0]!, a["metas"]!.array!, game))
            same(c["rows"], .array(rows.map { ["id": $0.meta["id"]!, "match": JSON($0.match?.rawValue)] }), game.id)
        }
    }

    @Test func lookups() {
        for p in g["providers"]!.array! {
            var game = SportsGame(eventId: "1", league: p["tag"]!.string!, state: .pre)
            game.broadcasts = p["broadcasts"]!.array!.map { $0.string! }
            same(p["ids"], .array(data.watchProviders(game).map { [.string($0.id), JSON($0.listed)] }), game.league)
        }
        for v in g["venues"]!.array! {
            let q = v["q"]!
            let mine = RacingVenues.venue(league: q["league"]!.string!, venue: q["venue"]?.string, name: q["name"]?.string, startMs: q["startMs"]?.int ?? 0, trackId: q["trackId"]?.int, data, days)
            #expect(mine?.id == v["id"]!.string, "\(q.serialized)")
        }
        let w = g["words"]!
        for s in w["search"]!.array! { #expect(SportsText.search(s["s"]!.string!) == s["out"]!.string!) }
        for s in w["finished"]!.array! { #expect(SportsDays.isFinished(s["s"]!.string!) == s["out"]!.bool!, "\(s["s"]!)") }
        for d in w["dateOnly"]!.array! { #expect(SportsDays.dateOnly(timestamp: d["a"]?.string, date: d["b"]?.string, time: d["c"]?.string) == d["out"]!.string) }
        for i in w["icons"]!.array! { #expect(SportsLineups.play(MatchEvent(type: i["type"]!.string!, text: i["text"]!.string!)) == i["out"]!.string!, "\(i)") }
        for s in w["stats"]!.array! {
            #expect(SportsLineups.stat(s["v"]!.string!, Locale(identifier: "en")) == s["en"]!.string!)
            #expect(SportsLineups.stat(s["v"]!.string!, Locale(identifier: "de")) == s["de"]!.string!)
        }
    }

    @Test func found() async {
        same(g["found"], await feed.search("east west").asJSON(), "found")
    }

    @Test func lineups() {
        let l = g["lineups"]!
        func slots(_ j: JSON?, _ label: String) -> JSON { .array(j!.array!.map { var o = $0.object!; if label != "label" { o["label"] = o[label]; o[label] = nil }; return .object(o) }) }
        func roster(_ n: String) -> [MatchPlayer] { try! JSONDecoder().decode([MatchPlayer].self, from: l["rosters"]![n]!.data) }
        same(slots(l["football"]!["offense"], "slot"), SportsLineups.football(attack: true).asJSON(), "offense")
        same(slots(l["football"]!["defense"], "slot"), SportsLineups.football(attack: false).asJSON(), "defense")
        same(slots(l["depthAnswer"]!["offense"], "slot"), SportsLineups.depth(l["depth"]!, attack: true).asJSON(), "depth")
        same(slots(l["depthAnswer"]!["defense"], "slot"), SportsLineups.depth(l["depth"]!, attack: false).asJSON(), "depth")
        for s in l["slots"]!.array! { same(s["slots"], SportsLineups.venue(s["sport"]!.string!, roster(s["sport"]!.string!)).asJSON(), s["sport"]!.string!) }
        same(slots(l["five"], "slot"), SportsLineups.basketball(roster("basketball")).asJSON(), "five")
        for b in l["baseball"]!.array! {
            let live = b["state"]!.string == "in"
            same(slots(b["defense"], "key"), SportsLineups.baseball(roster("baseball"), live ? .live : .pre, pitcher: live ? "2" : nil).asJSON(), "defense")
            same(b["order"], SportsLineups.batting(roster("baseball"), live ? .live : .pre).asJSON(), "batting")
        }
    }
}
