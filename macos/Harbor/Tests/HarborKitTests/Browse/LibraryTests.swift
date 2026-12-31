import Foundation
import Testing
@testable import HarborKit

/// Whose titles the shared cloud library holds (tests/profile-library.test.ts). Mum holds the
/// login; Kid and Dad share it.
struct LibraryShareTests {
    static let family = [
        Profile(syncId: "mum", name: "Mum", color: "#fff", isPrimary: true),
        Profile(syncId: "kid", name: "Kid", color: "#fff", isPrimary: false, shareWith: "mum"),
        Profile(syncId: "dad", name: "Dad", color: "#fff", isPrimary: false, shareWith: "mum"),
    ]
    static let apart: JSON.Object = ["libraryPerProfile": true, "_libraryPerProfileV1": true]

    /// The records as the household has them, and the clock they are written by.
    private struct House {
        var records: [String: [String: OwnerRecord]] = [:]
        var profiles = LibraryShareTests.family
        var cloud: Set<String> = []
        var t = 100
        var written = 0

        func share(_ who: String) -> LibraryShare {
            var s = LibraryShare(profiles.first { $0.syncId == who }!, profiles, settings: LibraryShareTests.apart)!
            s.records = records
            return s
        }

        func owns(_ who: String, _ ids: String...) -> Bool { share(who).owns(ids) }

        mutating func record(_ who: String, _ ids: [String], _ on: Bool) {
            t += 10
            for w in share(who).writes(ids, on: on, inCloud: !cloud.isDisjoint(with: ids), t: t) {
                written += 1
                for id in ids { records[w.profile, default: [:]][id] = OwnerRecord(on: w.on, t: w.t) }
            }
        }
    }

    @Test func withSeparationOffOrNobodySharingThereIsNothingToSplit() {
        let kid = Self.family[1]
        #expect(LibraryShare(kid, Self.family, settings: ["libraryPerProfile": false, "_libraryPerProfileV1": true]) == nil)
        #expect(LibraryShare(Self.family[0], [Self.family[0]], settings: Self.apart) == nil)
        // A setting from before separation was the default reads as on.
        #expect(LibraryShare(kid, Self.family, settings: ["libraryPerProfile": false]) != nil)
        #expect(LibraryShare(kid, Self.family, settings: nil) != nil)
    }

    @Test func untaggedTitlesStayWithTheHolderAndOthersStartEmpty() {
        let h = House()
        #expect(h.owns("mum", "tt1"))
        #expect(!h.owns("kid", "tt1"))
        #expect(h.share("kid").heldByOthers(["tt1"]))
    }

    @Test func aTitleOneProfileAddsShowsOnlyThere() {
        var h = House()
        h.record("kid", ["tt2"], true)
        #expect(h.owns("kid", "tt2"))
        #expect(h.written == 2)
        #expect(!h.owns("mum", "tt2"))
        #expect(!h.owns("dad", "tt2"))
    }

    @Test func addingWhatTheHolderHasKeepsItForThem() {
        var h = House()
        h.cloud = ["tt3"]
        h.record("kid", ["tt3"], true)
        #expect(h.owns("kid", "tt3"))
        #expect(h.owns("mum", "tt3"))
        #expect(h.written == 2)
    }

    @Test func removingLeavesTheCloudsCopyWhileAnotherHasIt() {
        var h = House()
        h.cloud = ["tt4"]
        h.record("kid", ["tt4"], true)
        h.record("kid", ["tt4"], false)
        #expect(!h.owns("kid", "tt4"))
        #expect(h.share("kid").heldByOthers(["tt4"]))
        h.record("mum", ["tt4"], false)
        #expect(!h.share("mum").heldByOthers(["tt4"]))
    }

    @Test func addedAndRemovedItDoesntFallToTheHolder() {
        var h = House()
        h.record("kid", ["tt5"], true)
        h.record("kid", ["tt5"], false)
        #expect(!h.share("kid").heldByOthers(["tt5"]))
        #expect(!h.owns("mum", "tt5"))
        h.record("mum", ["tt5"], true)
        #expect(h.owns("mum", "tt5"))
    }

    @Test func anyIdOfATitleFindsItsRecord() {
        var h = House()
        h.record("kid", ["tmdb:movie:5", "tt5"], true)
        #expect(h.owns("kid", "tt5"))
        #expect(h.owns("kid", "tmdb:movie:5"))
    }

    @Test func theScopeNamesTheHolderAndEveryoneOnTheLogin() {
        let s = House().share("dad")
        #expect(s.holder == "mum")
        #expect(s.group == ["mum", "kid", "dad"])
    }

