import Foundation
import Testing
@testable import HarborKit

/// Where each episode was left, and changes that wait for a connection.
struct KeptPlacesTests {
    private let e3 = SeasonEpisode(season: 1, episode: 3), e4 = SeasonEpisode(season: 1, episode: 4)

    @Test func everyEpisodeKeepsItsOwnPlace() {
        var b = KeptPlaces()
        b.note(placeKey("tt1", e3), .init(ms: 600_000, t: 10, duration: 2_400_000))
        b.note(placeKey("tt1", e4), .init(ms: 60_000, t: 20))
        #expect(b.place(["tt1"], e3)?.ms == 600_000 && b.place(["tt1"], e4)?.ms == 60_000)
        #expect(b.last(["tt1"])?.at == e4)
        #expect(b.place(["tt1"], e3)?.part(runtimeMin: nil) == 0.25)
        #expect(b.place(["tt1"], e4)?.part(runtimeMin: 10) == 0.1)
        #expect(b.place(["tt1"], nil) == nil)
    }

    @Test func theNewerWordWinsAndAForgottenPlaceStaysForgotten() {
        var b = KeptPlaces()
        b.note("tt1", .init(ms: 9, t: 20))
        b.note("tt1", .init(ms: 5, t: 10))
        #expect(b.place(["tt1"], nil)?.ms == 9)
        b.forget(["tt1"], nil, t: 30)
        b.note("tt1", .init(ms: 5, t: 25))
        #expect(b.place(["tt1"], nil) == nil)
        b.note("tt1", .init(ms: 7, t: 40))
        #expect(b.place(["tt1"], nil)?.ms == 7)
    }

