import Foundation
import Testing
@testable import HarborKit

struct TitleCommentsTests {
    private let film = TrackedIds(imdb: "tt1", tmdb: 5, isMovie: true, isAnime: false)
    private let show = TrackedIds(imdb: "tt2", tmdb: 6, isMovie: false, isAnime: false)
    private static func text(_ r: HTTPRequest?) -> String { String(decoding: r?.body ?? Data(), as: UTF8.self) }
    private static let one = #"{"id":9,"comment":"Good [spoiler]he wakes up[/spoiler] film","spoiler":false,"replies":2,"likes":4,"created_at":"2024-01-01T00:00:00.000Z","user_stats":{"rating":7},"user":{"username":"u","name":" ","ids":{"slug":"u"}}}"#

    @Test func traktsCommentsAreReadWithoutASignIn() async throws {
        let (l, _, http) = await TrackerListsTests().lists([]) { _ in (200, "[\(Self.one),{\"id\":10}]") }
        let c = try #require(l.traktComments(film))
        let got = try await c.list(.newest, page: 2)
        #expect(http.sent.last?.url == "https://api.trakt.tv/movies/tt1/comments/newest?extended=images&page=2&limit=20")
        #expect(http.sent.last?.headers["Authorization"] == nil && http.sent.last?.headers["trakt-api-key"] != nil)
        #expect(got.count == 1 && got[0].name == "u" && got[0].stars == 7 && got[0].likes == 4 && got[0].replies == 2 && !got[0].mine)
        #expect(got[0].at == 1_704_067_200_000 && got[0].picture == "https://walter.trakt.tv/users/u/avatars/medium")
        #expect(got[0].text.hidesSome && got[0].text.runs.map(\.spoiler) == [false, true, false])
    }

    @Test func onesOwnAreKnownAndSentAsTheProfile() async throws {
        let (l, _, http) = await TrackerListsTests().lists([.trakt]) { _ in (201, Self.one) }
        let c = try await #require(l.traktComments(film)).write("Good film, seen it twice", spoiler: true)
        #expect(c.mine && http.sent.last?.headers["Authorization"] == "Bearer old" && http.sent.last?.method == "POST")
        let sent = JSON.parse(Self.text(http.sent.last))
        #expect(sent["comment"]?.string == "Good film, seen it twice" && sent["spoiler"]?.bool == true && sent["movie"]?["ids"]?["imdb"]?.string == "tt1")
    }

