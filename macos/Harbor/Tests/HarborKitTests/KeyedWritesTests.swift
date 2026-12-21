import Testing
@testable import HarborKit

/// The sealed-section edits and the private Continue Watching read, as the Mac's keyed stores define them.
struct KeyedWritesTests {
    private let day = 24 * 60 * 60 * 1000
    private let hour = 3_600_000

    private func items(_ store: JSON?) -> JSON.Object { store!.object!["items"]!.object! }
    private func gone(_ store: JSON?) -> JSON.Object { store!.object!["gone"]!.object! }
    private func at(_ o: JSON.Object, _ key: String) -> Int? { o[key]!.object!["t"]!.int }

    // MARK: keyedWith

    @Test func anEntryIsWrittenWithItsTimeAndValueAndLeavesNoRemoval() {
        let first = keyedWith(nil, key: "a", t: 10, value: ["x": 1])
        #expect(at(items(first), "a") == 10)
        #expect(items(first)["a"]!.object!["v"]!.object!["x"] == JSON(1))
        #expect(gone(first).isEmpty)
    }

    @Test func aSetEntryCarriesOnlyItsTime() {
        let s = keyedWith(nil, key: "a", t: 10, value: .object(JSON.Object()), set: true)
        #expect(items(s)["a"]!.object!["v"] == nil)
    }

    @Test func aRemovalDropsTheEntryAndRecordsWhen() {
        let s = keyedWith(keyedWith(nil, key: "a", t: 10, value: "v"), key: "a", t: 20, value: nil)
        #expect(items(s).isEmpty)
        #expect(gone(s)["a"] == JSON(20))
    }

    @Test func writingAgainTakesTheRemovalRecordBack() {
        let removed = keyedWith(keyedWith(nil, key: "a", t: 10, value: "v"), key: "a", t: 20, value: nil)
        let back = keyedWith(removed, key: "a", t: 30, value: "v")
        #expect(gone(back).isEmpty)
        #expect(at(items(back), "a") == 30)
    }

    @Test func otherKeysAreLeftAsTheyWere() {
        let s = keyedWith(keyedWith(nil, key: "a", t: 10, value: "v"), key: "b", t: 20, value: nil)
        #expect(at(items(s), "a") == 10)
        #expect(gone(s)["b"] == JSON(20))
    }

    // MARK: the write maps

    private func edit(_ f: (inout JSON.Object) -> Void, from: JSON.Object = JSON.Object()) -> JSON.Object {
        var m = from
        f(&m)
        return m
    }

    @Test func anEpisodeMarkedWatchedJoinsTheSetAndLeavesTheUnwatchedOnes() {
        let before = edit { editUnwatched(&$0, id: "tt1", season: 2, episode: 3, t: 5) }
        let m = edit({ editWatched(&$0, id: "tt1", season: 2, episode: 3, t: 9) }, from: before)
        #expect(at(items(m["episodes"]), "tt1|2|3") == 9)
        #expect(items(m["episodes"])["tt1|2|3"]!.object!["v"] == nil)
        #expect(items(m["unwatched"]).isEmpty)
        #expect(gone(m["unwatched"])["tt1|2|3"] == JSON(9))
        #expect(gone(m["unwatchedAt"])["tt1|2|3"] == JSON(9))
        #expect(m["movies"] == nil)
    }

    @Test func aFilmMarkedWatchedJoinsTheMovies() {
        let m = edit { editWatched(&$0, id: "tt9", season: nil, episode: nil, t: 7) }
        #expect(at(items(m["movies"]), "tt9") == 7)
        #expect(m["episodes"] == nil)
    }

