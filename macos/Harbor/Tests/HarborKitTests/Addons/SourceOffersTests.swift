import Foundation
@testable import HarborKit
import Testing

/// The sources offered to who has none: the directory's best that find films or shows.
struct SourceOffersTests {
    private func listed(_ id: String, _ manifest: JSON.Object) -> JSON {
        ["uuid": .string(id), "slug": .string(id), "stars": 5, "manifestUrl": .string("https://\(id).example/manifest.json"),
         "manifest": .object((["id": .string(id), "name": .string(id), "version": "1", "types": ["movie", "series"], "resources": ["stream"]] as JSON.Object).merging(manifest))]
    }

    private func directory(_ all: [JSON]) -> AddonDirectory {
        AddonDirectory(http: StubHTTP { r in
            r.url.contains("stremio-addons.net") ? HTTPResponse(200, JSON.object(["addons": .array(all), "pagination": ["hasNextPage": true]]).serialized) : HTTPResponse(404, "")
        }, store: nil)
    }

    @Test func onlyThoseThatFindFilmsOrShows() async {
        let d = directory([
            listed("plain", [:]), listed("catalogue", ["resources": ["catalog", "meta"]]), listed("tv", ["types": ["tv"]]),
            // Its films are said of the one resource, or only its channels are.
            listed("one", ["types": ["other"], "resources": [["name": "stream", "types": ["movie"]]]]), listed("channels", ["resources": ["meta", ["name": "stream", "types": ["tv"]]]]),
            listed("mine", [:]), listed("grown", ["behaviorHints": ["adult": true]]),
        ])
        #expect(await d.sources(besides: ["mine"]).map(\.id) == ["plain", "one"])
    }

    @Test func atMostSixAndNoneWhereNobodyAnswers() async {
        let many = directory((0..<9).map { listed("a\($0)", [:]) })
        #expect(await many.sources(besides: []).map(\.id) == ["a0", "a1", "a2", "a3", "a4", "a5"])
        let silent = AddonDirectory(http: StubHTTP { _ in throw Unreachable() }, store: nil)
        #expect(await silent.sources(besides: []).isEmpty)
    }
}