    @Test func aRefusalSaysWhy() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.trakt]) { _ in (422, #"{"errors":{"comment":["comment - must be at least 5 words"]}}"#) }
        await #expect(throws: CommentFailure(said: "must be at least 5 words")) { try await #require(l.traktComments(film)).write("Good", spoiler: false) }
        #expect(TraktComments.reason(HTTPResponse(500, "<html>")) == nil)
    }

    /// With the show's numbers a rating for an episode would land on the show.
    @Test func anEpisodeGoesByItsOwnNumber() async throws {
        let (l, _, http) = await TrackerListsTests().lists([.trakt]) { r in r.url.hasSuffix("/episodes/3") ? (200, #"{"season":1,"number":3,"ids":{"trakt":777}}"#) : (201, "{}") }
        try await #require(l.traktComments(show, episode: SeasonEpisode(season: 1, episode: 3))).rate(8)
        #expect(http.sent.map(\.url) == ["https://api.trakt.tv/shows/tt2/seasons/1/episodes/3", "https://api.trakt.tv/sync/ratings"])
        #expect(JSON.parse(Self.text(http.sent.last))["episodes"]?[0]?["ids"]?["trakt"]?.looseInt == 777)
    }

    @Test func theRatingIsTheTitlesOwn() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.trakt]) { _ in (200, #"[{"rating":3,"movie":{"ids":{"imdb":"tt8","tmdb":55}}},{"rating":9,"movie":{"ids":{"imdb":"tt1","tmdb":5}}}]"#) }
        #expect(try await #require(l.traktComments(film)).rating() == 9)
        #expect(try await #require(l.traktComments(TrackedIds(imdb: "tt7", isMovie: true, isAnime: false))).rating() == nil)
    }

    @Test func anAnimeHasAniListsThreadsInstead() async throws {
        let anime = TrackedIds(imdb: "tt9", aniList: 20958, isMovie: false, isAnime: true)
        let (l, _, http) = await TrackerListsTests().lists([.aniList]) { r in
            Self.text(r).contains("threads(")
                ? (200, #"{"data":{"Page":{"threads":[{"id":1,"title":"T","bodyHtml":"<p>Hi</p>","replyCount":3,"viewCount":8,"isLocked":true,"isSticky":false,"createdAt":10,"siteUrl":"https://anilist.co/x","user":{"id":2,"name":"n"}},{"id":2}],"pageInfo":{"hasNextPage":true}}}}"#)
                : (200, #"{"data":{"Page":{"threadComments":[{"id":4,"commentHtml":"<p>A</p>","likeCount":1,"isLiked":true,"createdAt":11,"user":{"id":7,"name":"me"}}]}}}"#)
        }
        #expect(l.traktComments(anime) == nil && l.aniListThreads(film) == nil)
        let t = try #require(l.aniListThreads(anime))
        let got = try await t.list(page: 1)
        #expect(got.more && got.threads.count == 1 && got.threads[0].locked && got.threads[0].at == 10_000 && got.threads[0].text?.plain == "Hi")
        #expect(JSON.parse(Self.text(http.sent.last))["variables"]?["media"]?.looseInt == 20958)
        let c = try await t.comments(in: 1)
        #expect(c.count == 1 && c[0].liked && c[0].mine)
    }

    /// GraphQL refuses with a 200.
    @Test func aniListsRefusalSaysWhy() async throws {
        let (l, _, _) = await TrackerListsTests().lists([.aniList]) { _ in (200, #"{"data":{"SaveThreadComment":null},"errors":[{"message":"validation","validation":{"comment":["Too short."]}}]}"#) }
        let t = try #require(l.aniListThreads(TrackedIds(aniList: 1, isMovie: false, isAnime: true)))
        await #expect(throws: CommentFailure(said: "Too short.")) { try await t.write("a", in: 1) }
    }

    // MARK: What strangers wrote

    @Test func onlyWordsEmphasisAndWebLinksAreTakenFromHTML() {
        let t = CommentText(html: #"<p>One <b>bold</b> &amp; <em>slanted</em></p><script>alert("x")</script><p><a href="https://example.org/a?b=1&amp;c=2">there</a> <a href="javascript:alert(1)">no</a> <a href='file:///etc/passwd'>nor this</a></p><blockquote>said</blockquote>"#)
        #expect(t.plain == "One bold & slanted\n\nthere no nor this\n\nsaid")
        #expect(t.runs.filter { $0.link != nil }.map(\.link) == ["https://example.org/a?b=1&c=2"])
        #expect(t.runs.first { $0.text == "bold" }?.bold == true && t.runs.first { $0.text == "slanted" }?.italic == true && t.runs.last?.quoted == true)
    }

    @Test func aHiddenPassageStaysHiddenToItsEnd() {
        let t = CommentText(html: "I think <span class='markdown_spoiler'><span>she <i>knew</i></span></span>, no?")
        #expect(t.hidesSome && t.runs.filter(\.spoiler).map(\.text).joined() == "she knew" && t.runs.last?.text == ", no?")
    }

    @Test(arguments: ["", "<", "<p", "a < b", "</b></b>", "<b><i>x</b></i>", "&#0;&#xFFFFFFFF;&#99999999;&nope;", "<img src='data:image/png;base64,x'>"])
    func brokenHTMLIsHarmless(_ html: String) { #expect(CommentText(html: html).runs.allSatisfy { $0.link == nil }) }

    // MARK: Translation

    @Test func textsAreCutAsTheCurrentAppCutsThem() throws {
        for c in try fixture("translation-pieces").array! {
            let text = c["text"]!.string!, got = ReviewTranslation.pieces(text, budget: c["budget"]!.looseInt!)
            #expect(got == c["chunks"]!.array!.map { .init(text: $0["text"]!.string!, glue: $0["glue"]!.string!) })
            #expect(got.map { $0.glue + $0.text }.joined() == text)
        }
    }

    @Test func eachTextIsAskedForOnceAndMissesStayEmpty() async {
        let http = StubHTTP { r in r.url.contains("q=bad") ? HTTPResponse(403, "") : HTTPResponse(200, #"[["hallo","en"]]"#) }
        let t = ReviewTranslation(http: http)
        #expect(await t.translate(["hello", "bad", "hello", " "], to: "de") == ["hallo", nil, "hallo", nil])
        #expect(await t.translate(["hello"], to: "de") == ["hallo"])
        #expect(http.sent.count == 2)
        _ = await t.translate(["hello"], to: "zh")
        #expect(http.sent.last?.url.contains("tl=zh-CN") == true)
    }

    @Test func whatAModelLeavesOutTheTranslatorDoes() async {
        let http = StubHTTP { _ in HTTPResponse(200, #"[["von Google","en"]]"#) }
        let got = await ReviewTranslation(http: http).translate(["a", "b"], to: "de") { texts, how in how.contains("German") ? ["vom Modell", nil] : texts.map { _ in nil } }
        #expect(got == ["vom Modell", "von Google"] && http.sent.count == 1)
    }
}