    @Test func anEpisodeMarkedUnwatchedMovesToTheUnwatchedSetWithItsTime() {
        let before = edit { editWatched(&$0, id: "tt1", season: 1, episode: 4, t: 5) }
        let m = edit({ editUnwatched(&$0, id: "tt1", season: 1, episode: 4, t: 9) }, from: before)
        #expect(items(m["episodes"]).isEmpty)
        #expect(gone(m["episodes"])["tt1|1|4"] == JSON(9))
        #expect(at(items(m["unwatched"]), "tt1|1|4") == 9)
        #expect(items(m["unwatchedAt"])["tt1|1|4"]!.object!["v"] == JSON(9))
        #expect(gone(m["watchedAt"])["tt1|1|4"] == JSON(9))
    }

    @Test func aFilmMarkedUnwatchedLeavesBothOfItsSets() {
        let before = edit { editWatched(&$0, id: "tt9", season: nil, episode: nil, t: 5) }
        let m = edit({ editUnwatched(&$0, id: "tt9", season: nil, episode: nil, t: 9) }, from: before)
        #expect(items(m["movies"]).isEmpty)
        #expect(gone(m["movies"])["tt9"] == JSON(9))
        #expect(items(m["flags"]).isEmpty)
        #expect(gone(m["flags"])["tt9"] == JSON(9))
    }

    @Test func aFinishedFilmLeavesContinueWatchingAndItsResumePoint() {
        let cw: JSON.Object = ["id": "tt9"]
        let resume: JSON.Object = ["ms": 5]
        let playing = edit { editWatching(&$0, id: "tt9", cw: cw, resumeKey: "tt9", resume: resume, finishedMovie: false, t: 5) }
        #expect(at(items(playing["cw"]), "tt9") == 5)
        #expect(items(playing["cw"])["tt9"]!.object!["v"] == .object(cw))
        let done = edit({ editWatching(&$0, id: "tt9", cw: cw, resumeKey: "tt9", resume: resume, finishedMovie: true, t: 9) }, from: playing)
        #expect(items(done["cw"]).isEmpty)
        #expect(items(done["resume"]).isEmpty)
        #expect(gone(done["cw"])["tt9"] == JSON(9))
        #expect(gone(done["resume"])["tt9"] == JSON(9))
    }

    @Test func aDismissalCarriesItsTimeAndTheVideo() {
        let m = edit { editDismissed(&$0, ids: ["tt1", "tt2"], videoId: "tt1:1:2", t: 8) }
        let d = items(m["dismissed"])
        #expect(Set(d.keys) == ["tt1", "tt2"])
        #expect(d["tt1"]!.object!["v"]!.object!["t"] == JSON(8))
        #expect(d["tt1"]!.object!["v"]!.object!["v"] == "tt1:1:2")
    }

    @Test func ownershipPutsEachTitleInOrOutWithItsTime() {
        let m = edit { editOwnership(&$0, ids: ["tt1"], on: true, t: 4) }
        let out = edit({ editOwnership(&$0, ids: ["tt1", "tt2"], on: false, t: 6) }, from: m)
        let o = items(out["owners"])
        #expect(o["tt1"]!.object!["v"]!.object!["on"] == .bool(false))
        #expect(at(o, "tt1") == 6)
        #expect(Set(o.keys) == ["tt1", "tt2"])
    }

    // MARK: removal records age

    private func storeWithGone(_ gone: [(String, Int)]) -> JSON {
        var g = JSON.Object()
        for (k, t) in gone { g[k] = JSON(t) }
        return ["items": .object(JSON.Object()), "gone": .object(g)]
    }

    @Test func removalRecordsOlderThanNinetyDaysAreDropped() {
        let now = 200 * day
        let p: JSON.Object = ["cw": storeWithGone([("old", now - 91 * day), ("edge", now - 90 * day), ("new", now - day)])]
        let g = gone(pruneRemovals(p, now: now)["cw"])
        #expect(Set(g.keys) == ["edge", "new"])
    }

    @Test func onlyTheNewestFiveThousandRemovalRecordsStay() {
        let now = 200 * day
        let many = (0..<goneMax + 20).map { ("k\($0)", now - 1_000 - $0) }
        let g = gone(pruneRemovals(["cw": storeWithGone(many)], now: now)["cw"])
        #expect(g.count == goneMax)
        #expect(g.keys.contains("k0"))
        #expect(!g.keys.contains("k\(goneMax + 19)"))
    }

