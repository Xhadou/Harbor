import Testing
@testable import HarborKit

@Suite struct PosterServiceTests {
    private let film = PosterService.Ids("tmdb:movie:949", series: false, imdb: "tt0113277"), show = PosterService.Ids("tmdb:tv:1396", series: true)

    @Test func eachServiceHasItsOwnAddress() {
        #expect(PosterService(key: " ", base: "") == nil)
        let rpdb = PosterService(key: "K", base: nil, language: "de")
        #expect(rpdb?.poster(film) == "https://api.ratingposterdb.com/K/imdb/poster-default/tt0113277.jpg?fallback=true&lang=de")
        #expect(rpdb?.poster(show) == "https://api.ratingposterdb.com/K/tmdb/poster-default/series-1396.jpg?fallback=true&lang=de")
        let better = PosterService(key: nil, base: "https://btttr.cc/")
        #expect(better?.poster(film) == "https://btttr.cc/poster/imdb/poster-default/tt0113277.jpg" && better?.poster(show) == nil && better?.needsImdb(show) == true)
        #expect(PosterService(key: "", base: "https://postersplus.x/poster")?.poster(film) == "https://postersplus.x/poster?tmdb_id=949&imdb_id=tt0113277&type=movie")
    }

    @Test func aTemplateIsFilledOrLeftOut() {
        #expect(PosterService(key: nil, base: "https://p.x/{type}/{imdbId}.png", language: "fr")?.poster(film) == "https://p.x/movie/tt0113277.png")
        #expect(PosterService(key: nil, base: "https://p.x/{imdbId}.png")?.poster(show) == nil)
        #expect(PosterService(key: nil, base: "https://p.x/{id}/{lang}", language: "fr")?.poster(show) == "https://p.x/series-1396/fr")
        #expect(PosterService(key: nil, base: "https://pictorium.x/poster?tmdb_id={tmdbId}&lang=it", language: "fr")?.poster(show) == "https://pictorium.x/poster?tmdb_id=1396&lang=fr")
    }
}
