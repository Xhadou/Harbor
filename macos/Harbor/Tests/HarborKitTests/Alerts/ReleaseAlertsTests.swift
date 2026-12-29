import Foundation
import Testing
@testable import HarborKit

@Suite struct ReleaseAlertsTests {
    private let store = MemoryStore()
    private let today = "2026-12-23"

    private func film(_ id: String, _ date: String, movie: Bool = true, anime: Bool = false) -> Release {
        Release(title: Meta(id: id, type: movie ? "movie" : "series", name: "T\(id)"), date: date, isAnime: anime)
    }

    @Test func theFirstLookOnlyNotes() async {
        var s = AlertSettings(["later": 1])
        s.put(.discord, " https://discord.com/api/webhooks/1/x ")
        #expect(s.doc["later"]?.int == 1 && s.ready(.discord) && !s.ready(.telegram))
        let round = AlertRound(settings: s, rules: [], today: today)
        var list = [film("a", today)]
        let sent = Sent()
        func look() async -> Int {
            var m = AlertMemory(store, profile: "p", today: today)
            return await round.run(&m, releases: { [list] _, _ in list }, programs: { _ in [] }, send: { w, m in await sent.add(w, m); return true })
        }
        #expect(await look() == 0)
        list += [film("b", "2026-12-25"), film("c", "2026-12-26")]
        #expect(await look() == 1)
        #expect(await sent.all.map(\.text) == ["Harbor: 1 upcoming release from your library"])
        #expect(await look() == 0)
    }

    @Test func rulesPickTheirOwn() async {
        var s = AlertSettings(nil)
        s.turn("desktopEnabled", true)
        s.turn(.library, false)
        let rule = AlertRule(id: "r", name: "Films", event: .newMovie, ways: [.desktop, .discord])
        var tv = AlertRule(id: "l", name: "Live", event: .newMovie, ways: [.desktop])
        tv.become(.liveTvEvent)
        #expect(tv.leadMinutes == 15 && tv.favoritesOnly)
        let sent = Sent(), round = AlertRound(settings: s, rules: [rule, tv], today: today)
        var list = [film("old", today)]
        for _ in 0..<2 {
            var m = AlertMemory(store, profile: "p", today: today)
            _ = await round.run(&m, releases: { [list] _, _ in list }, programs: { _ in [AlertItem(channel: "c", called: "One", logo: nil, program: "News", about: "", startMs: 5, date: "2026-12-23")] },
                                send: { w, m in await sent.add(w, m); return true })
            list += [film("new", today), film("show", today, movie: false), film("anime", today, anime: true)]
        }
        #expect(await sent.all.map { $0.items.map(\.name) } == [["News — One"], ["Tnew"]])
    }

    @Test func whatIsPosted() {
        let to = AlertSettings.telegramAddress(token: "12:ab", chat: "@my chat")
        #expect(AlertSettings.telegramParts(to) == ("12:ab", "@my chat"))
        let m = AlertMessage(text: "Hello", items: [AlertItem(film("a", today))])
        #expect(m.items[0].link.flatMap { OpenedLink($0.address) } == .title(SharedTitle(type: "movie", id: "a"), video: nil))
        #expect(m.body(.telegram, to: to)["chat_id"]?.string == "@my chat")
        #expect(m.body(.telegram, to: to)["text"]?.string == "Hello\n\n🎬 *Ta* · 2026-12-23")
        #expect(m.body(.discord, to: "")["embeds"]?[0]?["title"]?.string == "Ta")
        #expect(AlertRound.day("2026-12-31", plus: 1) == "2027-01-01")
    }

    /// The rule's own ticks are asked for, any one genre being enough; without ticks it is the profile's calendar.
    @Test func aRuleAsksForWhatIsTicked() async {
        var r = AlertRule(["id": "g", "name": "G", "later": 1, "trigger": ["event": "fromGenre", "genreIds": [27], "mediaType": "movie", "more": 2], "channels": ["desktop": true]])!
        #expect(r.ticked == ["27"] && !r.ofShows)
        r.tick("18"); r.tick("27")
        #expect(r.ticked == ["18"])
        #expect(r.doc["later"]?.int == 1 && r.doc["trigger"]?["more"]?.int == 2 && r.doc["trigger"]?["genreIds"] == [18])
        #expect(r.asks?.movieGenres == [18] && r.asks?.shows == false && r.asks?.movies == true)
        r.tick("28"); r.tick("12"); r.ofShows = true
        // Two of the films' genres are one of the shows'.
        #expect(r.asks?.showGenres == [18, 10759] && r.asks?.movies == false && r.asks?.movieGenres == [])
        r.become(.fromCountry)
        #expect(r.ticked.isEmpty && r.asks == nil && r.doc["trigger"]?["countryCodes"] == [])
        r.tick("JP")
        #expect(r.asks?.countries == ["JP"] && r.doc["trigger"]?["countryCodes"] == ["JP"])
        r.become(.fromProvider); r.tick("8")
        #expect(r.asks?.services == [8] && r.doc["trigger"]?["providerIds"] == [8])
        r.become(.fromTrackedPerson); r.tick("7")
        #expect(r.asks?.people == [7])
        r.become(.newMovie); r.tick("7")
        #expect(r.asks == nil && r.doc["trigger"]?.object?.count == 1)
        #expect(AlertRule.leads.last == 120 && AlertRule.countries.count == 8)
    }

    @Test func ticksGoToTheCalendarAndAnyGenreWillDo() async throws {
        var s = AlertSettings(nil)
        s.turn("desktopEnabled", true)
        s.turn(.library, false)
        var some = AlertRule(id: "s", name: "Some", event: .newMovie, ways: [.desktop]), all = AlertRule(id: "a", name: "All", event: .newMovie, ways: [.desktop])
        some.become(.fromGenre); some.tick("27"); some.tick("53")
        all.become(.fromGenre)
        let asked = Asked()
        var m = AlertMemory(store, profile: "t", today: today)
        _ = await AlertRound(settings: s, rules: [some, all], today: today).run(&m, releases: { source, own in await asked.add(source, own); return [] }, programs: { _ in [] }, send: { _, _ in true })
        #expect(await asked.all.map(\.0) == [.custom, .custom])
        #expect(await asked.all.map { $0.1?.movieGenres } == [[27, 53], nil])

        let http = web { a in a.path == "discover/movie" ? results([HarborKitTests.film(1, nil, ["release_date": "2026-12-24"])]) : nil }
        let found = try await ReleaseCalendar(browsing: browsing(http), settings: nil, choices: some.asks).month(2026, 12, from: .custom)
        #expect(found.map(\.title.id) == ["tmdb:movie:1"])
        #expect(http.sent.allSatisfy { WebAsk($0.url).query["with_genres"] == "27|53" })
    }

    @Test func anItemCarriesItsMomentAndItsSign() {
        var r = film("a", today, movie: false)
        r.at = 5
        #expect(AlertItem(r).at == 5 && AlertItem(r).mark == "📺")
        #expect(AlertItem(film("a", today)).mark == "🎬" && AlertItem(film("a", today, anime: true)).mark == "🍙")
        #expect(AlertItem(channel: "c", called: "One", logo: nil, program: "News", about: "", startMs: 9, date: today).at == 9)
    }

    private actor Asked {
        var all: [(CalendarSource, CustomCalendar?)] = []
        func add(_ s: CalendarSource, _ c: CustomCalendar?) { all.append((s, c)) }
    }

    private actor Sent {
        var all: [AlertMessage] = []
        func add(_ w: AlertWay, _ m: AlertMessage) { all.append(m) }
    }
}