    @Test func pruningLeavesEntriesAndOtherFieldsAlone() {
        let now = 200 * day
        let store: JSON = [
            "items": ["a": ["t": 1]],
            "gone": ["x": JSON(now - 100 * day)],
        ]
        let p: JSON.Object = ["cw": store, "note": "keep"]
        let out = pruneRemovals(p, now: now)
        #expect(store["items"] == out["cw"]!.object!["items"])
        #expect(out["note"] == "keep")
    }

    @Test func aPayloadWithNothingToAgeIsReturnedAsItWas() {
        let now = 200 * day
        let p: JSON.Object = ["cw": storeWithGone([("a", now - day)])]
        #expect(p == pruneRemovals(p, now: now))
    }

    // MARK: what a sealed write sends

    private func entries(_ n: Int) -> JSON {
        var o = JSON.Object()
        for i in 0..<n { o["k\(i)"] = ["t": JSON(i + 1), "v": .string(String(repeating: "x", count: 50))] }
        return .object(o)
    }
    private let size: (JSON.Object) -> Int = { JSON.object($0).serialized.utf8.count }

    @Test func aWriteAgesRemovalRecordsBeforeTrimming() {
        let now = 200 * day
        let store: JSON = ["items": entries(10), "gone": ["stale": JSON(now - 91 * day), "fresh": JSON(now - day)]]
        let p: JSON.Object = ["cw": store]
        // Fits only once the stale record is gone: the entries must all survive that.
        let budget = size(pruneRemovals(p, now: now))
        let fit = fitForSend(p, now: now, budget: budget, sizeOf: size)!
        #expect(fit.dropped == 0)
        #expect(Set(gone(fit.payload["cw"]).keys) == ["fresh"])
        #expect(items(fit.payload["cw"]).count == 10)
    }

    @Test func aWriteKeepsOnlyTheNewestFiveThousandRemovalRecords() {
        let now = 200 * day
        let many = (0..<goneMax + 20).map { ("k\($0)", now - 1_000 - $0) }
        let fit = fitForSend(["cw": storeWithGone(many)], now: now, budget: Int(Int32.max), sizeOf: size)!
        let g = gone(fit.payload["cw"])
        #expect(g.count == goneMax)
        #expect(g.keys.contains("k0"))
        #expect(!g.keys.contains("k\(goneMax + 19)"))
    }

    @Test func aWriteStillTrimsTheOldestEntriesAfterAgeing() {
        let now = 200 * day
        let store: JSON = ["items": entries(40), "gone": ["stale": JSON(now - 91 * day), "fresh": JSON(now - day)]]
        let p: JSON.Object = ["cw": store]
        let budget = size(pruneRemovals(p, now: now)) / 2
        let fit = fitForSend(p, now: now, budget: budget, sizeOf: size)!
        #expect(fit.dropped > 0)
        #expect(size(fit.payload) <= budget)
        let kept = items(fit.payload["cw"])
        #expect(kept.keys.contains("k39"))
        #expect(!kept.keys.contains("k0"))
        #expect(Set(gone(fit.payload["cw"]).keys) == ["fresh"])
    }

    @Test func aWriteThatCannotFitIsRefused() {
        let p: JSON.Object = ["cw": storeWithGone([])]
        #expect(fitForSend(p, now: 200 * day, budget: 1, sizeOf: size) == nil)
    }

    // MARK: the 90 / 92 percent rules

    @Test func anEpisodeStaysUntilNinetyTwoPercent() {
        #expect(!episodeDoneWith(timeOffset: Int(Double(hour) * 0.91), duration: hour))
        #expect(episodeDoneWith(timeOffset: Int(Double(hour) * 0.92), duration: hour))
        #expect(episodeDoneWith(timeOffset: Int(Double(hour) * 0.99), duration: hour))
        #expect(!episodeDoneWith(timeOffset: 60_000, duration: 0))
    }

