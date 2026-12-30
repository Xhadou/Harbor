import Foundation
import Testing
@testable import HarborKit

struct OtherIdsTests {
    @Test func aTmdbCardIsKnownToAddonsByItsImdbId() async {
        let http = web { a in
            a.path == "movie/7/external_ids" ? ["imdb_id": "tt0000007"] : a.path == "tv/8/external_ids" ? ["imdb_id": ""] : nil
        }
        let b = browsing(http)
        #expect(await b.addonId(of: "tmdb:movie:7") == "tt0000007")
        #expect(await b.addonId(of: "tmdb:tv:8") == nil)
        #expect(await b.addonId(of: "tt0000007") == nil)
    }

    @Test func anAnimeCardIsKnownByItsKitsuEntry() async {
        // Whatever it is asked, the answer is about MyAnimeList's 5.
        let http = StubHTTP { r in r.url == "https://relations.yuna.moe/api/ids" && r.method == "POST" ? HTTPResponse(200, #"{"kitsu":42,"myanimelist":5,"anilist":7}"#) : HTTPResponse(404, "{}") }
        #expect(await browsing(http).addonId(of: "mal:5") == "kitsu:42")
        #expect(await browsing(http).addonId(of: "anilist:7") == "kitsu:42")
        #expect(await browsing(http).addonId(of: "mal:6") == nil)
        #expect(await browsing(http).addonId(of: "anilist:5") == nil)
    }

    @Test func aFilmKnowsItsSeries() async {
        let http = web { a in
            switch a.path {
            case "find/tt0000001": ["movie_results": [film(1)]]
            case "movie/1": ["belongs_to_collection": ["id": 9]]
            case "collection/9": ["id": 9, "name": "Set", "parts": [film(2, "Two", ["release_date": "2022-01-01"]), film(1, "One")]]
            default: nil
            }
        }
        let found = await browsing(http).series(of: meta("tt0000001"))
        #expect(found?.id == 9)
        #expect(found?.parts.map(\.name) == ["One", "Two"])
        #expect(await browsing(http).series(of: meta("tt0000001", type: "series")) == nil)
        #expect(await browsing(http, key: nil).series(of: meta("tt0000001")) == nil)
    }

    @Test func scoresAreAskedOnlyWhereThereIsAKey() async {
        let http = web { a in
            a.host == "www.omdbapi.com" ? ["Response": "True", "imdbRating": "8.2"] : a.path == "/imdb/movie/tt0000001" ? ["ratings": [["source": "letterboxd", "value": 3.4]]] : nil
        }
        let none = await Ratings.fetch(http, imdb: "tt0000001", movie: true, omdbKey: " ", mdblistKey: nil)
        #expect(none == nil && http.sent.isEmpty)
        let one = await Ratings.fetch(http, imdb: "tt0000001", movie: true, omdbKey: "a&b", mdblistKey: nil)
        #expect(one?.imdb == "8.2" && one?.letterboxd == nil)
        #expect(http.sent.count == 1 && http.sent[0].url.hasSuffix("apikey=a%26b"))
        let both = await Ratings.fetch(http, imdb: "tt0000001", movie: true, omdbKey: "a", mdblistKey: "b")
        #expect(both?.imdb == "8.2" && both?.letterboxd == 3.4)
        #expect(await Ratings.fetch(http, imdb: "kitsu:1", movie: true, omdbKey: "a", mdblistKey: "b") == nil)
    }

    @Test func scoresThatDontAnswerAreNoScores() async {
        #expect(await Ratings.fetch(web { _ in nil }, imdb: "tt0000001", movie: false, omdbKey: "a", mdblistKey: "b") == nil)
    }
}
