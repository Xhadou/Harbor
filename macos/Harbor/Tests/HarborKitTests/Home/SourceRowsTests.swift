import Foundation
import Testing
@testable import HarborKit

@Suite struct SourceRowsTests {
    static let folder: JSON.Object = [
        "id": "f1", "title": "Space", "tileShape": "LANDSCAPE", "coverImageUrl": "https://a.test/c.jpg", "focusGifUrl": .null, "layout": "GRID", "own": 7,
        "sources": [
            ["provider": "tmdb", "mediaType": "TV", "title": "Shows", "tmdbSourceType": "DISCOVER", "sortBy": "popularity.desc",
             "filters": ["year": 2020, "voteCountGte": 50, "voteAverageGte": "7", "withGenres": "10765", "withoutKeywords": .null]],
            ["provider": "tmdb", "mediaType": "MOVIE", "title": "", "tmdbSourceType": "COMPANY", "tmdbId": 41077],
            ["provider": "tmdb", "mediaType": "MOVIE", "title": "Dune", "tmdbSourceType": "COLLECTION", "tmdbId": "726871"],
            ["provider": "trakt", "mediaType": "MOVIE", "title": "Best", "traktListId": 12],
            ["provider": "elsewhere", "mediaType": "MOVIE", "title": "?"],
        ],
        "catalogSources": [["addonId": "org.a", "type": "movie", "catalogId": "top"]],
    ]
    static let row: JSON = ["id": "r1", "title": "Mine", "pinToTop": true, "folders": [.object(folder)]]

    @Test func readsWhatAFolderOpens() throws {
        let r = try #require(SourceRow.read(Self.row.serialized).first), f = r.folders[0]
        #expect(r.key == "source-r1" && f.title == "Space" && f.isGrid && !f.isPoster && f.moving == nil && f.cover == "https://a.test/c.jpg")
        #expect(f.sources.map(\.id) == ["native-0", "native-1", "native-2", "native-3", "native-4", "catalog-0"])
        #expect(f.sources.map(\.title) == ["Shows", nil, "Dune", "Best", "?", "top"])
        #expect(f.sources[0].list == .tmdb(kind: "tv", params: ["sort_by": "popularity.desc", "first_air_date_year": "2020", "vote_count.gte": "50", "vote_average.gte": "7", "with_genres": "10765"]))
        #expect(f.sources[1].list == .tmdb(kind: "movie", params: ["with_companies": "41077"]))
        #expect(f.sources[2].list == .films(series: 726_871) && f.sources[3].list == .trakt(list: "12") && f.sources[4].list == .unknown)
        #expect(f.sources[5].list == .catalogue(addon: "org.a", type: "movie", id: "top"))
    }

    @Test func takesOnlyWholeRows() {
        #expect(SourceRow.read("nothing").isEmpty && SourceRow.read("{}").isEmpty && SourceRow.read("[1, null]").isEmpty)
        let bad: [JSON.Object] = [["tileShape": "ROUND"], ["tileShape": .null], ["sources": [], "catalogSources": []], ["sources": [["provider": "tmdb"]]], ["catalogSources": [["addonId": "a"]]], ["id": 3]]
        for change in bad {
            #expect(SourceRow.read(JSON.object(["id": "r", "title": "t", "folders": [.object(Self.folder.merging(change))]]).serialized).isEmpty, "\(change)")
        }
        #expect(SourceRow.read(JSON.array([Self.row, ["id": "x"], Self.row]).serialized).count == 2)
        #expect(SourceRow.all(["customSources": [Self.row, Self.row]]).count == 1)
    }

    @Test func changesKeepTheRest() throws {
        let rows = SourceRow.read(Self.row.serialized)
        var doc: JSON.Object = HomeArrangement.add(["order": ["a"], "customSources": [["id": "old", "title": "Old"]]], rows)
        doc = HomeArrangement.add(doc, rows)
        #expect(doc["customSources"]?.array?.map { $0["id"]?.string } == ["old", "r1"] && doc["order"] == ["a"])
        doc = HomeArrangement.dress(doc, source: "r1", folder: "f1", cover: " ", moving: " https://a.test/m.gif ", grid: false)
        var f = try #require(HomeArrangement(doc).sources.first?.folders.first)
        #expect(f.cover == nil && f.moving == "https://a.test/m.gif" && !f.isGrid && f.sources.count == 6)
        doc = HomeArrangement.lay(doc, source: "r1", folder: "f1", grid: true)
        f = try #require(HomeArrangement(doc).sources.first?.folders.first)
        #expect(f.isGrid && f.moving != nil)
        let kept = doc["customSources"]?.array?.last?.object
        #expect(kept?["pinToTop"] == true && kept?["folders"]?.array?.first?["own"] == 7)
        #expect(HomeArrangement(HomeArrangement.reset(doc)).sources.count == 1)
        #expect(HomeArrangement(HomeArrangement.remove(doc, source: "r1")).sources.isEmpty)
    }

    @Test func partsOfHomeGoByTheReleasedKeys() {
        let look = HomeArrangement(HomeArrangement.leadWithContinue(["hidden": ["cw", "top10"]], true))
        #expect(look.continueFirst && !look.shows(.again) && !look.shows(.topTen) && look.shows(.hero) && look.shows(.collections))
        #expect(!HomeArrangement(HomeArrangement.reset(["cwTop": true])).continueFirst)
    }

    @Test func listsAreAskedWhereTheyAre() async throws {
        let http = web { a in
            switch a.path {
            case "discover/movie": a.query["with_companies"] == "41077" && a.page == 1 ? results([film(1), film(2)]) : results([])
            case "collection/726871": ["parts": [film(3), film(4)]]
            case "/lists/12/items": a.page == 1 ? [["type": "movie", "movie": ["title": "Heat", "year": 1995, "ids": ["imdb": "tt0113277"]]], ["type": "person"]] : []
            case "/x/catalog/movie/top.json": ["metas": [["id": "tt1", "type": "movie", "name": "One", "poster": "p"]]]
            default: nil
            }
        }
        let b = browsing(http), f = SourceRow.read(Self.row.serialized)[0].folders[0]
        let store = MemoryStore(), trackers = Trackers(store: store, secrets: MemoryStore(), version: "1", http: http)
        let addons: [JSON.Object] = [["transportUrl": "https://a.test/x/manifest.json", "manifest": ["id": "org.a", "name": "A"]]]
        func names(_ i: Int) async -> [String]? { await b.grid(of: f.sources[i], addons: addons, trackers: trackers, profile: "p1")?.more().items.map(\.name) }
        #expect(await names(1) == ["Film 1", "Film 2"])
        #expect(await names(2) == ["Film 3", "Film 4"])
        #expect(await names(3) == ["Heat"])
        #expect(await names(4) == [])
        #expect(await names(5) == ["One"])
        #expect(b.grid(of: f.sources[5], addons: [], trackers: trackers, profile: "p1") == nil)
        let bare = await browsing(http, key: nil).grid(of: f.sources[1], addons: [], trackers: trackers, profile: "p1")?.more()
        #expect(bare?.failure == BrowseFailure.noKey)
    }
}
