import Foundation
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

    /// A day alone comes as midnight in Greenwich. It is that day's own midnight here that is waited for.
    @Test(arguments: [("America/New_York", "in 2d 12h", "in 1d 14h"), ("Asia/Tokyo", "in 1d 22h", "in 1d 14h")])
    func anEpisodeIsWaitedForUntilItsDayBeginsHere(zone: String, day: String, moment: String) throws {
        let zone = try #require(TimeZone(identifier: zone)), now = Date(timeIntervalSince1970: Double(isoMs("2026-12-26T17:00:00Z")) / 1000)
        var show = try item("series", "tt1:1:2", 1, 2)
        for airs in ["2026-12-29T00:00:00.000Z", "2026-12-29"] {
            show.airs = airs
            #expect(show.countdown(now: now, zone: zone) == day)
        }
        show.airs = "2026-12-28T07:00:00.000Z"
        #expect(show.countdown(now: now, zone: zone) == moment)
    }

    @MainActor @Test(arguments: ["America/New_York", "Asia/Tokyo"])
    func theDayAnEpisodeComesOutIsTheSameEverywhere(zone: String) throws {
        let ms = isoMs("2026-12-28T17:00:00Z"), clock = BrowseClock(now: { ms }, zone: try #require(TimeZone(identifier: zone)))
        #expect(ReleaseDay.coming("2026-12-30T00:00:00.000Z", clock) == "December 30, 2026")
        #expect(ReleaseDay.coming("2026-12-28T00:00:00.000Z", clock) == nil)
    }
}
