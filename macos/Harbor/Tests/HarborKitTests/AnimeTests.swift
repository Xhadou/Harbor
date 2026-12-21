import Testing
@testable import HarborKit

struct AnimeTests {
    @Test func franchiseKeys() {
        #expect(Anime.franchiseKey("Attack on Titan Season 3 Part 2") == "attack on titan")
        #expect(Anime.franchiseKey("Mushoku Tensei II") == "mushoku tensei")
        #expect(Anime.franchiseKey("Spy x Family Part 2") == "spy x family")
        #expect(Anime.franchiseKey("Frieren") == "frieren")
    }

    @Test func rowsFoldFranchisesAndDropAdult() throws {
        let page = try JSON(parsing: """
            {"data":[
              {"mal_id":3,"title_english":"Dr. Stone Season 4","type":"TV","year":2025,"images":{"jpg":{"large_image_url":"p3"}}},
              {"mal_id":1,"title_english":"Dr. Stone","type":"TV","year":2019,"score":8.27,"images":{"jpg":{"large_image_url":"p1"}}},
              {"mal_id":7,"title":"Kimi no Na wa.","title_english":"Your Name.","type":"Movie","year":2016,"images":{"webp":{"large_image_url":"p7"}}},
              {"mal_id":9,"title":"X","type":"TV","rating":"Rx - Hentai"}
            ]}
            """).object!
        let metas = Anime.parse(page)
        #expect(metas.map(\.id) == ["mal:1", "mal:7"])
        #expect(metas[0].type == "series")
        #expect(metas[0].imdbRating == "8.3")
        #expect(metas[1].type == "movie")
        #expect(metas[1].poster == "p7")
    }

    private func entries(_ s: String) -> [JSON] { try! JSON(parsing: s).array! }

    @Test func aShowTakesItsFirstSeasonsEntry() {
        let found = entries("""
            [{"media":"MOVIE","myanimelist":null,"themoviedb-season":0},
             {"media":"TV","myanimelist":47778,"themoviedb-season":2},
             {"media":"SPECIAL","myanimelist":1,"themoviedb-season":0},
             {"media":"TV","myanimelist":38000,"themoviedb-season":1}]
            """)
        #expect(Anime.pickMal(found, series: true) == 38000)
    }

    @Test func aFilmTakesTheFilmsEntry() {
        let found = entries(#"[{"media":"TV","myanimelist":38000},{"media":"MOVIE","myanimelist":40456}]"#)
        #expect(Anime.pickMal(found, series: false) == 40456)
    }

    @Test func aTitleArmDoesNotKnowHasNoScore() {
        #expect(Anime.pickMal(entries("[]"), series: true) == nil)
        #expect(Anime.pickMal(entries(#"[{"media":"TV","myanimelist":null}]"#), series: true) == nil)
    }

    // MARK: beyond the TV's own tests

    @Test func theAddressesAreTheMirrorsWithTheirLimits() {
        #expect(Anime.rowURL("/seasons/now") == "https://api.tenrai.org/v1/seasons/now?limit=25&sfw=true")
        #expect(Anime.rowURL("/top/anime?type=tv", mirror: true) == "https://jikanfortheweebs.midnightignite.me/v4/top/anime?type=tv&limit=25&sfw=true")
        #expect(Anime.rows.count == 7)
        #expect(Anime.rows[0].title == "Airing now")
    }

    @Test func seasonsPartsAndYearsFoldIntoTheShow() {
        #expect(Anime.franchiseKey("Re:Zero kara Hajimeru Isekai Seikatsu 2nd Season") == "re:zero kara hajimeru isekai seikatsu")
        #expect(Anime.franchiseKey("Overlord IV") == "overlord")
        #expect(Anime.franchiseKey("Show S2: The Return") == "show")
        #expect(Anime.franchiseKey("Gintama (2006)") == "gintama")
        #expect(Anime.franchiseKey("Final Fantasy: Final Season") == "final fantasy")
        #expect(Anime.franchiseKey("Season 2") == "")
        #expect(Anime.franchiseKey("Naruto - ") == "naruto")
        // As the TV's regex has it: a numeral is matched anywhere a word can end, so "Vivi" and "Mix" lose a tail.
        #expect(Anime.franchiseKey("Vivi") == "vi")
        #expect(Anime.franchiseKey("Dr. Mix") == "dr. m")
        #expect(Anime.franchiseKey("Tokyo Ghoul:re") == "tokyo ghoul:re")
        #expect(Anime.franchiseKey("Naruto: Shippuden") == "naruto: shippuden")
    }

    @Test func theEarliestEntryAnchorsAFranchiseAndTheCardKeepsItsDetails() throws {
        let page = try JSON(parsing: """
            {"data":[
              {"mal_id":50,"title":"Kono Show Part 2","aired":{"from":"2022-01-01T00:00:00+00:00"},"type":"TV"},
              {"mal_id":49,"title":"Kono Show","aired":{"from":"2021-04-01T00:00:00+00:00"},"type":"ONA","synopsis":" ","genres":[{"name":"Comedy"},{"name":"  "},{"type":"x"}],"score":"7.65","images":{"jpg":{"image_url":"small"}}},
              {"mal_id":12,"title":"Kono Show Part 3","aired":{"from":"2021-04-01T00:00:00+00:00"},"type":"TV"},
              {"title":"No Id","type":"TV"},
              {"mal_id":60,"title":"Ero","genres":[{"name":"Erotica"}]},
              {"mal_id":61,"title":" kono show ","type":"Movie"},
              "not an object"
            ]}
            """).object!
        let metas = Anime.parse(page)
        // 12 shares the year of 49 and has the smaller id, so it anchors; the title with no id drops its franchise.
        #expect(metas.map(\.id) == ["mal:12"])
        let two = Anime.parse(try JSON(parsing: """
            {"data":[{"mal_id":49,"title":"Kono Show","aired":{"from":"2021-04-01T00:00:00+00:00"},"type":"ONA","synopsis":" ","genres":[{"name":"Comedy"},{"name":"  "},{"type":"x"}],"score":"7.65","images":{"jpg":{"image_url":"small"}}}]}
            """).object!)
        #expect(two.count == 1)
        #expect(two[0].releaseInfo == "2021")
        #expect(two[0].type == "series")
        #expect(two[0].description == nil)
        #expect(two[0].genres == ["Comedy"])
        #expect(two[0].imdbRating == "7.7")
        #expect(two[0].poster == "small")
    }

    @Test func arAnswersAndScores() throws {
        #expect(Anime.kitsuOf(try JSON(parsing: #"{"kitsu":42586,"anidb":1}"#).object!) == 42586)
        #expect(Anime.kitsuOf(try JSON(parsing: #"{"kitsu":null}"#).object!) == nil)
        #expect(Anime.malOfKitsu(try JSON(parsing: #"{"myanimelist":38000}"#).object!) == 38000)
        #expect(Anime.score(try JSON(parsing: #"{"data":{"score":8.04}}"#).object!) == "8.0")
        #expect(Anime.score(try JSON(parsing: #"{"data":{"score":0}}"#).object!) == nil)
        #expect(Anime.score(try JSON(parsing: #"{"data":null}"#).object!) == nil)
    }
}
