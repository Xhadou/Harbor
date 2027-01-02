import Foundation
import Testing
@testable import HarborKit

struct LetterboxdTests {
    private let store = MemoryStore(), secrets = MemoryStore(), clock = TestClock()
    private func made(_ http: StubHTTP) -> (Letterboxd, Trackers) {
        let t = Trackers(store: store, secrets: secrets, version: "t", primary: { "me" }, http: http, now: clock.read)
        return (Letterboxd(trackers: t, http: http), t)
    }

    @Test func theChoiceKeepsWhatItDoesntKnow() throws {
        var c = LetterboxdChoice(JSON.parse(#"{"letterboxd":{"enabled":true,"mode":"full","username":" kay ","selectedCatalogs":["letterboxd-watchlist"],"later":5}}"#).object)
        #expect(c.enabled && c.username == "kay")
        c.username = "ann"
        #expect(c.stored == ["enabled": true, "mode": "full", "username": "ann", "selectedCatalogs": ["letterboxd-watchlist"], "later": 5])
        let none = LetterboxdChoice(nil)
        #expect(!none.enabled && none.username.isEmpty)
    }

    @Test func theOldSignInIsReadOnceAndForgotten() async throws {
        let http = StubHTTP { _ in HTTPResponse(500, "") }, (l, t) = made(http)
        #expect(await l.old("me") == nil)
        await t.keep("me", Letterboxd.key, #"{"userToken":"tok","userId":"u1","username":"kay","loginAt":1}"#)
        // Another profile that used this one's has none of its own to lose.
        #expect(await l.old("other") == nil)
        #expect(await l.old("me") == "kay")
        await l.forgetOld("me")
        #expect(await l.old("me") == nil)
        // Said to the account as taken out, so that another device's copy doesn't bring it back.
        let left = try #require(await t.entries("me")[Letterboxd.key])
        #expect(left.v == nil && left.t == clock.now)
        // One that can't be read is there all the same, without a name.
        await t.keep("me", Letterboxd.key, "?")
        #expect(await l.old("me") == "")
        #expect(http.sent.isEmpty)
    }

    @Test func theWatchlistIsTheCatalogueNamedSo() {
        func list(_ id: String, browsable: Bool = true) -> Catalog { Catalog(type: "movie", id: id, name: "", genres: [], browsable: browsable) }
        func addon(_ lists: [Catalog], id: String = Letterboxd.addon) -> Addon { Addon(base: "https://a.test", name: "A", resources: [], catalogs: lists, id: id) }
        #expect(Letterboxd.watchlist(of: addon([list("letterboxd-popular"), list("letterboxd-watchlist")]))?.id == "letterboxd-watchlist")
        #expect(Letterboxd.watchlist(of: addon([list("letterboxd-popular")])) == nil)
        // One that only answers a search can't be shown whole.
        #expect(Letterboxd.watchlist(of: addon([list("watchlist-search", browsable: false)])) == nil)
    }

    /// Their developer's rule: an address from stremboxd.com may be installed, and nothing else of theirs is asked.
    @Test func noSourceNamesTheirServer() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var read = 0
        for dir in ["macos/Harbor/Sources", "ios/Sources"] {
            for case let f as URL in FileManager.default.enumerator(at: root.appending(path: dir), includingPropertiesForKeys: nil) ?? .init() where f.pathExtension == "swift" {
                // The phone's links to the Mac's files lead to ones already read.
                guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
                read += 1
                #expect(!text.contains("api.stremboxd.com"), "\(f.lastPathComponent)")
            }
        }
        #expect(read > 300)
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