    @Test func handingThePrimaryRoleOnMovesNobodysLibrary() {
        var h = House()
        h.cloud = ["tt1"]
        h.record("dad", ["tt2"], true)
        for i in h.profiles.indices { h.profiles[i].isPrimary = h.profiles[i].syncId == "dad" }
        #expect(!h.owns("dad", "tt1"))
        #expect(h.owns("dad", "tt2"))
        #expect(h.owns("mum", "tt1"))
        #expect(!h.owns("mum", "tt2"))
    }
}

/// The page's own controls (library/shared.tsx).
struct LibraryViewTests {
    private func entry(_ id: String, _ name: String, _ date: String?, type: String = "movie", state: LibState? = nil, year: Int? = nil) -> LibraryEntry {
        var e = LibraryEntry(LibItem(id: id, name: name, type: type, state: state), date: date.flatMap(ISODate.instantMs), point: nil)
        e.year = year
        return e
    }

    @Test func groupsByWhenItWasAdded() {
        let list = [
            entry("a", "Old", "2024-03-01T00:00:00Z"), entry("b", "Now", "2026-12-22T09:00:00Z"), entry("c", "Undated", nil),
            entry("d", "Week", "2026-12-18T09:00:00Z"), entry("e", "Month", "2026-12-01T09:00:00Z"), entry("f", "Older", "2021-03-01T00:00:00Z"),
        ]
        let groups = LibraryView().groups(list, clock: clock())
        #expect(groups.map(\.title) == ["Today", "This week", "This month", "2024", "2021", "No date"])
        #expect(LibraryView(byDate: false).groups(list, clock: clock()).map(\.title) == ["Everything"])
        #expect(LibraryView().groups([], clock: clock()).isEmpty)
    }

    @Test func aYearIsTheOneOnTheWall() {
        let at = [entry("a", "Eve", "2025-12-31T20:00:00Z")]
        #expect(LibraryView().groups(at, clock: clock(zone: "UTC")).map(\.title) == ["2025"])
        #expect(LibraryView().groups(at, clock: clock(zone: "Asia/Kolkata")).map(\.title) == ["2026"])
    }

    @Test func sortsFiltersAndCounts() {
        let list = [
            entry("a", "beta", "2026-12-01T00:00:00Z", year: 1999), entry("b", "Alpha", "2026-12-02T00:00:00Z", type: "series", year: 2020),
            entry("c", "Gamma", "2026-12-03T00:00:00Z", state: LibState(timeOffset: 5, duration: 100)),
        ]
        func ids(_ v: LibraryView) -> [String] { v.groups(list, clock: clock()).flatMap(\.items).map(\.id) }
        #expect(ids(LibraryView()) == ["c", "b", "a"])
        #expect(ids(LibraryView(sort: .title)) == ["b", "a", "c"])
        #expect(ids(LibraryView(sort: .year)) == ["b", "a", "c"])
        #expect(ids(LibraryView(kind: .series)) == ["b"])
        #expect(ids(LibraryView(text: " ALPH ")) == ["b"])
        #expect(ids(LibraryView(hideWatched: true)) == ["b", "a"])
        #expect(LibraryView.counts(list) == [.all: 3, .movie: 2, .series: 1])
        #expect(LibraryView(settings: ["librarySort": "title"]).sort == .title)
        #expect(LibraryView(settings: ["librarySort": "?"]).sort == .recent)
    }

    @Test func aListIsSortedOnceUntilItOrTheSortChanges() {
        var list = [entry("a", "beta", "2026-12-01T00:00:00Z"), entry("b", "Alpha", "2026-12-02T00:00:00Z"), entry("c", "Gamma", "2026-12-03T00:00:00Z")]
        let order = LibraryOrder()
        func ids(_ v: LibraryView) -> [String] { v.groups(ordered: order.ordered(list, by: v.sort, list: "saved"), clock: clock()).flatMap(\.items).map(\.id) }
        for text in ["", "a", "al", "alp"] { #expect(ids(LibraryView(text: text, sort: .title)) == LibraryView(text: text, sort: .title).groups(list, clock: clock()).flatMap(\.items).map(\.id)) }
        #expect(order.sorts == 1)
        #expect(ids(LibraryView()) == ["c", "b", "a"] && order.sorts == 2)
        list.append(entry("d", "Delta", "2026-12-04T00:00:00Z"))
        #expect(ids(LibraryView()) == ["d", "c", "b", "a"] && order.sorts == 3)
    }

    @Test func showsHalfWatchedForTheShowsPage() {
        let list = [
            LibItem(id: "tt1", type: "series", mtime: "2026-01-01T00:00:00Z"), LibItem(id: "kitsu:2", type: "series", mtime: "2026-01-02T00:00:00Z"),
            LibItem(id: "tt3", type: "movie", mtime: "2026-01-03T00:00:00Z"), LibItem(id: "tt4", type: "series", mtime: "2026-01-04T00:00:00Z"),
        ]
        #expect(ProfileLibrary.continueShows(list).map(\.id) == ["tt4", "tt1"])
    }
}

/// The library of each kind of profile, read and changed. Only stand-ins answer.
struct TitleLibraryTests {
    private static let family = LibraryShareTests.family
    private static let at = 1_700_000_100_000