    private func entry(_ id: String, _ type: String, _ pos: Int, _ dur: Int, _ t: Int) -> JSON {
        [
            "t": JSON(t),
            "v": ["id": .string(id), "type": .string(type), "name": .string("Name \(id)"), "positionMs": JSON(pos), "durationMs": JSON(dur), "t": JSON(t)],
        ]
    }

    private func watching(_ e: [(String, JSON)], dismissed: [(String, Int)] = []) -> JSON {
        var cw = JSON.Object()
        for (k, v) in e { cw[k] = v }
        var d = JSON.Object()
        for (k, t) in dismissed { d[k] = ["t": JSON(t)] }
        return [
            "cw": ["items": .object(cw), "gone": .object(JSON.Object())],
            "dismissed": ["items": .object(d), "gone": .object(JSON.Object())],
        ]
    }

    private func marks(_ films: [(String, Int)]) -> JSON {
        var o = JSON.Object()
        for (k, t) in films { o[k] = ["t": JSON(t)] }
        return ["movies": ["items": .object(o), "gone": .object(JSON.Object())]]
    }

    private func ids(_ w: JSON, _ m: JSON? = nil) -> [String] { privateContinueOf(w) { m }.map(\.id) }
    private func fraction(_ f: Double) -> Int { Int(Double(hour) * f) }

    @Test func anEpisodeAtNinetyOnePercentIsKeptAndAtNinetyTwoIsGone() {
        let w = watching([("a", entry("a", "series", fraction(0.91), hour, 5)), ("b", entry("b", "series", fraction(0.92), hour, 5))])
        #expect(ids(w) == ["a"])
    }

    @Test func aFilmIsGoneFromNinetyPercent() {
        let w = watching([("a", entry("a", "movie", fraction(0.89), hour, 5)), ("b", entry("b", "movie", fraction(0.9), hour, 5))])
        #expect(ids(w) == ["a"])
    }

    @Test func aFilmMarkedWatchedAfterItsLastPlayIsGoneEvenWithLittleProgress() {
        let w = watching([("a", entry("a", "movie", fraction(0.3), hour, 5))])
        #expect(ids(w, marks([("a", 9)])) == [])
    }

    @Test func aFilmPlayedAgainAfterTheMarkIsKept() {
        let w = watching([("a", entry("a", "movie", fraction(0.3), hour, 20))])
        #expect(ids(w, marks([("a", 9)])) == ["a"])
    }

    @Test func aFilmMarkedWatchedBetweenSeventyAndNinetyStays() {
        let w = watching([("a", entry("a", "movie", fraction(0.8), hour, 5))])
        #expect(ids(w, marks([("a", 9)])) == ["a"])
    }

    @Test func theMarksAreOpenedOnlyWhenAFilmNeedsThem() {
        nonisolated(unsafe) var opened = 0
        let onlyEpisodes = watching([("a", entry("a", "series", hour / 2, hour, 5))])
        #expect(privateContinueOf(onlyEpisodes) { opened += 1; return nil }.map(\.id) == ["a"])
        #expect(opened == 0)
        let film = watching([("f", entry("f", "movie", hour / 2, hour, 5)), ("g", entry("g", "movie", hour / 3, hour, 6))])
        _ = privateContinueOf(film) { opened += 1; return nil }
        #expect(opened == 1)
    }

    @Test func aDismissedTitleIsGoneUntilItIsWatchedAgain() {
        let w = watching(
            [("a", entry("a", "series", hour / 2, hour, 5)), ("b", entry("b", "series", hour / 2, hour, 15))],
            dismissed: [("a", 5), ("b", 10)]
        )
        #expect(ids(w) == ["b"])
    }

