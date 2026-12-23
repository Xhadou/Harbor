import Foundation
import Testing
@testable import HarborKit

private func signedIn(_ answer: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) -> (Social, StubHTTP) {
    let http = StubHTTP(answer), secrets = MemoryStore()
    secrets.set("t1", for: "harborToken")
    return (Social(HarborAccount(store: MemoryStore(), secrets: secrets, http: http, api: "https://harbor.test")), http)
}

@Suite struct SocialTests {
    @Test func aPageIsReadAsTheServiceAnswers() throws {
        let p = try #require(SocialProfile(JSON(parsing: """
        {"handle":"ann","alias":"Ann","avatarUrl":"https://h.test/a.png","slogan":"hi","location":"DE","online":true,"presence":"dnd","watching":{"kind":"watching","title":"Heat","metaId":"tt0113277","metaType":"movie","positionSec":60,"positionAt":1000,"durationSec":600},
         "counts":{"watched":9,"moviesWatched":4,"episodesWatched":30,"minutesWatched":125,"friends":2,"badges":0},"isOwner":false,"friendStatus":"incoming","friendEdgeId":"e1","private":false,"friendsVisibility":"only_me","activityPublic":false,"friendsPublic":false,
         "statLayout":{"hidden":["movies","badges"]},"cardLayout":{"order":["activity","badges","about"],"hidden":["about"]}}
        """)))
        #expect(p.presence == .dnd && p.friend == .incoming && p.edge == "e1" && p.showsFriends == .onlyMe && !p.activityPublic)
        #expect(p.counts == WatchedCounts(watched: 9, movies: 4, episodes: 30, minutes: 125) && p.friendCount == 2)
        #expect(p.stats.shown == [.watchTime, .episodes, .friends] && p.cards.all == [.activity, .about] && !p.cards.shows(.about))
        // What another version put there goes back with the next change.
        var s = p.stats, c = p.cards
        s.set(.movies, true)
        c.move(.about, by: -1)
        #expect(s.stored == ["hidden": ["badges"]])
        #expect(c.all == [.about, .activity] && c.stored["order"].array?.contains("badges") == true)
        #expect(p.watching?.place(now: 31_000) == 90)
        #expect(p.watching?.place(now: 9_000_000) == 600)
        #expect(SocialProfile(["alias": "x"]) == nil)
    }

    @Test func callsGoOutWithTheAccountsSignIn() async throws {
        let (s, http) = signedIn { r in r.url.hasSuffix("/friends") ? HTTPResponse(200, #"{"friends":[{"handle":"bo","alias":"Bo","status":"away","mutual":true},{"alias":"no name"}]}"#) : HTTPResponse(200, "{}") }
        let f = try await s.friends()
        #expect(f.map(\.handle) == ["bo"] && f[0].presence == .away && f[0].mutual)
        try await s.ask(" Bo ")
        try await s.report("bo", .spam, String(repeating: "x", count: 900))
        #expect(http.sent.allSatisfy { $0.headers["Authorization"]?.hasPrefix("Bearer ") == true && $0.url.contains("/themes/api/social/") })
        #expect(http.sent[1].body.flatMap { try? JSON(parsing: $0) } == ["handle": "bo"])
        #expect(http.sent[2].body.flatMap { try? JSON(parsing: $0) }?["details"].text?.count == 500)
        #expect(try await s.search("a").isEmpty && http.sent.count == 3)
    }

    @Test func refusalsAreToldApart() {
        func failure(_ status: Int, _ body: String) -> SocialFailure? { do { _ = try Social.read(HTTPResponse(status, body)); return nil } catch { return error as? SocialFailure } }
        #expect(failure(403, #"{"error":"not_friends"}"#) == .notFriends)
        #expect(failure(422, #"{"error":"blocked_text"}"#) == .blocked)
        #expect(failure(404, "") == .missing)
        #expect(failure(429, "") == .tooMany(60_000))
        #expect(failure(500, "") == .refused(500))
        #expect(failure(200, "{}") == nil)
    }

    @Test func noticesLeaveRequestsToTheirOwnList() throws {
        let n = SocialNews(try JSON(parsing: """
        {"notifications":[{"id":1,"type":"friend-request","title":"x","createdAt":5},{"id":2,"type":"collection-share","title":"Bo sent you Noir","entityId":"s9","createdAt":7,"read":true},{"id":3,"type":"other","title":"Hello","createdAt":9}],
         "pending":[{"edgeId":"e","from":{"handle":"bo","alias":"Bo"},"slogan":"hey"}]}
        """))
        #expect(n.notes.map(\.id) == ["s:3", "s:2"] && n.requests.map(\.id) == ["e"])
        #expect(n.notes[1].target == "s9" && n.notes[1].body == "Bo sent you Noir" && n.notes[1].read)
        #expect(n.notes[0].words == "Hello")
    }

    @Test func aSentCollectionIsKeptOnce() throws {
        let sent = try #require(SentCollection(JSON(parsing: #"{"id":"s9","from":{"handle":"bo"},"collection":{"id":"c1","name":"Noir","numbered":true,"items":[{"id":"tt1","type":"movie","name":"A"}]}}"#)))
        let store = MemoryStore(), mine = MyCollections(store, now: { 5 }, newId: { "n1" })
        #expect(try mine.keep(sent.collection, from: sent.handle) == .added)
        #expect(try mine.keep(sent.collection, from: sent.handle) == .alreadyThere)
        #expect(mine.all.count == 1 && mine.all[0].id == "n1" && mine.all[0].numbered && mine.all[0].items.map(\.id) == ["tt1"])
        let o = try JSON(parsing: try #require(store.string("harbor.collections.v1"))).array?.first
        #expect(o?["sourceHandle"].text == "bo" && o?["sourceId"].text == "c1")
        #expect(SentCollection(["id": "x", "from": ["handle": "bo"], "collection": ["id": "c", "name": " "]]) == nil)
    }

    @Test func countsNeverFallBelowWhatWasTold() {
        #expect(WatchedCounts(watched: 3, movies: 1, episodes: 9, minutes: 10).atLeast(WatchedCounts(watched: 5, movies: 0, episodes: 2, minutes: 90)) == WatchedCounts(watched: 5, movies: 1, episodes: 9, minutes: 90))
        var film = LibItem(id: "tt1"), show = LibItem(id: "tt2")
        film.type = "movie"; film.state = LibState(json: ["timesWatched": 1, "overallTimeWatched": 7_200_000])
        show.type = "series"; show.state = LibState(json: ["timeOffset": 600_000])
        let c = WatchedCounts.of(library: [film, show], marks: WatchedMarks(episodes: ["tt2|1|1", "tt2|1|2"], unwatched: [], movies: ["tt3"]), places: [show])
        #expect(c == WatchedCounts(watched: 3, movies: 2, episodes: 2, minutes: 130))
    }

    @Test func watchingIsToldWhenItChangesAndNowAndThen() {
        var g = WatchingGate(), w = NowWatching()
        w.title = "Heat"
        func tells(_ w: NowWatching?, _ now: Int) -> Bool { g.check(w, now: now) }
        #expect(!tells(nil, 0))
        #expect(tells(w, 1))
        w.position = 10
        #expect(!tells(w, 2))
        #expect(tells(w, 5 * 60_000 + 1))
        w.paused = true
        #expect(tells(w, 5 * 60_000 + 2) && !tells(w, 20 * 60_000))
        g.failed(retryAfter: 1000, now: 20 * 60_000)
        #expect(!tells(nil, 20 * 60_000 + 500) && g.wait(now: 20 * 60_000) == 1000)
        #expect(tells(nil, 20 * 60_000 + 1000) && !tells(nil, 20 * 60_000 + 1001))
    }

    @Test func markedTextShowsWordsAndSafeLinksOnly() {
        let t = MarkedText("[b]Hi[/b] [url=javascript:alert(1)]x[/url] [url=https://a.test]site[/url]\n[img]https://a.test/p.png[/img] [i]open")
        #expect(t.runs.first { $0.text == "Hi" }?.bold == true)
        #expect(t.runs.compactMap(\.link).allSatisfy { $0.hasPrefix("https://a.test") } && t.runs.contains { $0.text == "site" && $0.link == "https://a.test" })
        #expect(t.runs.last?.italic == true)
        #expect(MarkedText("[quote] [/quote]").isEmpty)
    }

    @Test func timeIsShownInThreeUnits() {
        #expect(watchTime(60 * 24 * 31 + 125).map(\.value) == [1, 1, 2])
        #expect(watchTime(60 * 24 * 400).map(\.unit) == ["Y", "M", "D"])
        #expect(Countries.flag("DE") == "🇩🇪" && Countries.flag("Berlin") == nil && Countries.name("Berlin") == "Berlin")
    }
}