    private func stored(_ id: String, _ name: String, type: String = "movie", mtime: String = "2023-01-01T00:00:00.000Z", _ state: JSON.Object = [:], _ more: JSON.Object = [:]) -> JSON.Object {
        (["_id": .string(id), "name": .string(name), "type": .string(type), "removed": false, "temp": false, "_mtime": .string(mtime),
          "state": .object(StremioAPI.blankState.merging(state))] as JSON.Object).merging(more)
    }

    private func home(_ items: [JSON.Object], signedIn: Bool = true) async throws -> (FakeStremio, FakeService, Vault) {
        let stremio = FakeStremio()
        stremio.items.withLock { all in for i in items { all[i["_id"]!.text!] = i } }
        let (_, _, service, vault) = unlockedVault(now: { Self.at })
        if signedIn { _ = try await vault.writeStremio("mum", authKey: "key-1", user: ["_id": "u1"]) }
        service.clearWrites()
        return (stremio, service, vault)
    }

    private func library(_ who: String, _ stremio: FakeStremio, _ vault: Vault, _ settings: JSON.Object? = LibraryShareTests.apart, profiles: [Profile] = Self.family, gate: KidsGate? = nil) -> TitleLibrary {
        TitleLibrary(
            profile: profiles.first { $0.syncId == who }!, profiles: profiles, settings: settings, vault: vault, stremio: stremio.api,
            gate: gate ?? KidsGate(tmdb: browsing(web { _ in nil }).tmdb, viewer: .everyone), now: { Self.at })
    }

    /// Trakt's watchlist brought in: what is there stays as it is, the rest goes in under the profile's name.
    @Test func manyGoInAtOnce() async throws {
        let all = [Meta(id: "tt1", type: "movie", name: "Had", imdbId: "tt1"), Meta(id: "tt8", type: "series", name: "New", imdbId: "tt8"), Meta(id: "tmdb:movie:9", type: "movie", name: "By number")]
        let (stremio, service, vault) = try await home([stored("tt1", "Saved", mtime: "2023-01-02T00:00:00.000Z")])
        let mum = library("mum", stremio, vault, nil, profiles: [Self.family[0]])
        #expect(try await mum.add(all) == 2)
        #expect(stremio.items.withLock { $0["tt1"]?["name"] } == "Saved")
        #expect(try await Set(mum.load().saved.map(\.id)) == ["tt1", "tt8", "tmdb:movie:9"])
        #expect(try await mum.add(all) == 0)
        #expect(service.writes.isEmpty)

        // One that shares the login gets them for itself, and the holder doesn't.
        let (shared, book, v) = try await home([stored("tt1", "Saved")])
        let kid = library("kid", shared, v)
        #expect(try await kid.add(all) == 3)
        #expect(try await Set(kid.load().saved.map(\.id)) == ["tt1", "tt8", "tmdb:movie:9"])
        #expect(try await library("mum", shared, v).load().saved.map(\.id) == ["tt1"])
        #expect(book.writes.count == 2)

        // Without a login they are the vault's, sent once.
        let (_, one, w) = try await home([], signedIn: false)
        let solo = library("mum", shared, w, nil, profiles: [Self.family[0]])
        #expect(try await solo.add(all) == 3 && one.writes.count == 1)
        #expect(try await solo.add(all) == 0 && one.writes.count == 1)
    }

