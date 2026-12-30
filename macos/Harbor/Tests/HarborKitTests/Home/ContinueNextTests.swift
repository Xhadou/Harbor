import Foundation
import Testing
@testable import HarborKit

struct ContinueNextTests {
    private func clock(_ zone: String = "UTC", _ at: Int = isoMs("2026-12-20T12:00:00.000Z")) -> BrowseClock { BrowseClock(now: { at }, zone: TimeZone(identifier: zone)!) }
    private func video(_ s: Int, _ e: Int, _ day: String? = "2026-01-01") -> Video { Video(id: "tt1:\(s):\(e)", season: s, episode: e, released: day.map { "\($0)T00:00:00.000Z" }) }
    private func at(_ s: Int, _ e: Int) -> LibItem { LibItem(id: "tt1", name: "Show", type: "series", state: LibState(timeOffset: 99, duration: 100, videoId: "tt1:\(s):\(e)", season: s, episode: e)) }
    private func rules(_ s: JSON.Object = [:]) -> ContinueRules { ContinueRules(settings: s, apart: false) }

    @Test func theCardMovesOnToTheNextEpisodeNotWatchedOrHidden() {
        let list = [video(1, 1), video(1, 2), video(1, 3), video(1, 4)]
        #expect(rules().after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .moves(list[1]))
        #expect(rules().after(at(1, 1), episodes: list, watched: ["1:1", "1:2"], hidden: ["1:3"], clock: clock(), anime: false) == .moves(list[3]))
    }

    @Test func stremiosZerosDontLookForTheNextAmongTheSpecials() throws {
        let item = try #require(LibItem(json: try JSON(parsing: #"{"_id":"tt1","type":"series","state":{"timeOffset":99,"duration":100,"video_id":"tt1:1:1","season":0,"episode":0}}"#)))
        let list = [video(0, 1), video(0, 2), video(1, 1), video(1, 2)]
        #expect(rules().after(item, episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .moves(list[3]))
    }

    @Test func caughtUpItLeavesOrCountsDown() {
        let list = [video(1, 1), video(1, 2, "2026-12-25")]
        #expect(rules().after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .leaves)
        #expect(rules(["animeCwEnd": "timer"]).after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .waits(list[1]))
        #expect(rules(["cwHideCaughtUp": false]).after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .stays)
        #expect(rules().after(at(1, 2), episodes: list, watched: ["1:1", "1:2"], clock: clock(), anime: false) == .leaves)
        #expect(rules(["animeCwEnd": "timer", "cwHideCaughtUp": false]).after(at(1, 2), episodes: list, watched: ["1:1", "1:2"], clock: clock(), anime: false) == .waits(nil))
    }

