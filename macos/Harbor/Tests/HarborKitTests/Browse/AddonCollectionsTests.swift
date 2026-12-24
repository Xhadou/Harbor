import Foundation
import Testing
@testable import HarborKit

/// Addon collections and the editor's own search (addon-collection.tsx, community-editor.tsx).
struct AddonCollectionsTests {
    @Test func aCatalogueOfCollectionsIsKnownByTheWholeWord() {
        #expect(AddonCollections.isOne(type: "collections", id: "x", name: nil))
        #expect(AddonCollections.isOne(type: "movie", id: "tmdb.collections", name: nil))
        #expect(AddonCollections.isOne(type: "movie", id: nil, name: "Popular Collections"))
        #expect(!AddonCollections.isOne(type: "movie", id: "collection", name: "My Collection"))
        #expect(!AddonCollections.isOne(type: "movie", id: "recollections", name: nil))
        #expect(!AddonCollections.isOne(type: nil, id: nil, name: nil))
    }

    @Test func aMembersKindComesFromItsId() {
        #expect(AddonCollections.type("tmdb:tv:1", "movie") == "series")
        #expect(AddonCollections.type("tmdb:movie:1", "series") == "movie")
        #expect(AddonCollections.type("kitsu:1", "movie") == "series")
        #expect(AddonCollections.type("tt1", "movie") == "movie")
        #expect(AddonCollections.type("tt1", "collections") == "series")
    }

    private func film(_ id: String) -> JSON { ["id": .string(id), "title": .string("Film \(id)"), "thumbnail": .string("https://a.example/\(id).jpg"), "released": "1999-03-31T00:00:00.000Z"] }

    @Test func aCollectionsPageIsReadFromItsEpisodes() async throws {
        let videos = ["tt1", "tt2", "tt1", "col1"].map(film)
        let b = browsing(web { a in a.path == "/meta/movie/col1.json" ? ["meta": ["id": "col1", "type": "movie", "name": "Saga", "description": "All of it", "background": "https://a.example/bg.jpg", "videos": .array(videos)]] : nil })
        let c = try await b.collection(at: "https://a.example", type: "movie", id: "col1")
        #expect(c.members.map(\.id) == ["tt1", "tt2"])
        #expect(c.members.map(\.name) == ["Film tt1", "Film tt2"])
        #expect(c.members.first?.poster == "https://a.example/tt1.jpg")
        #expect(c.members.first?.releaseInfo == "1999")
        #expect(c.story == "All of it")
        #expect(c.background == "https://a.example/bg.jpg")
    }

    @Test func withoutThemItIsTheCatalogueOfItsName() async throws {
        let b = browsing(web { a in a.path == "/catalog/movie/col1.json" ? ["metas": [["id": "tt5", "type": "movie", "name": "Five"], ["id": "col1", "type": "movie", "name": "Itself"]]] : nil })
        #expect(try await b.collection(at: "https://a.example", type: "movie", id: "col1").members.map(\.id) == ["tt5"])
        let none = browsing(web { _ in nil })
        #expect(try await none.collection(at: "https://a.example", type: "movie", id: "col1").members.isEmpty)
    }

    @Test func theEditorShowsTwoDozenAndLeavesRoomForShows() {
        let films = (1...30).map { meta("m\($0)") }, shows = (1...30).map { meta("s\($0)", type: "series") }
        let both = CollectionSearch.first(movies: films, shows: shows)
        #expect(both.count == 24)
        #expect(both.filter { $0.type == "movie" }.count == 12)
        #expect(CollectionSearch.first(movies: films, shows: Array(shows.prefix(3))).filter { $0.type == "series" }.count == 3)
        #expect(CollectionSearch.first(movies: films, shows: []).count == 24)
        #expect(CollectionSearch.first(movies: Array(films.prefix(2)), shows: shows).count == 24)
        #expect(CollectionSearch.first(movies: [films[0], films[0]], shows: [films[0], shows[0]]).map(\.id) == ["m1", "s1"])
        #expect(CollectionSearch.of(.series, both) { $0.type == "movie" }.count == 12)
    }
}