    @Test func aLoginOfItsOwn() async throws {
        let (stremio, _, vault) = try await home([
            stored("tt1", "Saved", mtime: "2023-01-02T00:00:00.000Z"),
            stored("tt2", "Seen", ["timesWatched": 1, "lastWatched": "2023-02-01T00:00:00.000Z"]),
            stored("tt3", "Show", type: "series", mtime: "2023-01-03T00:00:00.000Z", ["timeOffset": 50, "duration": 200, "video_id": "tt3:2:4", "lastWatched": "2023-03-01T00:00:00.000Z"]),
            stored("tt4", "Only watched", ["timeOffset": 95, "duration": 100, "lastWatched": "2022-01-01T00:00:00.000Z"], ["removed": true, "temp": true]),
            stored("tt5", "Gone", ["timesWatched": 1], ["removed": true]),
            stored("tt6", "Passing", [:], ["temp": true]),
        ])
        let alone = [Self.family[0]]
        let l = try await library("mum", stremio, vault, nil, profiles: alone).load()
        #expect(l.saved.map(\.id) == ["tt3", "tt1", "tt2"])
        #expect(l.history.map(\.id) == ["tt3", "tt2", "tt4"])
        #expect(l.saved[0].episode == SeasonEpisode(season: 2, episode: 4))
        #expect(l.saved[0].progress == 0.25)
        #expect(!l.saved[0].watched)
        #expect(l.saved[2].watched)
        #expect(l.history[2].watched)
        #expect(l.contains(["tmdb:movie:9", "tt1"]))
        let all = try await library("mum", stremio, vault, ["libraryBookmarkedOnly": false], profiles: alone).load()
        #expect(all.saved.contains { $0.id == "tt6" })
    }

    @Test func aSharedLoginShowsEachItsOwn() async throws {
        let (stremio, _, vault) = try await home([
            stored("tt1", "Mum's", ["timeOffset": 50, "duration": 100]), stored("tt2", "Kid's", ["timesWatched": 1]),
        ])
        _ = try await vault.recordOwnership("kid", ids: ["tt2"], on: true, t: 5)
        #expect(try await library("mum", stremio, vault).load().saved.map(\.id) == ["tt1"])
        let kid = try await library("kid", stremio, vault).load()
        #expect(kid.saved.map(\.id) == ["tt2"])
        // The mark in the cloud is Mum's; Kid keeps a record of its own.
        #expect(!kid.saved[0].watched)
        #expect(kid.history.isEmpty)
        _ = try await vault.recordWatched("kid", id: "tt2", season: nil, episode: nil)
        #expect(try await library("kid", stremio, vault).load().saved[0].watched)
        // Not kept apart, everyone sees it all.
        let open: JSON.Object = ["libraryPerProfile": false, "_libraryPerProfileV1": true]
        #expect(try await library("kid", stremio, vault, open).load().saved.count == 2)
    }

    @Test func puttingInAndTakingOutOnASharedLogin() async throws {
        let (stremio, _, vault) = try await home([stored("tt1", "Mum's", [:], ["fieldFromElsewhere": ["a": 1]])])
        let kid = library("kid", stremio, vault)
        var film = meta("tmdb:movie:1", "Mum's")
        film.imdbId = "tt1"
        #expect(try await kid.set(film, on: true).saved.map(\.id) == ["tt1"])
        #expect(await vault.owners("mum")["tt1"] == OwnerRecord(on: true, t: Self.at - 1))
        #expect(await vault.owners("kid")["tmdb:movie:1"] == OwnerRecord(on: true, t: Self.at))
        // Taken out again, Mum still has it and the cloud isn't touched.
        let puts = stremio.puts.withLock { $0 }
        #expect(try await kid.set(film, on: false).saved.isEmpty)
        #expect(stremio.puts.withLock { $0 } == puts)
        #expect(try await library("mum", stremio, vault).load().saved.map(\.id) == ["tt1"])
        #expect(stremio.item("tt1")?["fieldFromElsewhere"] == ["a": 1])

        #expect(try await kid.set(meta("tt9", "New"), on: true).saved.map(\.id) == ["tt9"])
        #expect(try await library("mum", stremio, vault).load().saved.map(\.id) == ["tt1"])
        #expect(try await kid.set(meta("tt9", "New"), on: false).saved.isEmpty)
        #expect(stremio.item("tt9")?["removed"] == true)
    }

    @Test func aLibraryThatIsntKeptApartWritesNoRecords() async throws {
        let (stremio, service, vault) = try await home([])
        _ = try await library("kid", stremio, vault, ["libraryPerProfile": false, "_libraryPerProfileV1": true]).set(meta("tt1", "Film"), on: true)
        #expect(service.writes.isEmpty)
        #expect(stremio.item("tt1")?["removed"] == false)
    }

