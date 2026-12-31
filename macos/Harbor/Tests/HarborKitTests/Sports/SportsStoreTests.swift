import Foundation
import Testing
@testable import HarborKit

/// What Sports keeps, in the released app's own shapes, and the slices as they come in.
struct SportsStoreTests {
    init() { _ = SportsFixture.ready }

    @Test func favouritesKeepWhatTheyDontKnow() throws {
        let store = MemoryStore(), stores = SportsStores(store, profile: "p1")
        #expect(stores.favourites() == SportsFavourites())
        store.set(#"{"leagues":["EPL"],"teams":[{"id":"12","leagueKey":"EPL","name":"East Rovers"},{"id":"12","leagueKey":"EPL"},{"id":"","leagueKey":"NBA"}],"home":{"soccer":"12"},"later":[1]}"#, for: "harbor.sports.favourites.v1.p1")
        var f = stores.favourites()
        #expect(f.teams.count == 1 && f.teams[0].group == "soccer" && f.isHome(f.teams[0]) && !f.personalized)
        f.toggle(SportsTeam(teamId: "30", leagueKey: "NBA", group: "basketball", name: "River Hawks"))
        f.toggle(league: "NBA")
        f.personalized = true
        stores.save(f)
        let kept = try JSON(parsing: #require(store.string("harbor.sports.favourites.v1.p1")))
        #expect(kept["later"]?[0]?.int == 1 && kept["leagues"]?.array?.count == 2 && kept["teams"]?[1]?["id"]?.string == "30" && kept["personalized"]?.bool == true)
        f.toggle(f.teams[0])
        #expect(f.home.isEmpty && f.teams.count == 1)
        #expect(SportsStores(store, profile: "p2").favourites().teams.isEmpty)
    }

    @Test func remindersFollowTheSchedule() throws {
        let store = MemoryStore(), stores = SportsStores(store, profile: "p1"), now = 1_798_000_000_000
        var g = SportsGame(eventId: "7", league: "EPL", state: .pre, startMs: now + 3_600_000)
        g.home.name = "A"; g.away.name = "B"
        var r = SportsReminder(g, lead: 15, channels: ["discord"])
        #expect(r.id == "espn:EPL:7" && r.name == "A vs B")
        #expect(!r.isDueHere(now) && r.isDueHere(now + 46 * 60_000) && r.due(now + 46 * 60_000) == ["discord"])
        r.shownAt = now
        stores.save([r])
        #expect(stores.reminders(now: now) == [SportsReminder(try JSON(parsing: store.string("harbor.sports.reminders.v1.p1")!)[0]!, now: now)!])
        g.startMs += 600_000
        var kept = stores.reminders(now: now)[0]
        let moved = kept.follow(g), again = kept.follow(g)
        #expect(moved && !again && kept.startMs == g.startMs && kept.shownAt == nil)
        #expect(stores.reminders(now: now + 30 * 86_400_000).isEmpty)
    }

    @Test func theNoticesAnswer() {
        let stores = SportsStores(MemoryStore(), profile: "p")
        #expect(stores.consent == .unknown)
        stores.set(.accepted)
        #expect(stores.consent == .accepted)
        #expect(SportsConsent.read(#"{"version":2,"status":"accepted","acceptedAt":"2026-12-01T00:00:00.000Z"}"#) == .unknown)
        #expect(SportsConsent.read(#"{"version":1,"status":"declined"}"#) == .unknown)
    }

    /// Formatters are kept: one made for a language or zone must not answer for another.
    @Test func keptDateFormattersFollowTheLanguageAndTheZone() {
        let ms = 1_798_056_000_000, gb = Locale(identifier: "en_GB"), fr = Locale(identifier: "fr_FR")
        let utc = SportsDays(zone: .gmt), tokyo = SportsDays(zone: TimeZone(identifier: "Asia/Tokyo")!)
        let first = utc.clock(ms, locale: gb)
        #expect(tokyo.clock(ms, locale: gb) != first)
        #expect(utc.format(ms, "EEEE", fr) != utc.format(ms, "EEEE", gb))
        #expect(utc.clock(ms, locale: gb) == first)
    }

    @Test func aLeagueThatFailsKeepsWhatItSaid() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sports-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Locked(1_798_056_000_000), days = SportsDays(zone: .gmt, now: { clock.withLock { $0 } })
        let day = days.today, site = SportsFeed.site
        let event = #"{"events":[{"id":"1","date":"2026-12-23T21:00Z","competitions":[{"id":"1","competitors":[{"homeAway":"home","team":{"id":"1","displayName":"A"}},{"homeAway":"away","team":{"id":"2","displayName":"B"}}]}]}]}"#
        let epl = "\(site)/soccer/eng.1/scoreboard?dates=\(day)&limit=200", keys = ["EPL@\(day)@day", "NBA@\(day)@day"]
        let first = SportsSchedule(SportsFeed(SportsHTTP(CannedHTTP([epl: .string(event)])), days: days), folder: folder)
        var last = SportsSnapshot()
        for await s in first.load(keys) { last = s }
        #expect(last.games.map(\.eventId) == ["1"] && last.failed == [keys[1]] && last.pending == 0 && !last.stale)
        // Another launch, later, with nothing reachable: the game is there, and said to be from before.
        try await Task.sleep(for: .seconds(2.3))
        clock.withLock { $0 += 3_600_000 }
        let second = SportsSchedule(SportsFeed(SportsHTTP(CannedHTTP([:])), days: days), folder: folder)
        #expect(await second.snapshot(keys).stale)
        for await s in second.load(keys) { last = s }
        #expect(last.games.count == 1 && last.games[0].savedAt != nil && last.stale && last.failed.count == 2)
    }

    @Test func anOpenedPageGoesBeforeTheSchedules() async throws {
        let canned = CannedHTTP([:]), db = SportsDbQueue(SportsHTTP(canned), spacing: 100)
        // How many had gone out by then depends on how busy the machine is; what matters is that few more do.
        let before = await withTaskGroup(of: Void.self) { group in
            for n in 0..<8 { group.addTask { _ = try? await db.get("day\(n)", later: true) } }
            while canned.asked.withLock({ $0.isEmpty }) { try? await Task.sleep(for: .milliseconds(5)) }
            let before = canned.asked.withLock { $0.count }
            group.addTask { _ = try? await db.get("opened") }
            return before
        }
        let asked = canned.asked.withLock { $0.map(\.url) }
        #expect(asked.count == 9 && asked.prefix(before + 2).contains { $0.hasSuffix("/opened") })
    }

    @Test func pagesAreOnlyRead() {
        let page = PageNode.read(#"<!doctype html><ul><li class="a b">One<li class=b>Two &amp; <b>three</b></ul><script>if (a < b) { "<p class='b'>" }</script><p data-x='1'>Last<br>line"#)
        #expect(page.all(".b").map(\.text) == ["One", "Two & three"])
        #expect(page.first("ul li.a")?["class"] == "a b")
        #expect(page.first("p[data-x]")?.text == "Lastline" && page.first("ul p") == nil)
        #expect(PageNode.read("<a href=x").all("a").count == 1 && PageNode.read("").all("a").isEmpty && PageNode.read("a < b <").text == "a < b <")
    }
}
