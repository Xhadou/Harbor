import Foundation
import Testing
@testable import HarborKit

struct LetterboxdTests {
    private let store = MemoryStore(), secrets = MemoryStore(), clock = TestClock()
    private func made(_ http: StubHTTP) -> (Letterboxd, Trackers) {
        let t = Trackers(store: store, secrets: secrets, version: "t", primary: { "me" }, http: http, now: clock.read)
        return (Letterboxd(trackers: t, http: http, now: clock.read), t)
    }

    @Test func theChoiceKeepsWhatItDoesntKnow() throws {
        var c = LetterboxdChoice(JSON.parse(#"{"letterboxd":{"enabled":true,"mode":"public","username":"kay","selectedCatalogs":["letterboxd-watchlist","letterboxd-top250"],"listRefs":[],"hiddenCatalogs":[],"catalogOrder":[],"later":5}}"#).object)
        #expect(c.enabled && !c.full && c.ratingsOnPosters)
        c.add(.init(id: "42", name: "Best", owner: "ann", films: 12))
        #expect(c.picked.last == "letterboxd-list-42")
        let o = try #require(c.stored.object)
        #expect(o.int("later") == 5)
        // The address the released app builds from the same choice.
        let text = String(decoding: try #require(Data(base64Encoded: o.content("encodedConfig")!.replacing("-", with: "+").replacing("_", with: "/") + "==".prefix((4 - o.content("encodedConfig")!.count % 4) % 4))), as: UTF8.self)
        #expect(try JSON(parsing: text) == ["u": "kay", "c": ["popular": false, "top250": true, "watchlist": true], "l": ["42"], "r": true])
        c.remove(c.lists[0])
        #expect(c.lists.isEmpty && c.picked == ["letterboxd-watchlist", "letterboxd-top250"])
    }

    @Test func signingInAsksForTheCodeAndKeepsNoPassword() async throws {
        let http = StubHTTP { r in
            if r.url.hasSuffix("/auth/login") {
                return r.bodyText.contains("totp") ? HTTPResponse(200, #"{"userToken":"tok","user":{"id":"u1","username":"kay","displayName":"Kay"},"lists":[{"id":"1"}]}"#) : HTTPResponse(401, #"{"code":"2FA_REQUIRED","error":"code"}"#)
            }
            return HTTPResponse(200, "{}")
        }
        let (l, t) = made(http), c = LetterboxdChoice(["letterboxd": ["enabled": true, "mode": "full", "selectedCatalogs": ["letterboxd-diary"]]])
        #expect(await l.signIn("me", username: "kay", password: "secret", code: nil, c) == .needsCode)
        #expect(await l.signIn("me", username: "kay", password: "secret", code: "123456", c) == .done(username: "kay"))
        let kept = try #require(await t.entries("me")[Letterboxd.key]?.v)
        #expect(!kept.contains("secret"))
        #expect(try JSON(parsing: kept) == ["userToken": "tok", "userId": "u1", "username": "kay", "displayName": "Kay", "loginAt": JSON(clock.now), "lists": [["id": "1"]]])
        #expect(http.sent.last?.url == "https://api.stremboxd.com/auth/preferences")
        // Told once; the same again is nothing new.
        await l.tell("me", c)
        #expect(http.sent.count == 3)
        #expect(await l.active("me", c))
        await l.disconnect("me")
        #expect(await !l.active("me", c))
    }

    @Test func rowsComeInTheOrderArranged() async {
        let film = { @Sendable (n: Int) in #"{"id":"tt\#(n)","name":"F\#(n)","year":2001}"# }
        let http = StubHTTP { r in
            if r.url.hasSuffix("manifest.json") { return HTTPResponse(200, #"{"id":"community.stremboxd","catalogs":[{"id":"letterboxd-watchlist","name":"kay's Watchlist"}]}"#) }
            let n = r.url.contains("popular") ? 3 : 5
            return HTTPResponse(200, #"{"metas":[\#((1...n).map(film).joined(separator: ","))]}"#)
        }
        let (l, _) = made(http)
        var c = LetterboxdChoice(["letterboxd": ["enabled": true, "mode": "public", "username": "kay", "selectedCatalogs": ["letterboxd-top250", "letterboxd-popular", "letterboxd-diary", "letterboxd-watchlist", "letterboxd-list-9"]]])
        c.lists = [.init(id: "9", name: "Best", owner: "ann", films: nil)]
        // Popular has too few films; the diary needs signing in.
        let rows = await l.rows("me", c)
        #expect(rows.map(\.name) == ["kay's Watchlist", "Top 250", "Best · ann"])
        #expect(rows.map(\.id) == ["letterboxd-letterboxd-watchlist", "letterboxd-letterboxd-top250", "letterboxd-letterboxd-list-9"])
        #expect(rows[0].items[0].releaseInfo == "2001")
        c.hidden = ["letterboxd-watchlist"]
        #expect(await l.rows("me", c).count == 2)
        c.enabled = false
        #expect(await l.rows("me", c).isEmpty)
    }

    @Test func aFilmsStandingIsReadFromTheBridge() {
        let f = Letterboxd.film(JSON.parse(#"[{"name":"Letterboxd","externalUrl":"https://letterboxd.com/film/heat/","description":"★ 4.27 / 5 (1.2M ratings)\n✓ Watched · ♥ Liked\nYour rating: ★★★★½ 4.5"},{"name":"Rate","externalUrl":"https://api.stremboxd.com/action/rate/x"},{"name":"W","externalUrl":"https://api.stremboxd.com/action/watchlist/x"}]"#).array!)
        #expect(f.rating == 4.27 && f.ratings == 1_200_000 && f.mine == 4.5 && f.watched && f.liked && !f.inWatchlist)
        #expect(f.page == "https://letterboxd.com/film/heat/" && f.rate != nil && f.save != nil && f.like == nil)
    }

    @Test func marksAndRatingsGoToTheBridgeAlone() async {
        let http = StubHTTP { r in HTTPResponse(r.url.contains("/liked/") ? 500 : 200, "<p>ok</p>") }
        let (l, _) = made(http)
        var f = LetterboxdFilm()
        f.watch = "https://api.stremboxd.com/action/u1/watched/9?tok=a%2Bb&imdb=tt1&set=true"
        f.like = "https://api.stremboxd.com/action/u1/liked/9?tok=a"
        f.save = "https://elsewhere.test/action/u1/watchlist/9?tok=a"
        f.rate = "https://api.stremboxd.com/action/u1/rate/9?tok=a&imdb=tt1&more=1"
        #expect(await l.set(.watched, false, of: f))
        #expect(http.sent.last?.url == "https://api.stremboxd.com/action/u1/watched/9?tok=a%2Bb&imdb=tt1&set=false")
        #expect(await !l.set(.liked, true, of: f))
        #expect(await !l.set(.watchlist, true, of: f))
        #expect(http.sent.count == 2)
        #expect(await l.rate(3.5, f))
        #expect(http.sent.last?.url == "https://api.stremboxd.com/action/u1/rate/9/submit?tok=a&imdb=tt1&rating=3.5")
        #expect(await l.rate(nil, f))
        #expect(http.sent.last?.url.hasSuffix("&rating=remove") == true)
        f.rate = "https://api.stremboxd.com/action/rate/x"
        #expect(await !l.rate(1, f))
    }

    private static let review = """
    <article class="production-viewing -viewing"><a class="avatar -a40" href="/ann/"><img src="https://a.test/ann.jpg" alt="Ann"></a>
    <strong class="displayname">Ann &amp; Co</strong><span class="rating inline-rating"><svg class="glyph" aria-label="★★★½"></svg></span><time datetime="2026-01-02">2 Jan</time>
    <div class="body-text js-review-body" lang="en" data-full-text-url="/s/full-text/viewing:1/"><p>One<br>two&#8217;s</p><div>in</div><p>Three…</p></div></article>
    """

    @Test func reviewsAreReadFromThePage() async throws {
        let http = StubHTTP { r in
            if r.url.contains("/imdb/") { return HTTPResponse(200, "<a href=\"https://letterboxd.com/film/heat/\">x</a>" + Self.review) }
            if r.url.contains("full-text") { return HTTPResponse(200, "<p>One</p><p>Whole</p>") }
            return r.url.contains("by/added") ? HTTPResponse(403, "") : r.url.contains("page/") ? HTTPResponse(200, "<p>none</p>") : HTTPResponse(200, Self.review)
        }
        let (l, _) = made(http)
        let all = await l.reviews(imdb: "tt1", .popular), one = try #require(all.list.first)
        #expect(all.list.count == 1 && !all.partial && !all.unsorted)
        #expect(one.author == "Ann & Co" && one.authorPage == "https://letterboxd.com/ann/" && one.avatar == "https://a.test/ann.jpg")
        #expect(one.score == 3.5 && one.language == "en" && one.date == 1_767_312_000_000)
        // It was cut short, and the rest fetched.
        #expect(one.text == "One\n\nWhole")
        // Refused in the order asked for: the film's own page, which has no dates.
        #expect(await l.reviews(imdb: "tt1", .newest).unsorted)
        #expect(Markup.text("<p>a &lt;b&gt;</p>\n<p>c&nbsp;d</p>") == "a <b>\n\nc\u{a0}d")
    }
}