    @Test func aDateAloneIsTheDayHere() {
        // 25 December begins in New York at five in the morning UTC, and in Tokyo at three the afternoon before.
        let list = [video(1, 1), video(1, 2, "2026-12-25")]
        func next(_ now: String, _ zone: String) -> AfterEpisode { rules().after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(zone, isoMs(now)), anime: false) }
        #expect(next("2026-12-25T04:59:00.000Z", "America/New_York") == .leaves && next("2026-12-25T05:00:00.000Z", "America/New_York") == .moves(list[1]))
        #expect(next("2026-12-24T14:59:00.000Z", "Asia/Tokyo") == .leaves && next("2026-12-24T15:00:00.000Z", "Asia/Tokyo") == .moves(list[1]))
    }

    @Test func aSeasonWithoutADateIsNoNextEpisode() {
        let list = [video(1, 1), video(2, 1, nil)]
        #expect(rules(["animeCwEnd": "timer"]).after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: false) == .leaves)
    }

    @Test func anAnimeEpisodeWithoutADateIsOutWhereALaterOneIs() {
        let list = [video(1, 1), video(1, 2, nil), video(1, 3)]
        #expect(rules().after(at(1, 1), episodes: list, watched: ["1:1"], clock: clock(), anime: true) == .moves(list[1]))
        #expect(rules().after(at(1, 1), episodes: [list[0], list[1]], watched: ["1:1"], clock: clock(), anime: true) == .leaves)
    }

    @Test func nothingSharedFeedsAPrivateRow() {
        let s: JSON.Object = ["cwSources": ["trakt": true, "simkl": true, "library": false], "cwClearProviderProgress": true]
        let open = ContinueRules(settings: s, apart: false), apart = ContinueRules(settings: s, apart: true)
        #expect(open.trackers == [.trakt, .simkl] && !open.library && open.clearsTrackers && open.downloads)
        #expect(apart.trackers.isEmpty && apart.library && !apart.clearsTrackers)
        #expect(rules().trackers.isEmpty && rules().advances && rules().hidesCaughtUp && !rules().counts)
    }

    @Test func traktsPlacesAreReadAndCleaned() throws {
        let j = try JSON(parsing: #"""
        [{"id":7,"progress":40,"paused_at":"2026-12-19T00:00:00.000Z","type":"episode","show":{"title":"S","ids":{"imdb":"tt5","tmdb":9}},"episode":{"season":1,"number":2}},
         {"id":8,"progress":0,"movie":{"title":"M","ids":{"imdb":"tt6"}}},
         {"id":9,"progress":50,"movie":{"title":"N","ids":{"tmdb":11}}}]
        """#)
        let p = TrackerPlaces.trakt(j)
        #expect(p.map(\.item.id) == ["tt5", "tmdb:movie:11"])
        #expect(p[0].item.state?.videoId == "tt5:1:2" && p[0].place == "7" && p[0].alternates == ["tmdb:tv:9"])
        #expect(p[0].item.state?.timeOffset == 1_056_000)
    }

    @Test func simklsAnimeKeepsItsOwnNumbering() throws {
        let j = try JSON(parsing: #"""
        [{"id":1,"progress":30,"anime":{"title":"A","ids":{"mal":21}},"episode":{"number":4}},
         {"id":2,"progress":30,"anime":{"title":"B","ids":{"imdb":"tt7"}},"episode":{"number":4}},
         {"id":3,"progress":30,"anime":{"title":"C","ids":{"imdb":"tt8"}},"episode":{"tvdb_season":2,"tvdb_number":1}},
         {"id":4,"progress":99,"movie":{"title":"D","ids":{"imdb":"tt9"}}}]
        """#)
        let p = TrackerPlaces.simkl(j)
        #expect(p.map(\.item.id) == ["mal:21", "tt8"])
        #expect(p[0].item.state?.season == 1 && p[0].item.state?.episode == 4 && p[0].anime)
        #expect(p[1].item.state?.videoId == "tt8:2:1")
    }

    @Test func theNewerPlaceCountsAndADismissedOneStaysAway() {
        func item(_ id: String, _ day: String, _ episode: Int = 1) -> LibItem {
            LibItem(id: id, name: id, type: "series", mtime: "2026-12-\(day)T00:00:00.000Z", state: LibState(timeOffset: 10, duration: 100, videoId: "\(id):1:\(episode)", season: 1, episode: episode))
        }
        let own = [item("tt1", "10"), item("tt2", "12")]
        let there = [TrackerPlace(item: item("tt1", "15", 3), tracker: .trakt), TrackerPlace(item: item("tt2", "02"), tracker: .trakt), TrackerPlace(item: item("tt3", "14"), tracker: .trakt)]
        let all = TrackerPlaces.merged(own, there, gone: [:]) { _ in false }
        #expect(all.map(\.item.id) == ["tt1", "tt3", "tt2"])
        #expect(all[0].item.state?.episode == 3 && all[0].from != nil && all[2].from == nil)
        let less = TrackerPlaces.merged(own, there, gone: ["tt3": isoMs("2026-12-16T00:00:00.000Z")]) { _ in false }
        #expect(less.map(\.item.id) == ["tt1", "tt2"])
        let store = MemoryStore()
        TrackerDismissals(store, profile: "p").add(["tt3"], now: 5)
        #expect(TrackerDismissals(store, profile: "p").all == ["tt3": 5] && TrackerDismissals(store, profile: "q").all.isEmpty)
    }

    @Test func framesAreKeptPerProfileForTheirDays() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "frames-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let f = KeptFrames(folder: folder), key = KeptFrames.key(profile: "a", title: "tt1")
        f.keep(key, Data([1]), now: 1_000)
        let first = try #require(f.file(key))
        #expect(!f.isDue(key, now: 2_000) && f.isDue(key, now: 400_000))
        f.keep(key, Data([2]), now: 400_000)
        #expect(f.file(key) != first && !FileManager.default.fileExists(atPath: first.path))
        #expect(KeptFrames(folder: folder).file(key) == f.file(key))
        #expect(f.file(KeptFrames.key(profile: "b", title: "tt1")) == nil)
        f.tidy(days: 7, now: 400_000 + 8 * 86_400_000)
        #expect(f.count == 0)
        for i in 0..<90 { f.keep("k\(i)", Data([3]), now: i) }
        #expect(f.count == KeptFrames.most && f.file("k0") == nil)
        #expect(!KeptFrames.worthTaking(atMs: 98, of: 100) && KeptFrames.worthTaking(atMs: 50, of: 100))
    }
}

struct CuratedHomeTests {
    @Test func anAddonsRowNamedLikeHomesOwnIsLeftOut() {
        let cats = [("a", "Popular Movies", "movie"), ("b", "Popular", "series"), ("c", "Netflix Movies", "movie"), ("d", "Netflix", "movie")].map { (key: $0.0, name: $0.1, type: $0.2) }
        #expect(CuratedHome.fresh(cats, beside: [("Popular Movies", "movie")]) == ["b", "c"])
    }

    @Test func noTitleStandsInTwoRows() {
        let rows = [["1", "2", "3", "4", "5"], ["1", "2", "6", "7", "8", "9"], ["1", "2", "3", "4"], ["1", "9"]]
        let out = CuratedHome.apart(rows, id: { $0 }, whole: { $0.count == 2 }) { r, seen in r.filter { !seen.contains($0) } }
        #expect(out == [["1", "2", "3", "4", "5"], ["6", "7", "8", "9"], ["1", "9"]])
    }

    @Test func arrangingKeepsWhatItDoesNotKnow() {
        let doc: JSON.Object = ["order": ["a", "b", "c"], "customSources": [["id": "x"]], "cwTop": true]
        let moved = HomeArrangement.place(doc, "c", at: "a", among: ["a", "b", "c", "d"])
        #expect(HomeArrangement(moved).order == ["c", "a", "b", "d"])
        let numbered = HomeArrangement.number(moved, "b", true)
        #expect(HomeArrangement(numbered).numerals == ["b"] && HomeArrangement(HomeArrangement.number(numbered, "b", false)).numerals.isEmpty)
        let led = HomeArrangement.feature(numbered, "a")
        #expect(HomeArrangement(led).heroSource == "a" && HomeArrangement(HomeArrangement.feature(led, nil)).heroSource == nil)
        let reset = HomeArrangement.reset(led)
        #expect(HomeArrangement(reset).order.isEmpty && reset["customSources"] == doc["customSources"] && !HomeArrangement(reset).continueFirst)
    }
}
