import Foundation
import Testing
@testable import HarborKit

@Suite struct CatalogueListTests {
    private static func addon(_ id: String, _ name: String, _ catalogues: [(String, String, String)]) -> JSON.Object {
        ["transportUrl": .string("https://\(id).example/key/manifest.json"),
         "manifest": ["id": .string(id), "name": .string(name), "catalogs": .array(catalogues.map { ["type": .string($0.0), "id": .string($0.1), "name": .string($0.2)] })]]
    }

    private let all = AddonCatalogue.of([
        addon("a", "Alpha", [("movie", "top", "Popular"), ("series", "top", "Popular"), ("movie", "new", "New")]),
        addon("b", "Beta", [("anime", "season", "This season"), ("movie", "top", "Best")]),
    ])

    @Test func pinnedFirstHiddenGoneTheRestUnderTheirAddon() {
        let l = CatalogueList(all, pinned: ["b-movie-top", "gone-movie-x", "a-movie-new"], hidden: ["a-series-top"])
        #expect(l.pinned.map(\.key) == ["b-movie-top", "a-movie-new"])
        #expect(l.shown.map(\.name) == ["Alpha", "Beta"])
        #expect(l.shown.map { $0.catalogues.map(\.key) } == [["a-movie-top"], ["b-anime-season"]])
        #expect(l.rest.map { $0.catalogues.map(\.key) } == [["a-movie-top", "a-series-top"], ["b-anime-season"]])
        #expect(l.types == ["movie", "series", "anime"])
        #expect(l.addons.map(\.catalogues.count) == [3, 2])
    }

    @Test func searchAndFilters() {
        #expect(CatalogueList(all, filter: .init(query: " beta ")).filtered.map(\.key) == ["b-anime-season", "b-movie-top"])
        #expect(CatalogueList(all, filter: .init(query: "pop", type: "series")).filtered.map(\.key) == ["a-series-top"])
        // A pinned one that the filter leaves out isn't shown either.
        #expect(CatalogueList(all, filter: .init(addon: "Alpha"), pinned: ["b-movie-top"]).pinned.isEmpty)
    }

    @Test func movesAndFlips() {
        #expect(CatalogueList.move(["a", "b", "c"], "b", by: 1) == ["a", "c", "b"])
        #expect(CatalogueList.move(["a", "b"], "a", by: -1) == ["a", "b"])
        #expect(CatalogueList.flip(["a"], "b") == ["a", "b"] && CatalogueList.flip(["a", "b"], "a") == ["b"])
    }

    @Test func aPinnedCatalogueIsARowOfThirtyAndAnEmptyOneNone() async {
        let http = StubHTTP { r in
            guard r.url.contains("/top") else { return HTTPResponse(200, #"{"metas":[]}"#) }
            let metas = (0..<40).map { #"{"id":"tt\#($0)","type":"movie","name":"T","poster":"https://p.example/\#($0).jpg"}"# } + [#"{"id":"tt0","type":"movie","name":"T"}"#]
            return HTTPResponse(200, #"{"metas":[\#(metas.joined(separator: ","))]}"#)
        }
        let browsing = Browsing(profile: Profile(syncId: "p", name: "P", color: "#112233", isPrimary: true), settings: nil, tmdbKey: nil, http: http)
        let store = MemoryStore()
        var pins = PinnedCatalogues(store)
        pins.pin(all[0], to: [.home])
        pins.pin(all[2], to: [.home])
        pins.pin(all[4], to: [.movies])
        let rows = await pins.shelves(.home, browsing)
        #expect(rows.map(\.key) == ["pinned:a-movie-top"] && rows[0].items.count == 30)
    }
}
