import Testing
@testable import HarborKit

struct RatingsTests {
    private func obj(_ s: String) -> JSON.Object { try! JSON(parsing: s).object! }

    private let omdb = try! JSON(parsing: #"{"Response":"True","Metascore":"64","Ratings":[{"Source":"Internet Movie Database","Value":"7.3/10"},{"Source":"Rotten Tomatoes","Value":"82%"},{"Source":"Metacritic","Value":"64/100"}]}"#).object!
    private let mdb = try! JSON(parsing: #"{"score":74,"ratings":[{"source":"imdb","value":7.3},{"source":"metacritic","value":64},{"source":"tomatoes","value":82},{"source":"popcorn","value":10},{"source":"tomatoesaudience","value":83.6},{"source":"letterboxd","value":3.4},{"source":"trakt","value":0}]}"#).object!

    @Test func readsBoth() {
        let r = Ratings.parse(omdb: omdb, mdb: mdb)
        #expect(r.rtCritics == 82)
        #expect(r.rtAudience == 84) // tomatoesaudience before popcorn, rounded
        #expect(abs(r.letterboxd! - 3.4) < 1e-9)
        #expect(r.metacritic == 64)
        #expect(r.trakt == nil) // 0 means none
    }

    @Test func omdbAloneGivesCriticsAndMetascore() {
        let r = Ratings.parse(omdb: omdb, mdb: nil)
        #expect(r.rtCritics == 82)
        #expect(r.metacritic == 64)
        #expect(r.rtAudience == nil)
    }

    @Test func omdbGivesItsImdbScore() {
        #expect(Ratings.parse(omdb: obj(#"{"Response":"True","imdbRating":"8.2"}"#), mdb: nil).imdb == "8.2")
        #expect(Ratings.parse(omdb: obj(#"{"Response":"True","imdbRating":"N/A"}"#), mdb: nil).imdb == nil)
    }

    /// The anime catalog's own number is not IMDb's, whatever field it comes in.
    @Test func anAnimeCatalogsNumberIsNeverShownAsImdbs() {
        let got = headScores(id: "kitsu:42586", listed: "8.7", anime: AnimeScores(mal: "8.5", imdb: "8.2"), omdbImdb: nil, rt: 90)
        #expect(got == HeadScores(mal: "8.5", imdb: "8.2", rt: 90))
        #expect(headScores(id: "kitsu:42586", listed: "8.7", anime: nil, omdbImdb: nil, rt: nil).imdb == nil)
    }

    @Test func omdbsScoreComesFirst() {
        #expect(headScores(id: "kitsu:42586", listed: "8.7", anime: AnimeScores(mal: "8.5", imdb: "8.2"), omdbImdb: "8.1", rt: nil).imdb == "8.1")
        #expect(headScores(id: "tt1", listed: "7.3", anime: nil, omdbImdb: "7.1", rt: nil).imdb == "7.1")
    }

    @Test func withoutOmdbTheListedImdbScoreStands() {
        #expect(headScores(id: "tt1", listed: "7.3", anime: nil, omdbImdb: nil, rt: nil) == HeadScores(mal: nil, imdb: "7.3", rt: nil))
        #expect(headScores(id: "tt1", listed: "", anime: nil, omdbImdb: "7.1", rt: nil).imdb == "7.1")
    }

    @Test func nothingIsEmpty() {
        #expect(Ratings.parse(omdb: nil, mdb: nil).isEmpty)
        #expect(Ratings.parse(omdb: obj(#"{"Response":"True","Metascore":"N/A","Ratings":[]}"#), mdb: nil).isEmpty)
    }

    @Test func theBackupScoreHasOneDecimalAndNoneWhenZero() {
        #expect(Ratings.backupImdb(["rating": 8.2]) == "8.2")
        #expect(Ratings.backupImdb(["rating": 7]) == "7.0")
        #expect(Ratings.backupImdb(["rating": 8.35]) == "8.4")
        #expect(Ratings.backupImdb(["rating": 0]) == nil)
        #expect(Ratings.backupImdb([:]) == nil)
    }
}
