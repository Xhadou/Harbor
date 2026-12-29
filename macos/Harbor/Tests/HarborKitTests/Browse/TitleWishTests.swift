import Testing
@testable import HarborKit

@Suite struct TitleWishTests {
    @Test func everythingWishedForIsAskedTogether() throws {
        let netflix = try #require(StreamingService.all.first { $0.key == "netflix" })
        let p = try #require(TitleWish(genre: "Comedy", decade: 1990, service: netflix, sort: .rated).params("movie", of: .country(iso: "FR", name: "France"), region: ""))
        #expect(p["with_genres"] == "35")
        #expect(p["with_origin_country"] == "FR")
        #expect(p["primary_release_date.gte"] == "1990-01-01")
        #expect(p["primary_release_date.lte"] == "1999-12-31")
        #expect(p["with_watch_providers"] == "8")
        #expect(p["watch_region"] == "US")
        #expect(p["sort_by"] == "vote_average.desc")
    }

    @Test func aGenreKeepsTheOneThePageIsOf() {
        #expect(TitleWish(genre: "Crime").params("tv", of: .genre(id: 18, name: "Drama"), region: "DE")?["with_genres"] == "18,80")
        #expect(TitleWish(genre: "Comedy", anime: true).params("tv", of: nil, region: "")?["with_genres"] == "16,35")
    }

    @Test func aKindWithoutTheGenreIsLeftOut() {
        #expect(TitleWish(genre: "Horror").params("tv", of: nil, region: "") == nil)
        #expect(TitleWish(genre: "Horror").params("movie", of: nil, region: "") != nil)
    }

    @Test func aPictureUnderANameIsTheBestVotedWithoutWords() throws {
        let images = try #require(try JSON(parsing: """
        {"posters":[{"file_path":"/words.jpg","iso_639_1":"en","width":2000,"vote_average":9},{"file_path":"/small.jpg","iso_639_1":null,"width":500,"vote_average":8},
         {"file_path":"/good.jpg","iso_639_1":null,"width":2000,"vote_average":5.2},{"file_path":"/best.jpg","iso_639_1":null,"width":2000,"vote_average":5.6}],
         "backdrops":[{"file_path":"/lettered.jpg","iso_639_1":"en","width":3840,"vote_average":9},{"file_path":"/plain.jpg","iso_639_1":null,"width":3840,"vote_average":4}]}
        """).object)
        #expect(Textless(images) == Textless(tall: "https://image.tmdb.org/t/p/w1280/best.jpg", wide: "https://image.tmdb.org/t/p/w1280/plain.jpg"))
        #expect(Textless(JSON.Object()).isEmpty)
    }
}
