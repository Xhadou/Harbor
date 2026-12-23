import Foundation
import Testing
@testable import HarborKit

/// What the pages of Sports are read from, against the TypeScript's answers (scripts/native-sports-pages-goldens.mjs).
struct SportsPageTests {
    static let golden = Result { try Golden.load("sports-pages") }
    let g: JSON, now: Int, days: SportsDays
    init() throws {
        _ = SportsFixture.ready
        g = try Self.golden.get()
        let at = g["now"]!.int!
        now = at
        days = SportsDays(zone: TimeZone(identifier: g["zone"]!.string!)!, now: { at })
    }

    func same(_ expected: JSON?, _ actual: JSON, _ what: String) {
        if let d = jsonDifference(expected ?? .null, actual) { Issue.record("\(what): \(d)") }
    }
    static func s(_ v: String?) -> JSON { v?.nilIfEmpty.map(JSON.string) ?? .null }
    static func n(_ v: Double?) -> JSON { v.map { .number(JS.string($0)) } ?? .null }
    static func i(_ v: Int?) -> JSON { v.map { .number(String($0)) } ?? .null }

    // MARK: Esports

    private func row(_ m: Esports.Match) -> JSON {
        let teams = m.teams.map { t in JSON.array([.string(t.id), .string(t.name), Self.s(t.code), Self.s(t.logo), Self.i(t.score), t.winner.map(JSON.bool) ?? .null]) }
        return .array([.string(m.title.rawValue), .string(m.matchId), .string(m.state.rawValue), Self.i(m.startMs), .string(m.event.id), .string(m.event.name), Self.s(m.event.logo), Self.s(m.event.stage),
                       .array(teams), Self.i(m.bestOf), .array(m.streams.map { .array([.string($0.title), .string($0.url), .string($0.platform)]) }), .string(m.page)])
    }
    private func rows(_ m: [Esports.Match]?) -> JSON { m.map { .array($0.map(row)) } ?? .null }

