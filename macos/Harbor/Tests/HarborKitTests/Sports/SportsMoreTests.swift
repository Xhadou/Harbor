import Foundation
import Testing
@testable import HarborKit

struct CupWikiTests {
    static let page = """
    <!-- a stray | pipe }} --> {{Infobox league
    |name=IEM Katowice 2026|organizer=[[ESL]]|organizer2=Intel<ref>x|y</ref>
    |country=Poland|city=Katowice|venue=[https://spodek.example/ Spodek Arena]
    |prizepoolusd={{:IEM/2026/prizepool}}|team_number=24|format=Swiss, then playoffs
    |map1=Mirage|map2=[[Nuke|Nuke]]}}
    ==Prize Pool==
    {{TeamPrizePool|{{Slot|place=1|usdprize=400,000|{{TeamOpponent|vitality}}}}{{Slot|place=2|usdprize=$180,000.00|{{TeamOpponent|spirit}}}}{{Slot|place=3-4|{{TeamOpponent|}}}}}}
    ==Playoffs==
    {{Bracket|Bracket/4|id=abc
    |R1M1={{Match|bestof=3|opponent1={{TeamOpponent|vitality|score=2|win=1}}|opponent2={{TeamOpponent|g2|score=1}}
    |map1={{Map|map=Mirage|t1t=7|t1ct=6|t2t=5|t2ct=4}}|map2={{Map|map=Nuke|score1=9|score2=13}}}}
    |R1M2={{Match|opponent1={{TeamOpponent|}}|opponent2={{TeamOpponent|}}}}
    |R2M1={{Match|opponent1={{TeamOpponent|vitality|score=W}}|opponent2={{TeamOpponent|spirit|score=FF}}}}}}
    """

    @Test func theBoxTheMoneyAndTheRounds() throws {
        let f = try #require(WikiText.facts(Self.page))
        #expect(f.name == "IEM Katowice 2026" && f.hosts == ["ESL", "Intel"] && f.place == "Katowice, Poland" && f.teams == 24 && f.format == "Swiss, then playoffs")
        #expect(f.venue == "Spodek Arena" && f.venueUrl == "https://spodek.example/" && f.maps == ["Mirage", "Nuke"])
        #expect(f.usd == nil && f.usdPage == "IEM/2026/prizepool")
        #expect(f.prizes.map(\.place) == ["1", "2"] && f.prizes.map(\.usd) == [400_000, 180_000] && f.prizes[0].teams == ["vitality"] && f.prizes[1].rank == 2)
        let tree = try #require(f.trees.first)
        #expect(tree.map(\.number) == [1, 2] && tree[0].matches.count == 1 && !f.listOnly)
        let m = tree[0].matches[0]
        #expect(m.sides.map(\.name) == ["vitality", "g2"] && m.sides[0].winner && m.sides.map(\.score) == ["2", "1"])
        #expect(m.maps.map(\.name) == ["Mirage", "Nuke"] && m.maps.map(\.scores) == [[13, 9], [9, 13]])
        #expect(tree[1].matches[0].sides[1].score == "FF")
    }

    @Test func stubsAreNoTree() {
        let f = WikiText.facts("{{Infobox league|name=X}}{{Bracket|Bracket/2|R1M1={{Match|opponent1={{TeamOpponent|}}}}}}")
        #expect(f?.trees.isEmpty == true && f?.listOnly == true)
        #expect(WikiText.facts("{{Infobox team|name=X}}") == nil)
        #expect(WikiText.money("2.881.791") == 2_881_791 && WikiText.money("$1,000,000.00") == 1_000_000 && WikiText.money("tba") == nil)
    }

