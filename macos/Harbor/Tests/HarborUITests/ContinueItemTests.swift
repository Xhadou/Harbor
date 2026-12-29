import HarborKit
import Testing
@testable import HarborUI

struct ContinueItemTests {
    private func item(_ type: String, _ video: String, _ season: Int, _ episode: Int) throws -> ContinueItem {
        ContinueItem(try #require(LibItem(json: ["_id": "tt1", "name": "T", "type": .string(type), "state": ["video_id": .string(video), "season": JSON(season), "episode": JSON(episode)]])))
    }

    @Test func aFilmHasNoEpisode() throws {
        let film = try item("movie", "tt1", 0, 0)
        #expect(film.season == nil && film.episode == nil)
    }

    @Test func aShowsPlaceComesFromItsVideoWhereStremioWroteZeros() throws {
        let show = try item("series", "tt1:2:1", 0, 0), special = try item("series", "tt1:0:3", 0, 3)
        #expect(show.season == 2 && show.episode == 1)
        #expect(special.season == 0 && special.episode == 3)
    }
}
