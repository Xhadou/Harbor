import Foundation
@testable import HarborKit
import Testing
@testable import HarborUI

/// Trakt and Simkl know a place as a part of the video only.
@MainActor
struct GuessedPlaceTests {
    @Test func aTrackersPlaceIsAPartOfTheVideo() throws {
        Household.ownFolder()
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9", "HARBOR_DEV_LANGUAGE": "en"], store: MemoryStore(), secrets: MemoryStore())
        app.settings = ["resumePlayback": true]
        let paused = try JSON(parsing: #"[{"id":7,"progress":50,"paused_at":"2026-12-01T10:00:00.000Z","episode":{"season":1,"number":4},"show":{"title":"A","ids":{"imdb":"tt2"}}}]"#)
        let place = try #require(TrackerPlaces.trakt(paused).first)
        var item = ContinueItem(place.item)
        item.from = place.from
        app.home.continueWatching = [item]
        func play(_ video: String) -> PlaybackRequest { PlaybackRequest(atHome: item.title, meta: nil, videoId: video, startMs: app.resumeMs(item.title, videoId: video)) }
        let r = play("tt2:1:4"), ms = try #require(r.startMs)
        #expect(app.guessedShare(r, at: ms) == 0.5)
        // Another place of it, and another episode.
        #expect(app.guessedShare(r, at: ms + 60_000) == nil && play("tt2:1:5").startMs == nil && app.guessedShare(play("tt2:1:5"), at: ms) == nil)
        // PublicMetaDB was told the time itself, and what was watched here is to the second.
        for from in [TrackerPlace.publicMeta, nil] {
            app.home.continueWatching[0].from = from
            #expect(app.guessedShare(r, at: ms) == nil)
        }
    }
}
