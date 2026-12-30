import Foundation
import Testing
@testable import HarborKit

@Suite struct SourceHistoryTests {
    private func parsed(_ title: String, addon: String = "a", url: String? = nil, group: String? = nil) -> ParsedStream {
        var s = AddonStream(addonId: addon, addonName: addon)
        s.title = title; s.url = url
        if let group { var h = AddonStream.BehaviorHints(); h.bingeGroup = group; s.behaviorHints = h }
        return StreamParser.parse(s)
    }

    @Test func keepsEpisodesTitlesAndSeasonsApart() {
        let clock = TestClock(), store = MemoryStore(), h = SourceHistory(store, now: clock.read)
        let one = parsed("Show.S01E01.1080p.WEB-DL-NTb", url: "https://key.test/secret/1", group: "g1"), two = parsed("Show.S02E01.720p.WEB-DL-FLUX", url: "https://key.test/secret/2", group: "g2")
        h.note(PlayedSource(one), profile: "p", title: "tt1", season: 1, episode: 1, locks: true)
        clock.advance(1000)
        h.note(PlayedSource(two), profile: "p", title: "tt1", season: 2, episode: 1, locks: true)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 1)?.isFile(one) == true)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 2) == nil && h.played(profile: "q", title: "tt1", season: 1, episode: 1) == nil)
        #expect(h.last(profile: "p", title: "tt1")?.bingeGroup == "g2" && h.last(profile: "q", title: "tt1") == nil)
        // A season keeps its own, for the whole Mac.
        #expect(h.season(title: "tt1", 1)?.bingeGroup == "g1" && h.season(title: "tt1", 2)?.bingeGroup == "g2" && h.season(title: "tt1", 3) == nil)
        // No link is kept as it is.
        #expect(!["sources.played.p", "sources.series.p", "sources.seasons"].contains { store.string($0)!.contains("secret") })
        clock.advance(31 * SourceHistory.day)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 1) == nil && h.last(profile: "p", title: "tt1") == nil && h.season(title: "tt1", 1) != nil)
        clock.advance(90 * SourceHistory.day)
        #expect(h.season(title: "tt1", 1) == nil)
    }

    @Test func anAnimeEntryIsOneSeason() {
        let h = SourceHistory(MemoryStore())
        h.note(PlayedSource(parsed("Show - 05 [1080p]", group: "g")), profile: "p", title: "kitsu:7", season: 1, episode: 5, locks: true)
        #expect(h.season(title: "kitsu:7", nil)?.bingeGroup == "g" && h.season(title: "kitsu:7", 4)?.bingeGroup == "g")
        h.note(PlayedSource(parsed("Film", url: "https://x.test/1")), profile: "p", title: "tt2", season: nil, episode: nil, locks: true)
        #expect(h.played(profile: "p", title: "tt2", season: nil, episode: nil) != nil && h.season(title: "tt2", nil) == nil)
    }

    @Test func aPlaceholderIsNotGoneBackTo() {
        let store = MemoryStore(), h = SourceHistory(store), one = parsed("Show.S01E01.1080p", url: "https://x.test/1"), two = parsed("Show.S01E01.720p", url: "https://x.test/2")
        h.note(PlayedSource(one), profile: "p", title: "tt1", season: 1, episode: 1, locks: false)
        h.drop(two, profile: "p", title: "tt1", season: 1, episode: 1)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 1) != nil && h.season(title: "tt1", 1) == nil)
        h.drop(one, profile: "p", title: "tt1", season: 1, episode: 1)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 1) == nil)
        h.note(PlayedSource(one), profile: "p", title: "tt1", season: 1, episode: 1, locks: false)
        h.forget("p")
        #expect(store.string("sources.played.p") == nil && store.string("sources.series.p") == nil)
    }

    @Test func keepsTheNewestTwoHundred() {
        let clock = TestClock(), h = SourceHistory(MemoryStore(), now: clock.read)
        for i in 0..<205 { clock.advance(1); h.note(PlayedSource(parsed("Film \(i)", url: "https://x.test/\(i)")), profile: "p", title: "tt\(i)", season: nil, episode: nil, locks: false) }
        #expect(h.played(profile: "p", title: "tt4", season: nil, episode: nil) == nil && h.played(profile: "p", title: "tt5", season: nil, episode: nil) != nil)
    }

    @Test func aShelfOfTheLastSearches() {
        let clock = TestClock(), q = SourceQuestion(type: "movie", ids: ["tt1"]), addon = Addon(base: "https://a.test", name: "A", resources: [])
        var shelf = SourceShelf(now: clock.read), choices = StreamChoices()
        let terms = SourceShelf.Terms(q, addons: [addon], services: [], choices: choices), stream = parsed("x", url: "https://x.test").stream
        func kept(_ n: Int) -> SourceShelf.Kept { .init(streams: [0: Array(repeating: stream, count: n)], services: SourceServices(), failures: [], asked: ["a"]) }
        shelf.put(kept(0), for: "a", terms)
        #expect(shelf.get("a", terms) == nil)
        shelf.put(kept(2), for: "a", terms)
        #expect(shelf.get("a", terms)?.streams[0]?.count == 2)
        // Another addon, service or order is another search.
        #expect(shelf.get("a", .init(q, addons: [addon, addon], services: [], choices: choices)) == nil && shelf.get("a", .init(q, addons: [addon], services: [.rd], choices: choices)) == nil)
        choices.priority = ["a"]
        #expect(shelf.get("a", .init(q, addons: [addon], services: [], choices: choices)) == nil)
        clock.advance(30 * 60 * 1000 + 1)
        #expect(shelf.get("a", terms) == nil)
        for i in 0..<81 { clock.advance(1); shelf.put(kept(1), for: "\(i)", terms) }
        #expect(shelf.get("0", terms) == nil && shelf.get("1", terms) != nil)
        shelf.drop("1")
        #expect(shelf.get("1", terms) == nil)
    }

    @Test func aStandInLeavesTheShowItsSource() {
        let h = SourceHistory(MemoryStore()), mine = PlayedSource(parsed("Show S01E01 [1080p]", group: "mine")), other = PlayedSource(parsed("Show S01E02 [1080p]", group: "other"))
        h.note(mine, profile: "p", title: "tt1", season: 1, episode: 1, locks: true)
        h.note(other, profile: "p", title: "tt1", season: 1, episode: 2, locks: true, standsIn: true)
        #expect(h.played(profile: "p", title: "tt1", season: 1, episode: 2)?.bingeGroup == "other")
        #expect(h.last(profile: "p", title: "tt1")?.bingeGroup == "mine" && h.season(title: "tt1", 1)?.bingeGroup == "mine")
    }
}
