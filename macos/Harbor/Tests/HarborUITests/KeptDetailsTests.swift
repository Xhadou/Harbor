import Foundation
@testable import HarborKit
import Testing
@testable import HarborUI

/// Details read a little while ago stand for a title that is opened again, and for nothing else.
struct KeptDetailsTests {
    private let question = KeptDetails.Question(profile: "p", type: "movie", id: "tt1", addons: ["http://127.0.0.1"], strict: false, cinemeta: false, settings: ["tmdbLanguage": "en-US"])

    @MainActor @Test func onlyTheSameQuestionSoonAfterIsAnswered() {
        var kept = KeptDetails()
        let now = ContinuousClock.now, film = Meta(id: "tt1", type: "movie", name: "Film")
        kept.put(film, for: question, now: now)
        #expect(kept.get(question, now: now + .seconds(60))?.name == "Film")
        #expect(kept.get(question, now: now + KeptDetails.lasts) == nil)
        var other = question
        other.settings = ["tmdbLanguage": "fr-FR"]
        #expect(kept.get(other, now: now) == nil)
        other = question
        other.profile = "q"
        #expect(kept.get(other, now: now) == nil)
        other = question
        other.addons = []
        #expect(kept.get(other, now: now) == nil)
        kept.clear()
        #expect(kept.get(question, now: now) == nil)
    }

    @MainActor @Test func aShowWithoutEpisodesIsAskedAboutAgainAndTheStoreStaysSmall() {
        var kept = KeptDetails(), show = question
        show.type = "series"
        kept.put(Meta(id: "tt1", type: "series", name: "Show"), for: show)
        #expect(kept.get(show) == nil)
        for i in 0...KeptDetails.most {
            var q = question
            q.id = "tt\(i)"
            kept.put(Meta(id: q.id, type: "movie", name: q.id), for: q)
        }
        var first = question, second = question
        first.id = "tt0"
        second.id = "tt1"
        #expect(kept.get(first) == nil && kept.get(second) != nil)
    }
}

extension Households {
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(2)))
    struct KeptDetailsAppTests {
        private let house = Household()

        @Test func aTitleOpenedAgainIsNotAskedForUntilASettingChanges() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other), asks = Locked(0)
            house.cloud.withLock { $0.also = { r in
                if r.path.hasSuffix("/meta/movie/tt555.json") { asks.withLock { $0 += 1 } }
                return nil
            } }
            let film = TitleRef(id: "tt555", type: "movie", name: "x")
            _ = try await app.meta(film, by: nil, lately: true)
            _ = try await app.meta(film, by: nil, lately: true)
            #expect(asks.withLock { $0 } == 1)
            // Whoever else asks has it from the addon.
            _ = try await app.meta(film)
            #expect(asks.withLock { $0 } == 2)
            app.settings?["tmdbLanguage"] = "fr-FR"
            _ = try await app.meta(film, by: nil, lately: true)
            #expect(asks.withLock { $0 } == 3)
        }
    }
}
