import Testing
@testable import HarborKit

struct TitleIdsTests {
    private func item(_ id: String, _ type: String = "movie", offset: Int = 0, video: String? = nil, at: String = "2026-12-01T00:00:00Z") -> LibItem {
        LibItem(id: id, name: "Title", type: type, mtime: at, state: LibState(timeOffset: offset, duration: 1_000_000, videoId: video))
    }

    @Test func aFilmOpenedByItsTMDBIdFindsItsPlaceUnderTheIMDbOne() {
        let left = item("tt1", offset: 5)
        #expect(findItem([item("tt9"), left], type: "movie", ids: ["tmdb:movie:7", "tt1"]) == left)
    }

    @Test func theIdItWasOpenedByWinsWhileItHoldsAPlace() {
        let own = item("tt1", offset: 5, at: "2026-12-01T00:00:00Z")
        let other = item("tmdb:movie:7", offset: 9, at: "2026-12-09T00:00:00Z")
        #expect(findItem([other, own], type: "movie", ids: ["tt1", "tmdb:movie:7"]) == own)
        #expect(findItem([other, item("tt1")], type: "movie", ids: ["tt1", "tmdb:movie:7"]) == other)
    }

    @Test func theLatestPlaceDecidesBetweenTwoOtherIds() {
        let old = item("tt1", offset: 5, at: "2026-12-01T00:00:00Z")
        let new = item("tmdb:7", offset: 9, at: "2026-12-09T00:00:00Z")
        #expect(findItem([old, new], type: "movie", ids: ["tmdb:movie:0", "tt1", "tmdb:7"]) == new)
    }

    @Test func aSeriesWithTheFilmsTMDBNumberIsNotTheFilm() {
        #expect(findItem([item("series:7", "series", offset: 5)], type: "movie", ids: ["tmdb:7"]) == nil)
    }

    @Test func anEpisodeIsFoundByItsNumberWhenTheIdsDiffer() {
        let show = item("tt5", "series", offset: 5, video: "tt5:2:8")
        #expect(holdsPlaceIn(show, title: "tt5", videoId: "tt5:2:8"))
        #expect(holdsPlaceIn(show, title: "tmdb:tv:3", videoId: "tmdb:tv:3:2:8"))
        #expect(!holdsPlaceIn(show, title: "tmdb:tv:3", videoId: "tmdb:tv:3:2:9"))
        #expect(!holdsPlaceIn(item("tt5", "series", offset: 5), title: "tt5", videoId: "tt5:1:1"))
    }

    @Test func anAnimeEntryKeepsToItsOwnNumbering() {
        let show = item("tt5", "series", offset: 5, video: "tt5:1:8")
        #expect(!holdsPlaceIn(show, title: "kitsu:42", videoId: "kitsu:42:8"))
        #expect(holdsPlaceIn(item("kitsu:42", "series", offset: 5, video: "kitsu:42:8"), title: "kitsu:42", videoId: "kitsu:42:8"))
    }

    @Test func aTMDBIdGivesWayToTheIMDbOneAnotherCatalogsStays() {
        #expect(playId(opened: "tmdb:movie:7", imdb: "tt1") == "tt1")
        #expect(playId(opened: "tmdb:tv:7", imdb: "tt5:2:8") == "tt5")
        #expect(playId(opened: "tmdb:movie:7", imdb: nil) == "tmdb:movie:7")
        #expect(playId(opened: "tmdb:movie:7", imdb: "tmdb:movie:7") == "tmdb:movie:7")
        #expect(playId(opened: "kitsu:42", imdb: "tt5") == "kitsu:42")
    }

    @Test func idFormsKeepTheirOrderAndLoseDuplicates() {
        #expect(idForms(["tmdb:movie:7"]) == ["tmdb:movie:7", "movie:7", "series:movie:7", "movie:movie:7"])
        #expect(idForms(["tt1", "tt1"]) == ["tt1", "tmdb:tt1", "series:tt1", "movie:tt1"])
    }

    @Test func seasonAndEpisodeOffAVideoId() {
        #expect(seasonEpisode("tt1", "tt1:2:8") == SeasonEpisode(season: 2, episode: 8))
        #expect(seasonEpisode("kitsu:42", "kitsu:42:8") == SeasonEpisode(season: 1, episode: 8))
        #expect(seasonEpisode("tt1", "tt1") == nil)
        #expect(seasonEpisode("tt1", nil) == nil)
        // Another id of the same title: the last two numbers are the episode's.
        #expect(seasonEpisode("tt1", "tmdb:9:3:4") == SeasonEpisode(season: 3, episode: 4))
    }

    @Test func idsAreComparedByTheirCharactersNotTheirLookOfThem() {
        // "é" composed and decomposed are one string to Swift and two to Kotlin.
        #expect(!"tt\u{e9}".startsWith("tte\u{301}"))
        #expect("tmdb:é".removePrefix("tmdb:") == "é")
    }
}
