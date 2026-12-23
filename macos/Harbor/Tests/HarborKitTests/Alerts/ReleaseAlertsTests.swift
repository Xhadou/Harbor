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
            return await round.run(&m, releases: { [list] _ in list }, programs: { _ in [] }, send: { w, m in await sent.add(w, m); return true })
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
            _ = await round.run(&m, releases: { [list] _ in list }, programs: { _ in [AlertItem(channel: "c", called: "One", logo: nil, program: "News", about: "", startMs: 5, date: "2026-12-23")] },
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

    private actor Sent {
        var all: [AlertMessage] = []
        func add(_ w: AlertWay, _ m: AlertMessage) { all.append(m) }
    }
}