    @Test func esportsFeeds() {
        let e = g["esports"]!, next = ["current", "upcoming"]
        same(e["dotaDone"], rows(Esports.openDota(e["dota"]!["done"]!.array!, live: false, now: now)), "OpenDota, played")
        same(e["dotaLive"], rows(Esports.openDota(e["dota"]!["live"]!.array!, live: true, now: now)), "OpenDota, live")
        same(e["bo3Next"], rows(Esports.bo3(e["bo3"]!["next"]!, .cs2, next, now: now)), "Bo3, to come")
        same(e["bo3Done"], rows(Esports.bo3(e["bo3"]!["done"]!, .cs2, ["finished"], now: now)), "Bo3, played")
        same(e["bo3Wrong"], rows(Esports.bo3(e["bo3"]!["wrong"]!, .cs2, next, now: now)), "Bo3 with another title")
        same(e["bo3None"], rows(Esports.bo3(e["bo3"]!["none"]!, .cs2, ["finished"], now: now)), "Bo3 without a count")
        for u in e["bo3Urls"]!.array! { #expect(Esports.bo3Address(Esports.Title(rawValue: u["game"]!.string!)!, u["statuses"]!.array!.map { $0.string! }) == u["url"]!.string!) }
        same(e["riot"], rows(try? EsportsPages.riot(e["riotPage"]!.string!, .lol, now: now)), "Riot")
        same(e["riotNone"], rows(try? EsportsPages.riot("<html></html>", .lol, now: now)), "Riot, another page")
        same(e["blast"], rows(try? EsportsPages.blast(e["blastPage"]!.string!, now: now)), "BLAST")
        same(e["blastNone"], rows(try? EsportsPages.blast("<html></html>", now: now)), "BLAST, another page")
        same(e["broadcasts"], .array(Esports.dotaBroadcasts(e["leagueData"]!).map { .array([.string($0.title), .string($0.url), .string($0.platform)]) }), "a league's broadcasts")
    }

    @Test func esportsRow() throws {
        let e = g["esports"]!
        let all: [Esports.Title: [Esports.Match]] = [
            .dota2: Esports.openDota(e["dota"]!["done"]!.array!, live: false, now: now) + Esports.openDota(e["dota"]!["live"]!.array!, live: true, now: now),
            .cs2: Esports.bo3(e["bo3"]!["next"]!, .cs2, ["current", "upcoming"], now: now)!,
            .lol: try EsportsPages.riot(e["riotPage"]!.string!, .lol, now: now), .rocketleague: try EsportsPages.blast(e["blastPage"]!.string!, now: now),
        ]
        same(e["allowed"], rows(Esports.allowed(all[.cs2]!)), "streams that may be shown")
        let feeds = [Esports.Title.dota2, .cs2, .lol, .rocketleague].map { Esports.Feed(title: $0, matches: all[$0]!, fetchedAt: now) }
        for r in e["rails"]!.array! {
            let keys = r["keys"]!.array?.map { $0.string! }
            if keys != nil { same(r["games"], .array(Esports.titles(keys).map { .string($0.rawValue) }), "titles of \(keys!)") }
            same(r["ids"], .array(Esports.rail(feeds, leagues: keys, now: now).map { .string($0.id) }), "the row for \(keys ?? [])")
        }
    }

    // MARK: Teams and tournaments

    @Test func esportsRankings() {
        let e = g["esports"]!
        for (k, raw) in e["rankings"]!.object! {
            let r = Esports.rankings(raw, now: now)
            let out: JSON = r.map { r in
                ["asOf": .string(r.asOf), "official": .bool(r.isOfficial), "stale": .bool(r.stale), "teams": .array(r.teams.map { t in
                    .array([.string(t.id), .string(t.name), Self.i(t.rank), Self.n(t.points), Self.i(t.change), Self.s(t.logo), Self.s(t.page), .array(t.players.map { .array([.string($0.id), .string($0.name), Self.s($0.image), Self.s($0.profileUrl)]) })])
                })]
            } ?? .null
            same(e["ranked"]![k], out, "ranking, \(k)")
        }
        let r = Esports.rankings(e["rankings"]!["good"]!, now: now)!
        #expect(r.beside("2").map(\.name) == ["Tide"] && r.beside("1").map(\.name) == ["Keel"] && r.beside("99").isEmpty)
    }

    private var feeds: [Esports.Feed] {
        let e = g["esports"]!
        var cs = Esports.Feed(title: .cs2, matches: Esports.bo3(e["cups"]!, .cs2, ["current", "upcoming"], now: now)!, fetchedAt: now)
        cs.cups = Esports.facts(e["cups"]!)
        return [Esports.Feed(title: .dota2, matches: Esports.openDota(e["dota"]!["done"]!.array!, live: false, now: now) + Esports.openDota(e["dota"]!["live"]!.array!, live: true, now: now), fetchedAt: now), cs,
                Esports.Feed(title: .lol, matches: try! EsportsPages.riot(e["riotPage"]!.string!, .lol, now: now), fetchedAt: now), Esports.Feed(title: .rocketleague, matches: try! EsportsPages.blast(e["blastPage"]!.string!, now: now), fetchedAt: now)]
    }

    @Test func esportsDirectory() {
        let e = g["esports"]!, rated = Esports.rated(e["rated"]!.array!, now: now), ranked = Esports.rankings(e["rankings"]!["good"]!, now: now)!
        same(e["ratedOut"], .array(rated.map { .array([.string($0.id), .string($0.name), .string($0.tag), Self.s($0.logo), Self.n($0.rating), Self.i($0.wins), Self.i($0.losses)]) }), "rated teams")
        let rows = Esports.directory(feeds.flatMap(\.matches), ranked.teams)
        same(e["directory"], .array(rows.map { .array([.string($0.title.rawValue), .string($0.teamId), .string($0.name), Self.s($0.logo), Self.i($0.ranking?.rank), .array($0.matches.map { .string($0.matchId) })]) }), "teams")
        for l in e["teamLeagues"]!.array! {
            let t = Esports.Title(rawValue: l["game"]!.string!)!, m = l["events"]!.array!.map { Esports.Match(matchId: "1", title: t, state: .pre, startMs: now, event: .init(id: "1", name: $0.string!), teams: [], page: "") }
            #expect(Esports.league(of: t, m) == l["league"]!.string, "\(l)")
        }
        let found = Esports.squads(feeds, ranked, rated, titles: [.cs2, .dota2], query: " P1", now: now)
        #expect(found.map(\.title) == [.cs2] && found[0].squads.map(\.name) == ["Tide"])
        #expect(Esports.squads(feeds, ranked, rated, titles: [.dota2], query: "", now: now)[0].squads.allSatisfy { $0.rated != nil })
    }

    @Test func esportsCups() async {
        let e = g["esports"]!
        for n in e["seriesNames"]!.array! {
            let name = n[0]!.string!, s = Esports.series(name, n[1]?.string.flatMap(Esports.Title.init(rawValue:)))
            #expect(Esports.plain(name) == n[2]!.string && s?.name == n[3]?.string && Esports.isMajor(name) == n[4]!.bool, "\(name)")
        }
        let status = [SportsGame.State.live: "live", .pre: "upcoming", .post: "completed"], all = Esports.gathered(feeds)
        same(e["cupSums"], .array(all.map { c in .array([.string(c.id), .string(c.name), .array(c.eventIds.map(JSON.string)), Self.s(c.logo), .array(c.teams.map { .string($0.name) }), Self.i(c.matchCount), Self.i(c.liveCount), .string(status[c.state]!), Self.i(c.startMs), Self.i(c.endMs), Self.n(c.prize), Self.s(c.page)]) }), "tournaments")
        same(e["cupOrder"], .array(await Esports.cups(feeds, now: now).map { .array([.string($0.id), Self.s($0.series), Self.s($0.chip), Self.i($0.weight), Self.i($0.score)]) }), "their order")
    }

    /// One of esports keeps to its title: an organisation's name is in several, and its letters in other sports.
    @Test func followedSquads() {
        let team = SportsTeam(.cs2, id: "1", name: "Tide", logo: nil), e = g["esports"]!
        #expect(team.title == .cs2 && team.group == "esports" && team.abbr.isEmpty)
        let mine = Esports.followed(feeds, [team], now: now)
        #expect(!mine.isEmpty && mine.allSatisfy { $0.title == .cs2 && $0.teams.contains { $0.name == "Tide" } })
        #expect(mine.allSatisfy { team.isIn($0.game) } && !feeds[3].matches.contains { team.isIn($0.game) })
        #expect(Esports.followed(feeds, [SportsTeam(teamId: "1", leagueKey: "NBA", group: "basketball", name: "Tide", abbr: "", logo: "")], now: now).isEmpty)
        // As the released app keeps and reads it.
        var f = SportsFavourites(#"{"teams":[{"id":"9","leagueKey":"NBA","group":"basketball","name":"A","abbr":"A","logo":""}],"more":1}"#, .current)
        f.toggle(team)
        let again = SportsFavourites(f.text, .current)
        #expect(again.teams.count == 2 && again.teams[1] == team && again.teams[1].title == .cs2 && f.text.contains(#""more":1"#))
        #expect(f.text.contains(#"{"id":"1","leagueKey":"CS2","group":"esports","name":"Tide","abbr":"","logo":""}"#))
        let done = Esports.bo3(e["bo3"]!["done"]!, .cs2, ["finished"], now: now)!
        #expect(Esports.outcome(done[0], for: team) == .win && Esports.outcome(done[0], for: SportsTeam(.cs2, id: "2", name: "Keel", logo: nil)) == .loss)
    }

    // MARK: NASCAR

    private func game(_ state: String, _ name: String = "NASCAR Cup Series at World Wide Technology Raceway", later: Int = 0) -> SportsGame {
        var s = SportsGame(eventId: "1", league: "NASCAR", state: .init(rawValue: state)!, home: SportsSide(name: name), away: SportsSide(), startMs: 1_789_326_000_000 + later)
        s.context = SportsContext(id: "1", name: name, round: "", draw: "", venue: "", major: false)
        return s
    }
    private func race(_ r: Nascar.Race?) -> JSON {
        guard let r else { return .null }
        let s = Self.s, n = Self.n
        let results = r.results.map { x in JSON.array([s(x.driver.id), s(x.driver.name), s(x.driver.number), s(x.driver.team), s(x.driver.make), s(x.driver.image), n(x.position), n(x.grid), n(x.laps), n(x.lapsLed), s(x.status), n(x.points), n(x.speed)]) }
        return .array([s(r.raceId), s(r.name), s(r.trackName), s(r.trackId.map(String.init)), Self.i(r.startMs), n(r.scheduledLaps), n(r.completedLaps), s(r.state.rawValue), .bool(r.partial), .array(results),
                       .array(r.sessions.map { .array([s($0.name), Self.i($0.startMs), s($0.type)]) })])
    }

    @Test func nascar() {
        let r = g["racing"]!, s = Self.s, n = Self.n
        for (k, series) in [Nascar.Series.cup, .second].enumerated() {
            same(r["drivers"]![k], .array(Nascar.drivers(r["directory"]!, series).map { .array([s($0.id), s($0.name), s($0.image), s($0.number), s($0.team), s($0.url), s($0.hometown), s($0.crewChief)]) }), "drivers of \(series)")
        }
        let table = Nascar.drivers(r["directory"]!, .cup)
        same(r["standings"], .array(Nascar.standings(r["points"]!, table).map { x in
            let f = x.figures
            return .array([s(x.driver.id), s(x.driver.name), n(x.position), n(x.points), n(x.playoffPoints), .array([f.starts, f.wins, f.poles, f.top5, f.top10, f.lapsLed, f.dnf].map(n))])
        }), "points")
        for x in r["starts"]!.array! { #expect(Nascar.start(x["row"]!) == x["ms"]!.int) }
        let games = ["over": game("post"), "named": game("post", "Harbor 300"), "late": game("post", later: 7 * 86_400_000)]
        for m in r["matched"]!.array! {
            let calendar: JSON = .object(["series_1": .array(m["rows"]!.array!.map { $0.int == 5625 ? r["race"]! : r["other"]! })])
            same(m["id"], Nascar.match(games[m["game"]!.string!]!, calendar)?["race_id"] ?? .null, "the race of \(m["game"]!.string!)")
        }
        same(r["over"], race(Nascar.race(game("post"), r["race"]!, weekend: r["weekend"]!, table)), "a race that is over")
        var open = r["unfinished"]!.object!
        open["results"] = r["weekend"]!["weekend_race"]![0]!["results"]!
        same(r["on"], race(Nascar.race(game("in"), r["unfinished"]!, weekend: .object(["weekend_race": .array([.object(open)])]), table, live: r["running"]!)), "a race that is on")
        same(r["bare"], race(Nascar.race(game("pre"), r["unfinished"]!, weekend: nil, [])), "a race to come")
    }

    // MARK: Pages

    private func entrants(_ e: [CompetitionInfo.Entrant]) -> JSON { .array(e.map { .array([Self.i($0.position), .string($0.name), Self.s($0.team), .string($0.result)]) }) }

    @Test func competitions() {
        let p = g["pages"]!, golf = p["golf"]!
        let i = CompetitionInfo.espn(SportsGoldenTests.game(golf["game"]!), golf["answer"]!, days)
        same(golf["out"]!["entrants"], entrants(i.entrants), "a field")
        same(golf["out"]!["sessions"], .array(i.sessions.map { .array([.string($0.name), Self.i($0.startMs), .string($0.status)]) }), "sessions")
        for t in p["text"]!.array! { same(t["out"], entrants(CompetitionInfo.classification(t["s"]!.string)), "results told in words") }
    }

    @Test func teams() {
        let p = g["pages"]!
        same(p["roster"]!["out"], .array(TeamPages.roster(p["roster"]!["raw"]!).map { .array([Self.s($0.id), .string($0.name), .string($0.position ?? ""), .string($0.jersey ?? "")]) }), "roster")
        same(p["stats"]!["out"], .array(TeamPages.statistics(p["stats"]!["raw"]!).map { .array([.string($0.label), .string($0.value)]) }), "figures")
        same(p["events"]!["out"], .array(TeamPages.events(p["events"]!["raw"]!, "10").map { .array([.string($0.name), .string($0.status ?? ""), Self.s($0.score)]) }), "results")
    }

    @Test func oddsAndRecords() {
        let p = g["pages"]!, o = p["odds"]!
        same(o["out"], .array(MarketOdds.parse(o["raw"]!, SportsGoldenTests.game(o["game"]!)).map { m in .array([.string(m.question), .string(m.url), .array(m.outcomes.map { .array([.string($0.name), Self.n($0.probability)]) })]) }), "a market")
        for r in p["records"]!.array! { same(r["out"], BoxingRecord.parse(r["s"]!.string).map { .array($0.map { .string($0.value) }) } ?? .null, "a boxer's record") }
        for s in p["search"]!.array! { #expect(AthletePages.search(s["name"]!.string!, s["league"]!.string!) == s["url"]!.string!) }
    }
}
