import Foundation
import Testing
@testable import HarborKit

@Suite struct AnimePartsTests {
    /// Three entries; the last says nothing of what is before it, which only Kitsu knows.
    private static func http(_ broken: Bool = false) -> StubHTTP {
        StubHTTP { r in
            func page(_ n: Int, _ name: String, _ links: [(String, Int)]) -> HTTPResponse {
                let l = links.map { #"{"name":"\#($0.0): x","category":"Franchise","url":"stremio:///detail/series/kitsu%3A\#($0.1)"}"# }.joined(separator: ",")
                return HTTPResponse(200, #"{"meta":{"id":"kitsu:\#(n)","type":"series","name":"\#(name)","links":[{"name":"Action","category":"Genres","url":"x"},\#(l.isEmpty ? #"{"name":"Sequels","category":"Franchise","url":"/detail/series/no"}"# : l)],"videos":[{"id":"kitsu:\#(n):1","season":1,"episode":1}]}}"#)
            }
            if r.url.contains("media-relationships") {
                let to = r.url.contains("/anime/3/") ? 2 : r.url.contains("/anime/2/") ? 1 : 0
                guard to > 0 else { return HTTPResponse(200, #"{"data":[]}"#) }
                return HTTPResponse(200, #"{"data":[{"attributes":{"role":"prequel"},"relationships":{"destination":{"data":{"id":"\#(to)"}}}}],"included":[{"type":"anime","id":"\#(to)","attributes":{"subtype":"TV","startDate":"2013-01-01"}}]}"#)
            }
            if r.url.hasSuffix("/series/kitsu:1.json") { return page(1, "One", [("Sequel", 2)]) }
            if r.url.hasSuffix("/series/kitsu:2.json") { return page(2, "Two", [("Prequel", 1), ("Sequel", 3)]) }
            if r.url.hasSuffix("/series/kitsu:3.json") { return broken ? HTTPResponse(500, "") : page(3, "Three", []) }
            return HTTPResponse(404, "")
        }
    }

    @Test func standsAmongItsNeighbours() async {
        let two = await AnimeParts(http: Self.http()).chain(of: "kitsu:2", Meta(id: "kitsu:2", type: "series", name: "Mine"))
        #expect(two.map(\.id) == ["kitsu:1", "kitsu:2", "kitsu:3"])
        #expect(two.map(\.meta.name) == ["One", "Mine", "Three"])
        #expect(two[2].meta.videos.map(\.id) == ["kitsu:3:1"])
    }

    @Test func findsWhatOnlyKitsuKnows() async {
        let three = await AnimeParts(http: Self.http()).chain(of: "kitsu:3", Meta(id: "tt1", type: "series", name: "Show"))
        #expect(three.map(\.id) == ["kitsu:1", "kitsu:2", "kitsu:3"])
        #expect(three[2].meta.name == "Three")
    }

    @Test func aloneWhereNothingIsKnown() async {
        let http = StubHTTP { _ in HTTPResponse(404, "") }
        #expect(await AnimeParts(http: http).chain(of: "mal:7", Meta(id: "mal:7", type: "series", name: "Seven")).map(\.id) == ["mal:7"])
    }

    @Test func entryOfAVideo() {
        #expect(AnimeParts.entry(video: "kitsu:43078:3", title: "tt1") == "kitsu:43078")
        #expect(AnimeParts.entry(video: "tt1:1:2", title: "mal:5") == "mal:5")
        #expect(AnimeParts.entry(video: "tt1:1:2", title: "tt1") == nil)
    }
}
