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