    private actor Log { var urls: [(String, Int)] = []; func add(_ u: String, _ at: Int) { urls.append((u, at)) } }
    private struct Site: HTTPClient {
        let log: Log
        var status = 200
        func send(_ r: HTTPRequest) async throws -> HTTPResponse {
            await log.add(r.url, nowMs())
            if status != 200 { return HTTPResponse(status, "") }
            let text = r.url.contains("prizepool") ? "1,250,000" : r.url.contains("IEM%20Katowice") ? CupWikiTests.page : nil
            guard let text else { return HTTPResponse(200, #"{"query":{"pages":[{"missing":true}]}}"#) }
            return HTTPResponse(200, JSON.object(.init([("query", .object(.init([("pages", .array([.object(.init([("revisions", .array([.object(.init([("slots", .object(.init([("main", .object(.init([("content", .string(text))])))])))]))]))]))]))])))])).serialized)
        }
    }
    private static func cup(_ name: String, _ t: Esports.Title = .cs2) -> Esports.Cup { Esports.Cup(id: "x", title: t, name: name) }

    @Test func pagesAreReadOneByOneAndKept() async throws {
        let log = Log(), folder = FileManager.default.temporaryDirectory.appending(path: "cupwiki-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let wiki = CupWiki(Site(log: log), folder: folder, gap: 120)
        let f = try #require(await wiki.facts(Self.cup("IEM Katowice 2026")))
        #expect(f.usd == 1_250_000 && f.page == "https://liquipedia.net/counterstrike/IEM_Katowice_2026")
        #expect(await wiki.facts(Self.cup("Nobody Knows It")) == nil)
        #expect(await wiki.facts(Self.cup("Nobody Knows It")) == nil)
        var urls = await log.urls
        #expect(urls.count == 3)
        #expect(zip(urls, urls.dropFirst()).allSatisfy { $1.1 - $0.1 >= 60 })
        // What is still good isn't asked for again, not even by the next one who reads.
        #expect(await CupWiki(Site(log: log), folder: folder, gap: 0).facts(Self.cup("IEM Katowice 2026"))?.venue == "Spodek Arena")
        urls = await log.urls
        #expect(urls.count == 3)
    }

    @Test func otherWikisKeepTheirMatchesElsewhere() async {
        let f = await CupWiki(Site(log: Log()), folder: nil, gap: 0).facts(Self.cup("IEM Katowice 2026", .dota2))
        #expect(f?.trees.isEmpty == true && f?.listOnly == true && f?.prizes.count == 2)
    }

    @Test func theInternationalHasItsOwnPage() {
        var c = Self.cup("The International 2026", .dota2)
        c.series = "The International"
        #expect(c.pages == ["The International/2026", "The International 2026"])
    }
}

struct SportsTubeTests {
    private static func video(_ id: String, _ title: String, owner: String = "UCWJ2lWNubArHWmf3FIHbfcQ", more: String = "") -> String {
        #"{"videoRenderer":{"videoId":"\#(id)","title":{"runs":[{"text":"\#(title)"}]},"ownerText":{"runs":[{"text":"NBA","navigationEndpoint":{"browseEndpoint":{"browseId":"\#(owner)"}}}]},"lengthText":{"simpleText":"9:58"}\#(more)}}"#
    }
    @Test func onlyWhatNamesThePerson() {
        let html = #"<script>var ytInitialData = {"metadata":{"channelMetadataRenderer":{"externalId":"UCWJ2lWNubArHWmf3FIHbfcQ"}},"contents":["# + [
            Self.video("aaaaaaaaaaa", "Nikola Jokić highlights {best}"), Self.video("bbbbbbbbbbb", "Somebody else"), Self.video("ccccccccccc", "NIKOLA JOKIC live", more: #","isLiveNow":true"#),
            Self.video("ddddddddddd", "Nikola Jokic of another", owner: "UCother"), #"{"adSlotRenderer":{},"x":\#(Self.video("eeeeeeeeeee", "Nikola Jokic ad"))}"#, Self.video("fffffffffff", "Nikola Jokic again"),
        ].joined(separator: ",") + "]};</script>"
        let c = TubePages.athlete(html, "Nikola Jokić", channel: TubePages.channels("NBA").first)
        #expect(c.map(\.tube) == ["aaaaaaaaaaa", "fffffffffff"] && c[0].duration == "9:58" && c[0].publisher == "NBA")
        #expect(TubePages.athlete(html, "Nikola Jokić", channel: TubePages.channels("NFL").first).isEmpty)
        #expect(TubePages.athlete("<html></html>", "Nikola Jokić", channel: nil).isEmpty)
        #expect(TubePages.channels("nxs").map(\.name) == ["NASCAR"] && TubePages.channels("CS2").count == 2 && TubePages.channels("CURLING").isEmpty)
    }

    @Test func whichFilmsAreOfATournament() {
        let day = 86_400_000, now = 1_790_000_000_000
        var cup = Esports.Cup(id: "x", title: .cs2, name: "IEM Katowice 2026")
        cup.startMs = now - 2 * day; cup.endMs = now + 5 * day
        cup.teams = [.init(id: "", name: "Vitality", logo: nil), .init(id: "", name: "Team Spirit", logo: nil)]
        let today = isoOf(now - 3_600_000)
        func fits(_ t: String, _ at: String? = nil) -> Bool { TubePages.isOf(t, published: at ?? today, cup: cup, now: now) }
        #expect(fits("The road to IEM Katowice") && fits("Vitality vs Team Spirit - Highlights"))
        #expect(!fits("Vitality vs G2") && !fits("IEM Katowice 2024 grand final") && !fits("Classic: IEM Katowice") && !fits("IEM Katowice", isoOf(now - 20 * day)))
    }

    @Test func aChannelsFeed() {
        let c = TubePages.Channel(id: "UCx", name: "X")
        let xml = #"<feed xmlns="a"><entry><yt:videoId>aaaaaaaaaaa</yt:videoId><yt:channelId>UCx</yt:channelId><title>Tom &amp; Jerry</title><published>2026-12-20T10:00:00+00:00</published></entry><entry><yt:videoId>bbbbbbbbbbb</yt:videoId><yt:channelId>UCy</yt:channelId><title>No</title><published>2026-12-20T10:00:00+00:00</published></entry></feed>"#
        #expect(TubePages.feed(xml, c).map(\.title) == ["Tom & Jerry"])
        #expect(TubePages.feed("<!DOCTYPE x>" + xml, c).isEmpty)
    }
}

struct TennisTests {
    @Test func tournamentsOnceAndInOrder() throws {
        let raw = try JSON(parsing: Data(#"[{"id":"1","name":"Later Open","date":"2026-12-30T00:00Z","status":{"type":{"state":"pre"}}},{"id":"2","name":"Wimbledon","major":true,"venue":{"displayName":"London"},"date":"2026-12-20T00:00Z","endDate":"2027-01-02T00:00Z","status":{"type":{"state":"in"}}},{"id":"2","name":"Wimbledon","status":{"type":{"state":"in"}}},{"id":"3","name":"Lyon Challenger"},{"id":"4","name":"Over Cup","date":"2026-12-01T00:00Z","status":{"type":{"state":"post"}}}]"#.utf8))
        let c = TennisPages.sorted(raw.array!.compactMap { TennisPages.cup($0, "ATP") })
        #expect(c.map(\.name) == ["Wimbledon", "Later Open", "Over Cup"] && c[0].major && c[0].venue == "London")
    }

    @Test func theDrawRoundByRound() throws {
        func m(_ id: String, _ round: String, _ rid: Int, _ day: Int, _ a: String, _ b: String) -> String {
            #"{"id":"\#(id)","date":"2026-12-\#(day)T10:00Z","round":{"id":"\#(rid)","displayName":"\#(round)"},"court":{"displayName":"Centre"},"status":{"type":{"state":"post","shortDetail":"Final"}},"competitors":[{"order":2,"athlete":{"displayName":"\#(b)","flag":{"href":"https://f/b.png"}},"linescores":[{"value":4.0},{"value":6}]},{"order":1,"winner":true,"athlete":{"displayName":"\#(a)"},"linescores":[{"value":6},{"value":7}]}]}"#
        }
        let e = try JSON(parsing: Data(#"{"id":"2","status":{"type":{"state":"in"}},"previousWinners":[{"displayName":"Old Champion","type":{"text":"Men's Singles"}}],"groupings":[{"grouping":{"displayName":"Men's Singles"},"competitions":[\#(m("9", "Final", 7, 28, "Ann", "Bob")),\#(m("1", "Round 1", 1, 21, "Ann", "Cid")),\#(m("2", "Round 1", 1, 20, "Bob", "TBD"))]}]}"#.utf8))
        let d = TennisPages.draw(e, TennisCup(number: "2", tour: "ATP", name: "W", venue: "", major: true, startMs: 0, endMs: 0, state: .pre))
        #expect(d.cup.state == .live && d.champions.map(\.name) == ["Old Champion"] && d.sections.map(\.name) == ["Men's Singles"])
        #expect(d.sections[0].rounds.map(\.name) == ["Round 1", "Final"] && d.sections[0].rounds[0].matches.map(\.id) == ["1"])
        let p = d.sections[0].rounds[1].matches[0].players
        #expect(p.map(\.name) == ["Ann", "Bob"] && p[0].winner && p.map(\.sets) == [["6", "7"], ["4", "6"]] && p[1].flags == ["https://f/b.png"])
    }
}

struct ClipOrderTests {
    init() { _ = SportsFixture.ready }

    private func clip(_ id: String, _ day: String?, tube: Bool) -> AthleteClip {
        var c = AthleteClip(id: id, title: id, url: "https://example.com/\(id)")
        c.published = day; c.tube = tube ? id : nil
        return c
    }

    @Test func youTubeFirstThenByDayEachOnce() {
        let espn = [clip("a", "2026-05-01T00:00:00Z", tube: false), clip("b", "2026-05-03T00:00:00Z", tube: false)]
        let tube = [clip("c", "2026-01-01T00:00:00Z", tube: true), clip("d", nil, tube: true), clip("a", nil, tube: true)]
        #expect(AthleteClip.together(espn, tube).map(\.id) == ["c", "d", "b", "a"])
    }

    @Test func aTournamentsMapsFindTheirDrawings() {
        var f = CupFacts(); f.maps = ["Dust II", "de_dust2", "Nuke", "Somewhere"]
        let g = f.grounds(.cs2)
        #expect(g.map(\.name) == ["Dust II", "Nuke", "Somewhere"])
        #expect(g[0].map != nil && g[1].map?.layers?.count == 2 && g[2].map == nil)
        f.maps = ["Bonsai"]
        #expect(f.grounds(.valorant).first?.name == "Split")
    }
}
