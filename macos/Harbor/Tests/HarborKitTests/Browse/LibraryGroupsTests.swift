import Foundation
import Synchronization
import Testing
@testable import HarborKit

struct LibraryGroupsTests {
    @Test func addressesOfTheTwoSites() {
        #expect(GroupAddress("https://mdblist.com/lists/ann/top-watched")?.url == "https://mdblist.com/lists/ann/top-watched")
        #expect(GroupAddress(" https://www.mdblist.com/lists/2194/ ")?.path == "lists/2194")
        #expect(GroupAddress("https://app.trakt.tv/users/ann/lists/best?sort=rank")?.url == "https://trakt.tv/users/ann/lists/best")
        #expect(GroupAddress("https://trakt.tv/lists/123")?.site == .trakt)
        for bad in ["http://mdblist.com/lists/a/b", "https://mdblist.com/lists/a", "https://mdblist.com/lists/a/../b", "https://trakt.tv/users/ann", "https://me:pw@trakt.tv/lists/1",
                    "https://example.com/lists/1", "https://mdblist.com:8443/lists/1", "mdblist.com/lists/1", "https://mdblist.com/lists/a%2Fb/c"] { #expect(GroupAddress(bad) == nil, "\(bad)") }
    }

    @Test func whatIsNotKnownOfAGroupStays() throws {
        let settings: JSON.Object = ["libraryGroups": [
            ["id": "g1", "name": "  Evening ", "image": "https://example.com/a.jpg", "pinnedToHome": true, "homeSectionId": "s1", "colour": "red",
             "lists": [["id": "l1", "name": "Best", "url": "https://mdblist.com/lists/ann/best"], ["id": "l2", "name": "Bad", "url": "https://example.com"]]],
            ["id": "g1", "name": "Twice", "lists": []],
            ["id": "g2", "name": "Plain", "image": "http://example.com/a.jpg", "lists": []],
        ], "libraryGroupSections": [["id": "s1", "name": "Late"]]]
        var g = ListGroup.all(settings)
        #expect(g.map(\.name) == ["Evening", "Plain"])
        #expect(g[0].lists.map(\.id) == ["l1"] && g[1].image == nil)
        g[0].name = "Night"; g[0].image = nil
        let o = try #require(g[0].stored.object)
        #expect(o["colour"] == "red" && o["name"] == "Night" && o["image"] == nil && o["pinnedToHome"] == true)
    }

    @Test func rowsOnHome() {
        let settings: JSON.Object = ["libraryGroups": [
            ["id": "a", "name": "A", "lists": [], "pinnedToHome": true], ["id": "b", "name": "B", "lists": [], "pinnedToHome": true, "homeSectionId": "s"],
            ["id": "c", "name": "C", "lists": [], "pinnedToHome": true, "homeSectionId": "gone"], ["id": "d", "name": "D", "lists": []],
        ], "libraryGroupSections": [["id": "s", "name": "Late"], ["id": "empty", "name": "None"]]]
        let rows = groupRows(settings)
        #expect(rows.map(\.key) == ["library-groups", "library-groups:s"] && rows.map(\.name) == [nil, "Late"])
        #expect(rows.map { $0.groups.map(\.id) } == [["a", "c"], ["b"]])
    }

    @Test func pictures() {
        #expect(ListGroup.fits(image: "data:image/png;base64,AAAA") && ListGroup.fits(image: "https://a.b/c.png"))
        #expect(!ListGroup.fits(image: "data:image/svg+xml;base64,AAAA") && !ListGroup.fits(image: "data:image/png;base64,<x>") && !ListGroup.fits(image: "https://u:p@a.b/c"))
        #expect(!ListGroup.fits(image: "data:image/png;base64," + String(repeating: "A", count: 500_000)))
    }

    private struct Site: HTTPClient {
        let answer: @Sendable (HTTPRequest) -> HTTPResponse
        func send(_ r: HTTPRequest) async throws -> HTTPResponse { answer(r) }
    }

    private func lists(key: String? = "k", _ answer: @escaping @Sendable (HTTPRequest) -> HTTPResponse) -> GroupLists {
        let http = Site(answer: answer), store = MemoryStore()
        return GroupLists(http: http, trackers: Trackers(store: store, secrets: MemoryStore(), version: "t", http: http), profile: "p", mdblistKey: key)
    }

    @Test func mdblistPages() async throws {
        let asked = Asked()
        let l = lists { r in
            asked.add(r.url)
            return HTTPResponse(200, r.url.contains("cursor=n2")
                ? #"{"items":[{"id":7,"mediatype":"show","title":"C","rank":3}],"pagination":{}}"#
                : #"{"movies":[{"id":1,"rank":2,"title":"B","ids":{"imdb":"tt0000002"},"release_year":2001}],"shows":[{"id":2,"rank":1,"title":"A","imdb_id":"tt0000001"}],"pagination":{"next_cursor":"n2"}}"#)
        }
        let a = try #require(GroupAddress("https://mdblist.com/lists/ann/best"))
        let first = try await l.page(a)
        #expect(first.titles.map(\.id) == ["tt0000001", "tt0000002"] && first.titles.map(\.type) == ["series", "movie"] && first.next == "n2")
        let second = try await l.page(a, from: "n2")
        #expect(second.titles.map(\.id) == ["tmdb:tv:7"] && second.next == nil)
        _ = try await l.page(a)
        #expect(asked.all.count == 2)
        _ = try await l.page(a, anew: true)
        #expect(asked.all.count == 3)
    }

    @Test func whatWentWrong() async throws {
        let a = try #require(GroupAddress("https://mdblist.com/lists/ann/best")), t = try #require(GroupAddress("https://trakt.tv/users/ann/lists/best"))
        await #expect(throws: GroupFailure(words: "Add an MDBList API key in Settings to read this list.")) { try await lists(key: " ") { _ in HTTPResponse(500, "") }.page(a) }
        await #expect(throws: GroupFailure(words: "MDBList list not found.")) { try await lists { _ in HTTPResponse(404, "") }.page(a) }
        await #expect(throws: GroupFailure(words: "Trakt list not found or private. Connect the owning Trakt account in Settings.")) { try await lists { _ in HTTPResponse(404, "") }.page(t) }
    }

    @Test func traktWithoutASignIn() async throws {
        let l = lists { r in
            #expect(r.url.hasSuffix("/users/ann/lists/best/items?page=1&limit=100") && r.headers["Authorization"] == nil && r.headers["trakt-api-key"] != nil)
            return HTTPResponse(200, #"[{"type":"movie","listed_at":"2026-01-01T00:00:00Z","movie":{"title":"M","year":2020,"ids":{"imdb":"tt0000003","tmdb":3}}},{"type":"person","person":{"name":"x"}}]"#)
        }
        let p = try await l.page(#require(GroupAddress("https://trakt.tv/users/ann/lists/best")))
        #expect(p.titles.map(\.id) == ["tt0000003"] && p.next == nil)
    }
}

private final class Asked: Sendable {
    private let list = Mutex<[String]>([])
    func add(_ s: String) { list.withLock { $0.append(s) } }
    var all: [String] { list.withLock { $0 } }
}