    @Test func theVaultsPlacesAndRemovalsAreRead() {
        let doc = JSON.parse(#"""
        {"resume":{"items":{"tt1|s1e3":{"t":50,"v":{"ms":1000,"t":40}},"kitsu:9|s1e2":{"t":5,"v":{"ms":2000,"t":5,"pct":0.4,"source":"trakt"}}},"gone":{"tt2":99}},
         "cw":{"items":{"tt1":{"t":40,"v":{"id":"tt1","type":"series","season":1,"episode":3,"positionMs":1000,"durationMs":4000,"t":40}}}}}
        """#)
        let b = KeptPlaces(watching: doc)
        #expect(b.place(["tt1"], e3) == .init(ms: 1000, t: 40, duration: 4000))
        #expect(b.place(["kitsu:9"], SeasonEpisode(season: 1, episode: 2))?.part(runtimeMin: nil) == 0.4)
        #expect(b.all["tt2"] == .init(ms: 0, t: 99))
    }

    @Test func stremiosPlaceCountsWhereItIsNewer() {
        let item = LibItem(id: "tt1", name: "S", type: "series", mtime: isoOf(90_000), state: LibState(timeOffset: 800, duration: 2000, videoId: "tt1:1:3"))
        var b = KeptPlaces([placeKey("tt1", SeasonEpisode(season: 1, episode: 3)): .init(ms: 100, t: 50_000)])
        b.note(KeptPlaces(library: [item]))
        #expect(b.place(["tt1"], SeasonEpisode(season: 1, episode: 3))?.ms == 800)
        b.note(placeKey("tt1", SeasonEpisode(season: 1, episode: 3)), .init(ms: 900, t: 95_000))
        b.note(KeptPlaces(library: [item]))
        #expect(b.place(["tt1"], SeasonEpisode(season: 1, episode: 3))?.ms == 900)
    }

    @Test func theMacsBookSurvivesALaunchAndKeepsTheNewest() {
        let store = MemoryStore(), book = PlaceBook(store, profile: "me")
        book.keep(KeptPlaces(["tt1": .init(ms: 5, t: 1, duration: 9)]))
        let now = PlaceNow(id: "tt3", type: "series", name: "S", poster: nil, videoId: "tt3:2:4", offsetMs: 10, durationMs: 20, t: 30)
        book.note(now)
        let again = PlaceBook(store, profile: "me")
        #expect(again.places == KeptPlaces(["tt1": .init(ms: 5, t: 1, duration: 9)]) && again.now == now && now.key == "tt3|s2e4")
        #expect(PlaceBook(store, profile: "kid").places == KeptPlaces() && PlaceBook(store, profile: "kid").now == nil)
        #expect(KeptPlaces(["a": .init(ms: 1, t: 1), "b": .init(ms: 1, t: 2), "c": .init(ms: 1, t: 3)]).newest(2).all.keys.sorted() == ["b", "c"])
    }

    @Test func theBarIsTheNewestUnderAnyId() {
        let b = KeptPlaces(["kitsu:5|s1e2": .init(ms: 10, t: 1, duration: 100), "tt1|s3e2": .init(ms: 50, t: 9, duration: 100)])
        func share(_ watched: Bool) -> Double { episodeShare(b, ids: ["kitsu:5", "tt1"], at: .init(season: 1, episode: 2), aired: .init(season: 3, episode: 2), runtimeMin: nil, watched: watched) }
        #expect(share(false) == 0.5 && share(true) == 1)
    }
}

struct VaultEditTests {
    private func progress(_ ms: Int, t: Int, video: String = "tt5:1:2") -> [VaultEdit] {
        VaultEdit.of(.make(id: "tt5", type: "series", name: "S", poster: nil, videoId: video, offsetMs: ms, durationMs: 1_000_000, point: nil, now: t), now: t)
    }

    @Test func aFailedSaveIsShownAtOnceKeptAndSentLater() async throws {
        let clock = TestClock(1000), service = FlakyService()
        let store = MemoryStore(), secrets = MemoryStore()
        let v = flakyVault(store, secrets, service, clock)
        service.down.withLock { $0 = true }
        #expect(await v.keep("me", progress(300_000, t: 1000)))
        #expect(await v.keep("me", [.marks(id: "tt9", episodes: [], on: true, t: 1001)]))
        #expect(await v.waiting("me") == 2)
        #expect(await v.keptPlaces("me").place(["tt5"], .init(season: 1, episode: 2))?.ms == 300_000)
        #expect(await v.watchedMarks("me").movies.contains("tt9"))
        // The app was closed and opened again, still without a connection.
        let again = flakyVault(store, secrets, service, clock)
        #expect(await again.waiting("me") == 2)
        #expect(await again.watchedMarks("me").movies.contains("tt9"))
        service.down.withLock { $0 = false }
        await again.sendAllWaiting()
        #expect(await again.anyWaiting == false)
        #expect(store.keys.contains { $0.hasPrefix("vaultWaiting") } == false)
        let other = flakyVault(MemoryStore(), MemoryStore(), service, clock)
        try await other.ingest(service.state())
        #expect(await other.watchedMarks("me").movies.contains("tt9"))
        #expect(await other.keptPlaces("me").place(["tt5"], .init(season: 1, episode: 2))?.ms == 300_000)
    }

    @Test func aLateSaveUndoesNothingNewer() {
        var doc = JSON.Object()
        for e in progress(700_000, t: 5000) { e.apply(to: &doc) }
        VaultEdit.marks(id: "tt5", episodes: [.init(season: 1, episode: 1)], on: false, t: 5000).apply(to: &doc)
        doc["future"] = ["kept": 1]
        let newer = doc
        for e in progress(100_000, t: 4000) { e.apply(to: &doc) }
        VaultEdit.marks(id: "tt5", episodes: [.init(season: 1, episode: 1)], on: true, t: 4000).apply(to: &doc)
        VaultEdit.forgotten(ids: ["tt5"], at: .init(season: 1, episode: 2), t: 4000).apply(to: &doc)
        #expect(doc == newer)
        VaultEdit.marks(id: "tt5", episodes: [.init(season: 1, episode: 1)], on: true, t: 6000).apply(to: &doc)
        #expect(doc["episodes"]?["items"]?["tt5|1|1"] != nil && doc["future"] == ["kept": 1])
        VaultEdit.forgotten(ids: ["tt5"], at: .init(season: 1, episode: 2), t: 6000).apply(to: &doc)
        #expect(doc["resume"]?["items"]?["tt5|s1e2"] == nil && doc["resume"]?["gone"]?["tt5|s1e2"] == 6000)
    }

    @Test func aFinishedEpisodeLeavesNoPlaceAndOnlyTheLastSaveWaits() async {
        let service = FlakyService(), v = flakyVault(MemoryStore(), MemoryStore(), service, TestClock(1))
        service.down.withLock { $0 = true }
        for (i, ms) in [100_000, 200_000, 300_000].enumerated() { _ = await v.keep("me", progress(ms, t: 10 + i)) }
        #expect(await v.waiting("me") == 1)
        _ = await v.keep("me", progress(950_000, t: 20))
        #expect(await v.waiting("me") == 2) // the place, and the mark
        #expect(await v.keptPlaces("me").place(["tt5"], .init(season: 1, episode: 2)) == nil)
        #expect(await v.watchedMarks("me").episodes == ["tt5|1|2"])
    }

    @Test func anotherAccountsChangesWait() async {
        let service = FlakyService(), store = MemoryStore(), secrets = MemoryStore(), clock = TestClock(1)
        service.down.withLock { $0 = true }
        _ = await flakyVault(store, secrets, service, clock).keep("me", [.marks(id: "tt9", episodes: [], on: true, t: 1)])
        let other = flakyVault(store, secrets, service, clock, account: "other")
        #expect(await other.waiting("me") == 0)
        #expect(await flakyVault(store, secrets, service, clock).waiting("me") == 1)
    }

    /// "Where you were is forgotten too": the card, and the place in every episode, under each of the title's ids.
    @Test func outOfTheHistoryEveryPlaceGoes() async {
        let service = FlakyService(), store = MemoryStore(), secrets = MemoryStore(), clock = TestClock(500), vault = flakyVault(store, secrets, service, clock)
        func at(_ e: Int, t: Int, _ id: String = "tt1") -> VaultEdit {
            VaultEdit.of(OwnProgress.make(id: id, type: "series", name: "S", poster: nil, videoId: "\(id):1:\(e)", offsetMs: 600_000, durationMs: 3_000_000, point: nil, now: t), now: t)[0]
        }
        _ = await vault.keep("me", [at(3, t: 100), at(4, t: 200), at(1, t: 210, "tt10"), at(5, t: 900)])
        _ = await vault.keep("me", [.cleared(ids: ["tt1", "tmdb:7"], t: 500)])
        let places = await vault.keptPlaces("me")
        #expect(places.place(["tt1"], .init(season: 1, episode: 3)) == nil && places.place(["tt1"], .init(season: 1, episode: 4)) == nil)
        // Another title's stay, and one from another device since.
        #expect(places.place(["tt10"], .init(season: 1, episode: 1))?.ms == 600_000 && places.place(["tt1"], .init(season: 1, episode: 5))?.ms == 600_000)
        _ = await vault.keep("me", [.cleared(ids: ["tt1"], t: 1000)])
        #expect(await vault.privatePlaces("me").map(\.id) == ["tt10"])
        // Seen again it is back, and nothing hides it.
        _ = await vault.keep("me", [at(3, t: 1100)])
        #expect(await vault.privateContinue("me", point: { _ in nil }).map(\.id) == ["tt1", "tt10"])
    }

    @Test func everyEditReadsBackAsItWas() {
        let all = progress(950_000, t: 9) + [.marks(id: "a", episodes: [.init(season: 1, episode: 2)], on: false, t: 1), .forgotten(ids: ["a", "b"], at: nil, t: 2),
                                             .forgotten(ids: ["a"], at: .init(season: 0, episode: 1), t: 2), .dismissed(ids: ["a"], videoId: "a:1:2", t: 3), .dropped(ids: ["a"], t: 4), .cleared(ids: ["a", "b"], t: 5)]
        #expect(VaultEdit.read(VaultEdit.text(["p": all])) == ["p": all])
    }

    @Test func aFilmUnmarkedLosesEveryFormOfItsMark() {
        var doc = JSON.Object()
        editWatched(&doc, id: "tmdb:movie:5", season: nil, episode: nil, t: 1)
        doc["flags"] = ["items": ["movie:5": ["t": 1]], "gone": [:]]
        editUnwatched(&doc, id: "tmdb:movie:5", season: nil, episode: nil, t: 2)
        #expect(storeItems(.object(doc), "movies").isEmpty && storeItems(.object(doc), "flags").isEmpty)
    }
}

/// `FakeService`, reachable or not.
final class FlakyService: SyncDocs {
    let inner = FakeService(), down = Locked(false)
    private func check() throws { if down.withLock({ $0 }) { throw Unreachable() } }
    func state() async throws -> [JSON] { try check(); return try await inner.state() }
    func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? { try check(); return try await inner.push(key, baseRev: baseRev, value: value) }
}

private func flakyVault(_ store: MemoryStore, _ secrets: MemoryStore, _ service: FlakyService, _ clock: TestClock, account: String = "acct") -> Vault {
    store.set(account, for: "harborUserId")
    secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.\(account)")
    let harbor = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
    return Vault(store: store, secrets: secrets, harbor: harbor, sync: service, now: clock.read)
}

struct StremioEditTests {
    private let videos = (1...3).map { Video(id: "tt2:1:\($0)", season: 1, episode: $0) }
    private func place(_ ms: Int, t: Int, video: Int = 1) -> StremioEdit {
        StremioEdit(id: "tt2", type: "series", name: "S", poster: nil, t: t, what: .progress(videoId: "tt2:1:\(video)", offsetMs: ms, durationMs: 3_000_000, videos: videos, point: nil))
    }

    @Test func aNewerPlaceFromAnotherDeviceStays() async throws {
        let stremio = FakeStremio(), api = stremio.api, visit = StremioVisit(began: 1_000_000)
        #expect(try await api.write("key-1", place(600_000, t: 1_010_000), visit: visit))
        #expect(try await api.write("key-1", place(700_000, t: 1_040_000), visit: visit))
        // The television goes on with the same episode, two minutes further.
        stremio.items.withLock { $0["tt2"] = place(900_000, t: 1_060_000).applied(to: $0["tt2"]) }
        #expect(try await api.write("key-1", place(730_000, t: 1_070_000), visit: visit) == false)
        #expect(stremio.item("tt2")?["state"]?["timeOffset"] == 900_000)
        // Past it, ours is written again.
        #expect(try await api.write("key-1", place(905_000, t: 1_200_000), visit: visit))
        #expect(stremio.item("tt2")?["state"]?["timeOffset"] == 905_000)
        // A film just opened again further back than it was left is this Mac's to say.
        #expect(try await api.write("key-1", place(60_000, t: 2_000_000), visit: StremioVisit(began: 1_990_000)))
    }

    @Test func whatStremioCouldNotBeToldGoesOutInOrderUnlessTheTitleChangedSince() async {
        let store = MemoryStore(), waiting = StremioWaiting(store), stremio = FakeStremio()
        waiting.keep("me", place(100_000, t: 1_000_000))
        waiting.keep("me", place(200_000, t: 1_010_000))
        waiting.keep("me", StremioEdit(id: "tt9", type: "movie", name: "F", poster: nil, t: 1_020_000, what: .film(true)))
        waiting.keep("kid", place(5_000, t: 1_000_000))
        let again = StremioWaiting(store)
        #expect(again.of("me").count == 2 && again.of("kid").count == 1)
        let shown = again.over([], of: "me")
        #expect(shown.first { $0.id == "tt2" }?.state?.timeOffset == 200_000 && shown.first { $0.id == "tt9" }?.state?.flaggedWatched == 1)
        stremio.items.withLock { $0["tt9"] = StremioEdit(id: "tt9", type: "movie", name: "F", poster: nil, t: 1_030_000, what: .film(false)).applied(to: place(1, t: 1).applied(to: nil)) }
        #expect(await again.send("me", "key-1", stremio.api))
        #expect(stremio.item("tt2")?["state"]?["timeOffset"] == 200_000)
        #expect(stremio.item("tt9")?["state"]?["flaggedWatched"] == 0)
        #expect(again.of("me").isEmpty && StremioWaiting(store).of("kid").count == 1)
        #expect(await again.send("kid", "other-key", stremio.api))
        #expect(again.of("kid").count == 1)
    }

    @Test func fieldsNobodyHereKnowsStay() {
        let item: JSON.Object = ["_id": "tt2", "behaviorHints": ["x": 1], "state": ["noNotif": true, "timeOffset": 5]]
        let next = place(200_000, t: 9).applied(to: item)
        #expect(next?["behaviorHints"] == ["x": 1] && next?["state"]?["noNotif"] == true)
    }
}

struct MarkRuleTests {
    private func film(_ id: String, seen: Int, at: Int, type: String = "movie") -> LibItem { LibItem(id: id, name: "", type: type, mtime: isoOf(at), state: LibState(flaggedWatched: seen, timesWatched: seen)) }

    @Test func aFilmUnmarkedInStremioLosesItsMarkOnceItsRecordIsFiveMinutesNewer() {
        let marks = [WatchedMark(id: "tt1", name: nil, episode: nil, at: 1_000_000), WatchedMark(id: "tt2", name: nil, episode: nil, at: 1_000_000)]
        #expect(unmarkedElsewhere([film("tt1", seen: 0, at: 1_300_000), film("tt2", seen: 0, at: 1_301_000)], marks: marks) == ["tt2"])
        #expect(unmarkedElsewhere([film("tt2", seen: 1, at: 9_000_000), film("tt3", seen: 0, at: 9_000_000), film("tt1", seen: 0, at: 9_000_000, type: "series")], marks: marks).isEmpty)
        let all = WatchedMarks(episodes: [], unwatched: [], movies: ["tt1", "tt2"])
        #expect(filmsWatched([film("tt5", seen: 1, at: 1)], marks: all, unmarked: ["tt2"]) == ["tt1", "tt5"])
    }

    @Test func stremiosTickAfterAnUnwatchedOneWins() throws {
        let videos = [Video(id: "tt1:1:1", season: 1, episode: 1), Video(id: "tt1:1:2", season: 1, episode: 2)]
        let bits = try #require(WatchedBits.encode(["1:1"], videos))
        let marks = WatchedMarks(episodes: [], unwatched: ["tt1|1|1"], movies: [], unwatchedAt: ["tt1|1|1": 5000])
        func seen(_ at: Int) -> Set<String> {
            episodesWatched(ids: ["tt1"], cloud: LibItem(id: "tt1", name: "", type: "series", mtime: isoOf(at), state: LibState(watched: bits)), videos: videos, marks: marks, place: nil, point: nil)
        }
        #expect(seen(4000).isEmpty && seen(6000) == ["1:1"])
    }

    @Test func thePrimarysLoginMayBeHeldByAnother() {
        let all = [Profile(syncId: "a", name: "", color: "", isPrimary: true, shareWith: "b"), Profile(syncId: "b", name: "", color: "", isPrimary: false), Profile(syncId: "c", name: "", color: "", isPrimary: false)]
        #expect(primaryLoginHolder(all) == "b" && primaryLoginHolder([]) == nil)
    }
}

struct ScrobblesWaitingTests {
    private func trackers(_ store: MemoryStore, _ code: Locked<Int>, _ sent: Locked<[HTTPRequest]>) async -> Trackers {
        let tr = Trackers(store: store, secrets: MemoryStore(), version: "test", primary: { "me" }, http: StubHTTP { r in
            sent.withLock { $0.append(r) }
            let c = code.withLock { $0 }
            if c == 0 { throw Unreachable() }
            return HTTPResponse(c, "{}")
        }, sleep: { _ in })
        for t in [Tracker.trakt, .simkl] { await tr.save("me", t, TrackerSession(access: "a", refresh: "r", expiresAt: nowMs() + 30 * 86_400_000, username: "me")) }
        return tr
    }
    private let episode = ScrobbleTarget(imdb: "tt1", tmdb: nil, movie: false, season: 1, episode: 2)

    @Test func aStopThatDidNotArriveGoesOutLater() async throws {
        let store = MemoryStore(), code = Locked(0), sent = Locked<[HTTPRequest]>([])
        let tr = await trackers(store, code, sent)
        #expect(await tr.scrobble("me", .trakt, action: "stop", target: episode, progress: 100) == .failed)
        #expect(await tr.scrobble("me", .simkl, action: "stop", target: episode, progress: 100) == .failed)
        #expect(await tr.scrobble("me", .trakt, action: "pause", target: episode, progress: 50) == .failed)
        #expect(sent.withLock { $0.count } == 5)
        #expect(await tr.anyWaiting("me"))
        #expect(await tr.anyWaiting("kid") == false)
        code.withLock { $0 = 201 }
        sent.withLock { $0 = [] }
        await tr.sendWaiting("me", .trakt)
        await tr.sendWaiting("me", .simkl)
        let urls = sent.withLock { $0.map(\.url) }
        #expect(urls.count == 2 && urls[0].hasSuffix("/scrobble/stop") && urls[1].contains("/sync/history"))
        #expect(await tr.anyWaiting("me") == false)
    }

    @Test func alreadyThereAndUnknownThereAreSettled() async {
        for c in [409, 404] {
            let tr = await trackers(MemoryStore(), Locked(c), Locked([]))
            _ = await tr.scrobble("me", .trakt, action: "stop", target: episode, progress: 100)
            #expect(await tr.anyWaiting("me") == false)
        }
    }

    @Test func theNewestFiveHundredAreKeptAndDisconnectingLetsThemGo() async {
        let store = MemoryStore(), w = ScrobblesWaiting(store)
        for i in 1...510 { w.note(.init(profile: "me", tracker: .trakt, owner: "me", name: nil, target: .init(imdb: "tt\(i)", tmdb: nil, movie: true), t: i)) }
        w.note(.init(profile: "me", tracker: .trakt, owner: "me", name: nil, target: .init(imdb: "tt20", tmdb: nil, movie: true), t: 511))
        let left = ScrobblesWaiting(store).of("me", .trakt)
        #expect(left.count == 500 && left.first?.target.imdb == "tt20" && left.last?.target.imdb == "tt11")
        let tr = await trackers(store, Locked(0), Locked([]))
        await tr.disconnect("me", .trakt)
        #expect(await tr.anyWaiting("me") == false)
    }

    @Test func anAnimeGoesToEachByWhatItKnows() {
        let t = ScrobbleTarget.of(type: "series", id: "kitsu:42", videoId: "kitsu:42:8", imdb: "tt7", aired: .init(season: 4, episode: 8))
        #expect(t?.body(.trakt) == ["show": ["ids": ["imdb": "tt7"]], "episode": ["season": 4, "number": 8]])
        #expect(t?.body(.simkl) == ["anime": ["ids": ["kitsu": 42]], "episode": ["season": 1, "number": 8]])
        #expect(ScrobbleTarget.history([t!], .simkl, at: nil) == ["shows": [["ids": ["kitsu": 42], "seasons": [["number": 1, "episodes": [["number": 8]]]]]]])
        let unplaced = ScrobbleTarget.of(type: "series", id: "mal:42", videoId: "mal:42:8", imdb: "tt7")
        #expect(unplaced?.body(.trakt) == nil && unplaced?.body(.simkl) != nil)
        let film = ScrobbleTarget.of(type: "movie", id: "kitsu:9", videoId: "kitsu:9")
        #expect(film?.body(.simkl) == ["movie": ["ids": ["kitsu": 9]]] && film?.body(.trakt) == nil)
        // The show's own page, playing an entry's episode.
        #expect(ScrobbleTarget.of(type: "series", id: "tt7", videoId: "kitsu:42:8", aired: .init(season: 4, episode: 8))?.body(.trakt)?["episode"] == ["season": 4, "number": 8])
    }

    @Test func theFurthestPointIsTold() {
        var sent: [String] = []
        var s = Scrobbler { a, p in sent.append("\(a) \(Int(p))") }
        s.playing(0, 1_000_000); s.playing(920_000, 1_000_000); s.playing(300_000, 1_000_000); s.finished(300_000, 1_000_000)
        #expect(sent == ["start 0", "stop 100"])
    }
}