    @Test func theNewestComeFirstAndOneCardPerTitle() {
        let w = watching([("a", entry("a", "series", hour / 2, hour, 5)), ("b", entry("b", "series", hour / 2, hour, 9)), ("c", entry("c", "movie", hour / 2, hour, 7))])
        #expect(ids(w) == ["b", "c", "a"])
    }

    @Test func anEntryWithNoPlaceIsNotListed() {
        let w = watching([("a", entry("a", "series", 0, hour, 5))])
        #expect(ids(w) == [])
    }

    @Test func aChosenPointDecidesFilmsAndEpisodesAlike() {
        let at70 = fraction(0.7)
        let w = watching([
            ("a", entry("a", "movie", at70, hour, 5)), ("b", entry("b", "series", at70, hour, 6)), ("kitsu:1", entry("kitsu:1", "series", at70, hour, 7)),
        ])
        func left(_ titles: Double?, _ anime: Double?) -> [String] {
            privateContinueOf(w, point: { animeId($0) ? anime : titles }) { nil }.map(\.id)
        }
        #expect(left(nil, nil) == ["kitsu:1", "b", "a"])
        #expect(left(0.7, nil) == ["kitsu:1"])
        #expect(left(0.75, 0.6) == ["b", "a"])
        // The whole way: only the very end takes them off.
        #expect(left(1.0, 1.0) == ["kitsu:1", "b", "a"])
        // The last place is still known once it is off the row.
        #expect(privatePlacesOf(w).map(\.id) == ["kitsu:1", "b", "a"])
    }

    // MARK: addons and titles of a profile without a Stremio login

    @Test func addonsAreKeptInOrderAndOnlyChangedOnesAreWritten() {
        let a = AddonEntry(url: "https://a/manifest.json", id: "a", name: "A", order: 1)
        let b = AddonEntry(url: "https://b/manifest.json", id: "b", name: "B", order: 0)
        var next = JSON.Object()
        editAddons(&next, before: [], after: [a, b], t: 5)
        #expect(addonsOf(.object(next)) == [b, a])
        editAddons(&next, before: [a, b], after: [b], t: 9)
        #expect(addonsOf(.object(next)) == [b])
        #expect(gone(next["addons"])[a.url] == JSON(9))
        // nothing differs, nothing is written
        let before = next
        editAddons(&next, before: [b], after: [b], t: 20)
        #expect(next == before)
    }

    @Test func aTitleIsKeptUnderItsImdbIdAndTakenOffUnderEveryForm() {
        let m = Meta(id: "kitsu:7", type: "series", name: "Show", poster: "p", imdbId: "tt77")
        var next = JSON.Object()
        editTitle(&next, meta: m, forms: ["kitsu:7", "tt77"], on: true, t: 5)
        let kept = titlesOf(.object(next))
        #expect(kept.count == 1)
        #expect(kept[0].item.id == "tt77")
        #expect(kept[0].item.type == "series")
        #expect(kept[0].item.mtime == "1970-01-01T00:00:00.005Z")
        #expect(kept[0].forms == ["tt77", "kitsu:7"])
        let again = next
        editTitle(&next, meta: m, forms: ["tt77"], on: true, t: 9)
        #expect(next == again)
        editTitle(&next, meta: m, forms: ["tt77"], on: false, t: 12)
        #expect(titlesOf(.object(next)).isEmpty)
        #expect(gone(next["titles"])["kitsu:7"] == JSON(12))
    }

    @Test func carriedItemsLeaveTheKeptLists() {
        var next = JSON.Object()
        editTitle(&next, meta: Meta(id: "tt1", type: "movie", name: "Film"), forms: ["tt1"], on: true, t: 5)
        editCarried(&next, titles: ["tt1", "tt2"], addons: ["https://a/manifest.json"], t: 8)
        #expect(titlesOf(.object(next)).isEmpty)
        #expect(gone(next["titles"])["tt1"] == JSON(8))
        #expect(gone(next["titles"])["tt2"] == nil)
        #expect(gone(next["addons"])["https://a/manifest.json"] == JSON(8))
    }
}