    @Test func nothingReachesTheCloudWhenTheRecordCantBeSealed() async throws {
        let (stremio, _, vault) = try await home([])
        let l = library("kid", stremio, vault)
        _ = try await l.load()
        let puts = stremio.puts.withLock { $0 }
        // A vault that was never unlocked on this Mac has no login either; the kept titles say so.
        let locked = Vault(store: MemoryStore(), secrets: MemoryStore(), harbor: HarborAccount(store: MemoryStore(), secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test"), sync: FakeService())
        await #expect(throws: TitleLibrary.Locked.self) { try await library("kid", stremio, locked).set(meta("tt1"), on: true) }
        #expect(stremio.puts.withLock { $0 } == puts)
    }

    @Test func withoutALoginTheVaultKeepsIt() async throws {
        let (stremio, service, vault) = try await home([], signedIn: false)
        let theirs: JSON.Object = [
            "titles": ["items": ["tt7": ["t": 5, "v": ["id": "tt7", "type": "movie", "name": "Theirs", "addedAt": 5, "fieldFromElsewhere": "kept"], "x": 1]], "gone": ["tt8": JSON(Self.at - 1000)]],
            "aStoreFromANewerMac": ["items": [:], "gone": [:]],
        ]
        service.put("mum:sealed.library", rev: 1, sealedElsewhere(theirs, "mum", "sealed.library"))
        await vault.ingest(try await service.state())
        let mum = library("mum", stremio, vault)
        #expect(try await mum.load().saved.map(\.item.name) == ["Theirs"])
        var show = meta("tmdb:tv:3", "Show", type: "series")
        show.imdbId = "tt3"
        let now = try await mum.set(show, on: true)
        #expect(now.saved.map(\.id) == ["tt3", "tt7"])
        #expect(now.contains(show))
        let cw: JSON.Object = ["id": "tt3", "type": "series", "name": "Show", "videoId": "tt3:1:2", "positionMs": 60_000, "durationMs": 120_000, "t": 70]
        _ = try await vault.recordWatching("mum", cw: cw, resumeKey: "tt3|1|2", resume: ["positionMs": 60_000, "t": 70], finishedMovie: false)
        let after = try await mum.load()
        #expect(after.saved[0].progress == 0.5)
        #expect(after.history.map(\.episode) == [SeasonEpisode(season: 1, episode: 2)])

        let doc = try openedHere(service, "mum", "sealed.library")
        #expect(doc["aStoreFromANewerMac"] == theirs["aStoreFromANewerMac"])
        #expect(doc["titles"]?["items"]?["tt7"] == theirs["titles"]?["items"]?["tt7"])
        #expect(doc["titles"]?["gone"]?["tt8"] == JSON(Self.at - 1000))
        #expect(try await mum.set(show, on: false).saved.map(\.id) == ["tt7"])
        #expect(stremio.puts.withLock { $0 } == 0)
    }

    @Test func aKidSeesOnlyWhatItsAgeMay() async throws {
        let http = web { a in
            switch a.path {
            case "find/tt1": ["movie_results": [["id": 1]]]
            case "find/tt2": ["movie_results": [["id": 2]]]
            case "movie/1": ["release_date": "2000-01-01", "genres": [["id": 10751]], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["certification": "G"]]]]]]
            case "movie/2": ["release_date": "2000-01-01", "genres": [], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["certification": "R"]]]]]]
            default: nil
            }
        }
        let (stremio, _, vault) = try await home([stored("tt1", "Good"), stored("tt2", "Bad", ["timesWatched": 1]), stored("tt3", "Unknown")])
        let kid = Profile(syncId: "mum", name: "Kit", color: "#fff", isPrimary: false, kid: true, age: 7)
        let l = try await library("mum", stremio, vault, nil, profiles: [kid], gate: browsing(http, profile: kid).gate).load()
        #expect(l.saved.map(\.id) == ["tt1"])
        #expect(l.history.isEmpty)
    }

    @Test func forgettingATitlesHistoryKeepsTheRest() async throws {
        let item = stored("tt1", "Seen", ["timesWatched": 2, "timeOffset": 9, "lastWatched": "2023-02-01T00:00:00.000Z", "video_id": "tt1", "noNotif": true, "x": 1], ["y": 2])
        let (stremio, _, vault) = try await home([item])
        #expect(try await library("mum", stremio, vault).clearHistory("tt1"))
        let now = try #require(stremio.item("tt1"))
        #expect(now["y"] == 2)
        #expect(now["removed"] == false)
        #expect(now["state"]?["x"] == 1)
        #expect(now["state"]?["noNotif"] == true)
        #expect(now["state"]?["timesWatched"] == 0)
        #expect(now["state"]?["lastWatched"] == nil)
        #expect(try await library("mum", stremio, vault).load().history.isEmpty)
        // Kid's history isn't in the cloud, and an anime's never is.
        #expect(try await !library("kid", stremio, vault).clearHistory("tt1"))
        #expect(try await !library("mum", stremio, vault).clearHistory("kitsu:1"))
    }
}
