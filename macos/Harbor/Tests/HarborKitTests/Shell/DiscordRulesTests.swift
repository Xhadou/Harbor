import Testing
@testable import HarborKit

struct DiscordRulesTests {
    private typealias P = DiscordRules.Playing
    private let film = P(title: "Show", episode: "S1 E2 · Pilot", year: "2008", poster: "https://p", still: "https://s", paused: false, at: 100, duration: 400)
    private func rules(_ o: JSON.Object = [:]) -> DiscordRules { DiscordRules(settings: o) }

    @Test func itIsOffUntilSwitchedOn() {
        #expect(!rules().enabled && DiscordRules(settings: nil).whenPaused)
        #expect(rules(["discordRichPresence": true]).enabled)
    }

    @Test func aFilmWithItsPictureAndTime() {
        let s = rules().shown(playing: film, browsing: .home, party: nil, now: 1000)
        #expect(s?.details == "Show" && s?.state == "S1 E2 · Pilot" && s?.poster == "https://p" && s?.badge == "https://s")
        #expect(s?.posterText == "Show (2008)" && s?.start == 900 && s?.end == 1300)
        var paused = film; paused.paused = true
        let p = rules().shown(playing: paused, browsing: .home, party: nil, now: 1000)
        #expect(p?.state == "Paused" && p?.start == nil)
        #expect(rules(["discordShowWhenPaused": false]).shown(playing: paused, browsing: .home, party: nil, now: 0)?.details == "Browsing Harbor")
        #expect(rules(["discordShowPoster": false, "discordShowTimestamp": false]).shown(playing: film, browsing: nil, party: nil, now: 0) == .init(details: "Show", state: "S1 E2 · Pilot", posterText: "Show (2008)"))
    }

    @Test func aHiddenTitleIsNamedNowhere() {
        let hidden = rules(["discordHideTitle": true])
        #expect(hidden.shown(playing: film, browsing: nil, party: nil, now: 0) == .init(details: "Watching something"))
        #expect(hidden.shown(playing: film, browsing: nil, party: 2, now: 0)?.state == "In the lobby")
        #expect(hidden.shown(playing: nil, browsing: .init(title: "Show", year: "2008", movie: false, poster: "https://p"), party: nil, now: 0) == .init(details: "Browsing Harbor"))
    }

    @Test func pagesHaveNamesOfTheirOwn() async {
        typealias B = DiscordRules.Browsing
        let lists = BundledLists(bundled), films = await lists.awards() + lists.animeAwards()
        #expect(films.first { $0.type == "oscar" }.map(B.init) == .init("Browsing Oscars", state: "Awards", pictureText: "Oscars"))
        #expect(films.first { $0.type == "annie" }.map(B.init)?.details == "Browsing Awards")
        #expect(films.first { $0.type == "r_anime" }.map(B.init)?.details == "Browsing r/anime Awards")
        #expect(B(.year(1999), kind: "movie") == .init("Browsing 1999 movies") && B(.runtime(90), kind: "tv") == .init("Browsing shows around 90 min"))
        #expect(B(.country(iso: "JP", name: "Japan"), kind: "movie") == .init("Browsing movies from Japan", pictureText: "Japan"))
        #expect(B(.genre(id: 1, name: "Drama"), kind: "tv") == .init("Browsing Drama shows", pictureText: "Drama"))
        #expect(B(person: "Ann", photo: "https://image.tmdb.org/t/p/h632/a.jpg").picture == "https://image.tmdb.org/t/p/w300/a.jpg")
        #expect(B(person: "", photo: nil) == .init("Looking someone up", state: "Cast & crew"))
    }

    @Test func browsingAndAParty() {
        let page = DiscordRules.Browsing(title: "Dune", year: "2021-", movie: true, poster: nil)
        #expect(rules().shown(playing: nil, browsing: page, party: nil, now: 0) == .init(details: "Browsing Dune", state: "2021 · Movie", posterText: "Dune (2021)"))
        #expect(rules(["discordShowWhenBrowsing": false]).shown(playing: nil, browsing: page, party: nil, now: 0) == nil)
        let two = rules().shown(playing: film, browsing: nil, party: 2, now: 0)
        #expect(two?.details == "Watch Party · 2 👥" && two?.state == "Show · S1 E2 · Pilot")
        #expect(rules().shown(playing: nil, browsing: .home, party: 1, now: 0)?.state == "In the lobby")
    }

    @Test func itIsToldAgainOnlyForAChangeOrAJump() {
        let r = rules(), was = r.shown(playing: film, browsing: nil, party: nil, now: 1000)!
        var later = film; later.at = 130
        #expect(!r.shown(playing: later, browsing: nil, party: nil, now: 1030)!.differs(from: was))
        #expect(r.shown(playing: later, browsing: nil, party: nil, now: 1010)!.differs(from: was))
        later.paused = true
        #expect(r.shown(playing: later, browsing: nil, party: nil, now: 1030)!.differs(from: was))
    }
}
