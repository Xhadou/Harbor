import Foundation
import Testing
@testable import HarborKit

@Suite struct AccountNoticesTests {
    private static let poll = """
    {"notifications":[{"id":"1","type":"friend-request","title":"x","createdAt":3},{"id":"2","type":"friend-accepted","title":"Ann is your friend","createdAt":"2026-12-20T10:00:00.000Z","read":true},
      {"id":"3","type":"collection-share","title":"Ben sent a collection","entityId":"s1","createdAt":"2026-12-21T10:00:00Z"},{"id":"4","type":"new-kind","title":"Hello","body":"There"},{"type":"no id"}],
     "pending":[{"edgeId":"e/1","from":{"handle":"cat","alias":"","avatarUrl":"https://p/c.png"},"slogan":"hi"},{"edgeId":"e2"}]}
    """
    private static let sent = #"{"id":"s1","from":{"handle":"ben"},"collection":{"id":"c9","name":"Heists","description":"Good ones","numbered":true,"items":[{"id":"tt1","type":"movie","name":"Heat"}]}}"#

    private func account(_ http: StubHTTP) -> HarborAccount { HarborAccount(store: MemoryStore(), secrets: MemoryStore(["harborToken": "t"]), http: http, api: "https://h.test") }

    @Test func theInboxListsRequestsApartAndTheNewestFirst() async throws {
        let http = StubHTTP { _ in HTTPResponse(200, Self.poll) }
        let box = try await account(http).inbox(inUse: true)
        #expect(http.sent.map(\.url) == ["https://h.test/social/me/poll?active=1"])
        #expect(box.notices.map(\.id) == ["s:3", "s:2", "s:4"] && box.notices[0].target == "s1" && box.notices[2].text == "Hello\nThere")
        #expect(box.requests.map(\.alias) == ["@cat"])
        #expect(box.count([]) == 3 && box.count(["s:3", "s:4"]) == 1 && box.shown(["s:3"]).map(\.id) == ["s:2", "s:4"])
    }

    @Test func aRequestIsAnsweredAtItsOwnAddress() async throws {
        let http = StubHTTP { r in HTTPResponse(200, r.method == "GET" ? Self.poll : "{}") }
        let a = account(http)
        let request = try #require(try await a.inbox(inUse: false).requests.first)
        try await a.answer(request, accept: false)
        #expect(http.sent.last?.url == "https://h.test/social/friends/e%2F1/decline" && http.sent.last?.method == "POST")
    }

    @Test func aSentCollectionIsKeptOnce() async throws {
        let shared = try await account(StubHTTP { _ in HTTPResponse(200, Self.sent) }).share("s1")
        let mine = MyCollections(MemoryStore(), profile: "p", now: { 5 }, newId: { "new" })
        #expect(mine.keep(shared) == .saved && mine.keep(shared) == .already)
        #expect(mine.all.count == 1 && mine.all[0].id == "new" && mine.all[0].numbered && mine.all[0].items.map(\.id) == ["tt1"])
    }

    @Test func anAnnouncementNeedsToBeOn() async {
        func fetch(_ text: String, _ status: Int = 200) async -> Announcement? { await Announcement.fetch(StubHTTP { _ in HTTPResponse(status, text) }, api: "https://h.test") }
        #expect(await fetch(#"{"id":"a","title":"T","active":false}"#) == nil)
        #expect(await fetch("<html>", 404) == nil)
        let n = await fetch(#"{"id":"a","title":"T","active":true,"global":true,"body":[{"heading":"New","items":["one",2,"two"]}]}"#)
        #expect(n?.everywhere == true && n?.sections == [.init(heading: "New", items: ["one", "two"])])
    }

    @Test func setupAndTipsAreEachShownOnce() {
        let s = MemoryStore([Tips.key: #"{"other":1}"#]), tips = Tips(s)
        #expect(!tips.setUp && !tips.told(.tmdb))
        tips.finishSetup(); tips.tell(.tmdb)
        #expect(tips.setUp && tips.told(.tmdb) && !tips.told(.playMode))
        tips.resetTips()
        #expect(tips.setUp && !tips.told(.tmdb) && s.string(Tips.key)?.contains(#""other":1"#) == true)
        #expect(SetupStep.allCases == [.language, .source, .done] && SetupStep.source.forward(sources: 0) == .skip && SetupStep.source.forward(sources: 1) == .go && SetupStep.done.forward(sources: 0) == .finish)
    }
}
