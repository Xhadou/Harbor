import Testing
@testable import HarborKit

/// When something counts as watched, and that nothing moves until someone chooses.
struct WatchedPointTests {
    private let hour = 3_600_000
    private func at(_ share: Double) -> Int { Num.javaRound(Double(hour) * share) }

    @Test func onlyARealNumberIsAChoice() {
        #expect(watchedPercent(nil) == nil)
        #expect(watchedPercent(.null) == nil)
        #expect(watchedPercent(.string("80")) == nil)
        #expect(watchedPercent(.bool(true)) == nil)
        #expect(watchedPercent(80) == 80.0)
        #expect(watchedPercent(10) == 50.0)
        #expect(watchedPercent(140) == 100.0)
        #expect(watchedPercent(.number("1e999")) == nil)
    }

    @Test func filmsAndAnimeAreChosenApart() {
        let p = WatchedPoints(settings: ["nonAnimeWatchedThreshold": 95, "animeWatchedThreshold": .null])
        #expect(p.chosen)
        #expect(abs(p.of(anime: false)! - 0.95) < 1e-9)
        #expect(p.of(anime: true) == nil)
        #expect(!WatchedPoints(settings: unchosen).chosen)
        #expect(!WatchedPoints(settings: nil).chosen)
    }

    // The Mac's defaults carry both as null (MacDefaults in the TV app, made from settings/defaults.ts).
    private let unchosen: JSON.Object = ["animeWatchedThreshold": .null, "nonAnimeWatchedThreshold": .null, "region": "US"]

    @Test func withoutAChoiceEveryMarkIsWhereItWas() {
        #expect(!countsAsWatched(offsetMs: at(0.7), durationMs: hour, point: nil))
        #expect(countsAsWatched(offsetMs: at(0.71), durationMs: hour, point: nil))
        #expect(!positionFinished(timeOffset: at(0.89), duration: hour, point: nil))
        #expect(positionFinished(timeOffset: at(0.9), duration: hour, point: nil))
        #expect(!pastPoint(LibState(timeOffset: at(0.99), duration: hour), point: nil))
        #expect(!countsAsWatched(offsetMs: at(0.9), durationMs: 0, point: nil))
    }

    @Test(arguments: watchedPoints)
    func aChoiceIsTheOneMarkForAll(percent: Int) {
        let point = Double(percent) / 100.0
        let short = at(point - 0.01), past = at(point)
        #expect(!countsAsWatched(offsetMs: short, durationMs: hour, point: point))
        #expect(countsAsWatched(offsetMs: past, durationMs: hour, point: point))
        #expect(!positionFinished(timeOffset: short, duration: hour, point: point))
        #expect(positionFinished(timeOffset: past, duration: hour, point: point))
        #expect(!episodeDoneWith(timeOffset: short, duration: hour, point: point))
        #expect(episodeDoneWith(timeOffset: past, duration: hour, point: point))
        for type in ["movie", "series"] {
            func item(_ pos: Int) -> LibItem { LibItem(id: "tt1", name: "T", type: type, state: LibState(timeOffset: pos, duration: hour)) }
            #expect(item(short).inProgress(point: point), "\(type) at \(percent)")
            #expect(!item(past).inProgress(point: point), "\(type) at \(percent)")
        }
    }

    @Test func aPlaceLeftBeforeTheChoiceIsJudgedByIt() {
        let place = LibState(timeOffset: at(0.6), duration: hour)
        #expect(pastPoint(place, point: 0.5))
        #expect(!pastPoint(place, point: 0.65))
        #expect(!pastPoint(nil, point: 0.5))
    }

    @Test func animeIsKnownByItsIdOrOnceLearned() {
        let store = MemoryStore()
        let anime = AnimeTitles(store)
        for id in ["kitsu:7936", "mal:1:2", "anilist:3", "anidb:4"] { #expect(anime.contains(id), "\(id)") }
        #expect(!anime.contains("tt0388629"))
        #expect(anime.learn(["tt0388629", "tmdb:37854"]))
        #expect(!anime.learn(["tt0388629:1:2"]))
        #expect(!anime.learn(["kitsu:1"]))
        // Its episodes too, and after a restart.
        for id in ["tt0388629:1:2", "tmdb:37854:1:1"] { #expect(AnimeTitles(store).contains(id), "\(id)") }
        #expect(!AnimeTitles(store).contains("tmdb:1"))
    }

    @Test func theKnownTitlesAreKeptToFourHundred() {
        let store = MemoryStore()
        let anime = AnimeTitles(store)
        anime.learn((0..<410).map { "tt\($0)" })
        let again = AnimeTitles(store)
        #expect(!again.contains("tt0") && !again.contains("tt9"))
        #expect(again.contains("tt10") && again.contains("tt409"))
        #expect(store.string("animeTitles")?.split(on: "\n").count == 400)
    }
}
