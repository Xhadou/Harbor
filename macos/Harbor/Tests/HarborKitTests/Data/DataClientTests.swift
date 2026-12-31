import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// Stremio's account API in memory: one account, its library items whole, its addon collection.
final class FakeStremio: Sendable {
    let items = Locked<[String: JSON.Object]>([:])
    let puts = Locked(0)
    let addons = Locked<[JSON]>([])
    let http: StubHTTP

    init() {
        let items = items, puts = puts, addons = addons
        http = StubHTTP { r in
            let body = try JSON(parsing: r.body ?? Data()).object ?? JSON.Object()
            func ok(_ result: JSON) -> HTTPResponse { HTTPResponse(200, JSON.object(["result": result]).serialized) }
            if body["authKey"] != nil && body["authKey"]?.text != "key-1" {
                return HTTPResponse(200, #"{"error":{"message":"Session does not exist","code":1}}"#)
            }
            switch String(r.url.dropFirst("https://api.strem.io/api/".count)) {
            case "login":
                return body["password"]?.text == "pw"
                    ? ok(["authKey": "key-1", "user": ["_id": "u1", "email": "ann@example.invalid"]])
                    : HTTPResponse(200, #"{"error":{"message":"Wrong password","code":3}}"#)
            case "getUser": return ok(["_id": "u1"])
            case "datastoreMeta": return ok(.array(items.withLock { $0.keys.sorted() }.map { [.string($0), 1] }))
            case "datastoreGet":
                let ids = body["ids"]?.array?.compactMap(\.text) ?? []
                return ok(.array(items.withLock { all in ids.compactMap { all[$0].map(JSON.object) } }))
            case "datastorePut":
                puts.withLock { $0 += 1 }
                for c in body["changes"]?.array ?? [] {
                    if let o = c.object, let id = o["_id"]?.text { items.withLock { $0[id] = o } }
                }
                return ok(["success": true])
            case "addonCollectionGet": return ok(["addons": .array(addons.withLock { $0 })])
            case "addonCollectionSet":
                addons.withLock { $0 = body["addons"]?.array ?? [] }
                return ok(["success": true])
            default: return HTTPResponse(404, "")
            }
        }
    }

    var api: StremioAPI { StremioAPI(http: http, now: { 1_700_000_000_000 }) }
    func item(_ id: String) -> JSON.Object? { items.withLock { $0[id] } }
}

struct StremioAPITests {
    let stremio = FakeStremio()
    let at = "2023-11-14T22:13:20.000Z"
    let videos = (1...3).map { Video(id: "tt2:1:\($0)", season: 1, episode: $0) }

    @Test func aLoginGivesTheKeyAndTheAccount() async throws {
        let login = try await stremio.api.login(email: "ann@example.invalid", password: "pw")
        #expect(login.authKey == "key-1" && login.user?["_id"] == "u1")
        await #expect(throws: StremioRefused(message: "Wrong password")) { try await stremio.api.login(email: "ann@example.invalid", password: "no") }
        #expect(await stremio.api.user("key-1") != nil)
        #expect(await stremio.api.user("gone") == nil)
    }

    @Test func onlyWhatChangedInTheLibraryIsAskedForAgain() async throws {
        let all = Locked<[(String, Int)]>([("tt1", 1), ("tt2", 2)]), asked = Locked<[String]>([])
        let api = StremioAPI(http: StubHTTP { r in
            let body = try JSON(parsing: r.body ?? Data()), now = all.withLock { $0 }
            if r.url.hasSuffix("datastoreMeta") { return HTTPResponse(200, JSON.object(["result": .array(now.map { [.string($0.0), JSON($0.1)] })]).serialized) }
            if r.url.hasSuffix("datastorePut") { return HTTPResponse(200, #"{"result":{"success":true}}"#) }
            let ids = body["ids"]!.array!.compactMap(\.string)
            asked.withLock { $0.append((body["all"] == true ? "all " : "") + ids.joined(separator: " ")) }
            return HTTPResponse(200, JSON.object(["result": .array(now.filter { ids.contains($0.0) }.map { ["_id": .string($0.0), "name": .string("\($0.0) \($0.1)"), "type": "movie", "state": [:]] })]).serialized)
        })
        func names(_ key: String = "a") async throws -> [String] { try await api.library(key).map(\.name) }
        #expect(try await names() == ["tt1 1", "tt2 2"])
        #expect(try await names() == ["tt1 1", "tt2 2"])
        #expect(asked.withLock { $0 } == ["all tt1 tt2"])
        all.withLock { $0 = [("tt3", 4), ("tt2", 3)] }
        #expect(try await names() == ["tt3 4", "tt2 3"])
        // Another login's is its own.
        #expect(try await names("b") == ["tt3 4", "tt2 3"])
        // Written from here: whatever its time says.
        try await api.put("a", ["_id": "tt2"])
        #expect(try await names() == ["tt3 4", "tt2 3"])
        all.withLock { $0 = [] }
        #expect(try await names() == [])
        #expect(asked.withLock { $0 } == ["all tt1 tt2", "tt3 tt2", "all tt3 tt2", "tt2"])
    }

    @Test func playingANewTitleKeepsItOutOfTheLibrary() async throws {
        try await stremio.api.saveProgress("key-1", type: "series", id: "tt2", name: "Show", poster: "p", videoId: "tt2:1:2", offsetMs: 600_000, durationMs: 3_000_000, videos: videos, point: nil)
        let item = try #require(stremio.item("tt2"))
        #expect(item["removed"] == true && item["temp"] == true && item["type"] == "series" && item["_ctime"] == .string(at))
        let state = try #require(item["state"]?.object)
        #expect(state["timeOffset"] == 600_000 && state["video_id"] == "tt2:1:2" && state["flaggedWatched"] == 0 && state["timesWatched"] == 0)
        #expect(state["noNotif"] == false && state["watched"] == .null)
        #expect(item["behaviorHints"]?["hasScheduledVideos"] == false)
        let library = try await stremio.api.library("key-1")
        #expect(library.map(\.id) == ["tt2"] && library[0].state?.timeOffset == 600_000)
    }

    @Test func pastTheWatchedPointAnEpisodeIsTickedAndCounted() async throws {
        stremio.items.withLock {
            $0["tt2"] = ["_id": "tt2", "name": "Show", "type": "series", "removed": false, "temp": false, "fromANewerApp": "kept",
                         "state": ["timesWatched": 2, "video_id": "tt2:1:2", "somethingElse": 7]]
        }
        try await stremio.api.saveProgress("key-1", type: "series", id: "tt2", name: "Show", poster: nil, videoId: "tt2:1:2", offsetMs: 2_900_000, durationMs: 3_000_000, videos: videos, point: nil)
        let item = try #require(stremio.item("tt2"))
        // In the library it stays; what this app doesn't know survives.
        #expect(item["removed"] == false && item["temp"] == false && item["fromANewerApp"] == "kept" && item["_mtime"] == .string(at))
        let state = try #require(item["state"]?.object)
        #expect(state["somethingElse"] == 7)
        #expect(state["flaggedWatched"] == 1 && state["timesWatched"] == 3)
        #expect(state["timeOffset"] == 0, "finished: the place is forgotten")
        #expect(WatchedBits.decode(state["watched"]?.text, videos) == ["1:2"])
    }

    @Test func theLibraryTakesATitleAndLetsItGo() async throws {
        try await stremio.api.setInLibrary("key-1", id: "tt9", type: "movie", name: "Film", poster: nil, on: false)
        #expect(stremio.puts.withLock { $0 } == 0)
        try await stremio.api.setInLibrary("key-1", id: "tt9", type: "movie", name: "Film", poster: nil, on: true)
        #expect(stremio.item("tt9")?["removed"] == false && stremio.item("tt9")?["state"]?["timeOffset"] == 0)
        try await stremio.api.setInLibrary("key-1", id: "tt9", type: "movie", name: "Film", poster: nil, on: false)
        #expect(stremio.item("tt9")?["removed"] == true && stremio.item("tt9")?["temp"] == true)
        try await stremio.api.setInLibrary("key-1", id: "tt9", type: "movie", name: "Film", poster: nil, on: false)
        #expect(stremio.puts.withLock { $0 } == 2)
    }

    @Test func marksAndDismissals() async throws {
        try await stremio.api.clearProgress("key-1", id: "tt9")
        #expect(stremio.puts.withLock { $0 } == 0, "nothing stored, nothing to clear")
        try await stremio.api.setMovieWatched("key-1", id: "tt9", name: "Film", poster: nil, on: true)
        let film = try #require(stremio.item("tt9"))
        #expect(film["removed"] == true && film["temp"] == true, "marking doesn't put it in the library")
        #expect(film["state"]?["flaggedWatched"] == 1 && film["state"]?["timesWatched"] == 1)
        try await stremio.api.setMovieWatched("key-1", id: "tt9", name: "Film", poster: nil, on: false)
        #expect(stremio.item("tt9")?["state"]?["timesWatched"] == 0)

        try await stremio.api.saveProgress("key-1", type: "series", id: "tt2", name: "Show", poster: nil, videoId: "tt2:1:2", offsetMs: 600_000, durationMs: 3_000_000, videos: videos, point: nil)
        try await stremio.api.setEpisodeWatched("key-1", id: "tt2", name: "Show", poster: nil, videos: videos, season: 1, episode: 2, on: true)
        let show = try #require(stremio.item("tt2")?["state"]?.object)
        #expect(show["timeOffset"] == 0, "the episode the place belongs to forgets it")
        #expect(WatchedBits.decode(show["watched"]?.text, videos) == ["1:2"])
        try await stremio.api.setEpisodesWatched("key-1", id: "tt2", name: "Show", poster: nil, videos: videos, [.init(season: 1, episode: 1), .init(season: 1, episode: 2)], on: true)
        #expect(WatchedBits.decode(stremio.item("tt2")?["state"]?["watched"]?.text, videos) == ["1:1", "1:2"])
        try await stremio.api.setEpisodesWatched("key-1", id: "tt2", name: "Show", poster: nil, videos: videos, [.init(season: 1, episode: 1), .init(season: 1, episode: 2)], on: false)
        #expect(WatchedBits.decode(stremio.item("tt2")?["state"]?["watched"]?.text, videos) == [])
        try await stremio.api.clearProgress("key-1", id: "tt2")
    }

    @Test func theAddonCollectionIsWrittenWholeAndNeverEmpty() async throws {
        let a: JSON.Object = ["transportUrl": "https://a.example.invalid/manifest.json", "manifest": ["id": "a", "name": "A", "resources": ["stream"], "types": ["movie"]], "flags": ["official": false]]
        try await stremio.api.addonCollectionSet("key-1", [a])
        #expect(try await stremio.api.addonCollection("key-1") == [a])
        #expect(try await stremio.api.addons("key-1").map(\.base) == ["https://a.example.invalid"])
        await #expect(throws: StremioRefused.self) { try await stremio.api.addonCollectionSet("key-1", []) }
        #expect(try await stremio.api.addonCollection("key-1") == [a])
    }
}

struct AddonClientTests {
    let one = Addon(base: "https://one.example.invalid", name: "One", resources: [.init(name: "stream", types: ["movie"], prefixes: ["tt"]), .init(name: "subtitles", types: nil, prefixes: nil)])
    let two = Addon(base: "https://two.example.invalid", name: "Two", resources: [.init(name: "stream", types: nil, prefixes: nil), .init(name: "meta", types: ["movie"], prefixes: ["tmdb:"])])

    func client(_ answer: @escaping @Sendable (String) -> (Int, String)) -> (StubHTTP, AddonClient) {
        let http = StubHTTP { r in let (s, b) = answer(r.url); return HTTPResponse(s, b) }
        return (http, AddonClient(http: http))
    }

    @Test func streamsComeInTheAddonsOrderAndAFailingOneGivesNone() async {
        let (_, c) = client { url in
            if url.hasPrefix("https://one") { return (200, #"{"streams":[{"name":"1080p\nWEB","title":"a\nb","url":"https://x/1","behaviorHints":{"bingeGroup":"g"}}]}"#) }
            if url.hasPrefix("https://two") { return (200, #"{"streams":[{"infoHash":"abc"},{"url":"https://x/2"}]}"#) }
            return (500, "")
        }
        let streams = await c.streams([two, one], type: "movie", id: "tt1")
        #expect(streams.map(\.addon) == ["Two", "Two", "One"])
        #expect(streams[2].name == "1080p WEB" && streams[2].detail == "a · b" && streams[2].bingeGroup == "g")
        let (_, down) = client { url in url.hasPrefix("https://two") ? (502, "") : (200, #"{"streams":[{"url":"u"}]}"#) }
        #expect(await down.streams([two, one], type: "movie", id: "tt1").map(\.addon) == ["One"])
    }

    @Test func subtitlesOncePerFile() async {
        let (http, c) = client { _ in (200, #"{"subtitles":[{"id":"1","url":"https://s/1","lang":"eng"},{"url":"https://s/1"},{"lang":"fre"}]}"#) }
        let subs = await c.subtitles([one, two], type: "movie", id: "tt1")
        #expect(subs == [AddonSubtitle(id: "1", url: "https://s/1", lang: "eng", addon: "One")])
        #expect(http.sent.map(\.url) == ["https://one.example.invalid/subtitles/movie/tt1.json"])
    }

    @Test func metaFallsBackToCinemetaAndFindsATmdbTitleByName() async throws {
        let (http, c) = client { url in
            switch url {
            case "https://two.example.invalid/meta/movie/tmdb:movie:5.json": (404, "")
            case "https://v3-cinemeta.strem.io/meta/movie/tmdb:movie:5.json": (200, #"{"meta":null}"#)
            case "https://v3-cinemeta.strem.io/catalog/movie/top/search=The%20Film.json": (200, #"{"metas":[{"id":"tt7","name":"Other"},{"id":"tt5","name":"the film"}]}"#)
            case "https://v3-cinemeta.strem.io/meta/movie/tt5.json": (200, #"{"meta":{"id":"tt5","type":"movie","name":"The Film"}}"#)
            default: (500, "")
            }
        }
        let meta = try await c.meta([one, two], type: "movie", id: "tmdb:movie:5", name: "The Film")
        #expect(meta.id == "tt5")
        // Harbor's own service is asked first, and left alone once it failed.
        #expect(http.sent.map(\.url).filter { $0.hasPrefix("https://harbor.invalid/") } == ["https://harbor.invalid/titles/catalog/movie/top/search=The%20Film.json"])
        #expect(http.sent.count == 5)
        await #expect(throws: (any Error).self) { try await c.meta([], type: "movie", id: "tt404", name: "") }
    }
}

struct TmdbTests {
    @Test func aTitleIsFoundOnceThenItsExtrasRead() async throws {
        let http = StubHTTP { r in
            let path = String(r.url.dropFirst("https://api.themoviedb.org/3/".count).prefix { $0 != "?" })
            switch path {
            case "find/tt1":
                return HTTPResponse(200, #"{"movie_results":[{"id":550}]}"#)
            case "movie/550":
                return HTTPResponse(200, #"""
                {"credits":{"cast":[{"name":"Ann","character":"Lead","profile_path":"/a.jpg","id":7},{"character":"nameless"}]},
                 "recommendations":{"results":[{"id":1,"title":"One","poster_path":"/1.jpg","vote_average":7.25,"release_date":"2001-02-03"},{"id":2,"title":"No poster"}]},
                 "similar":{"results":[{"id":1,"title":"One","poster_path":"/1.jpg"},{"id":3,"title":"Adult","poster_path":"/3.jpg","adult":true}]},
                 "videos":{"results":[
                   {"site":"YouTube","type":"Clip","key":"c","name":"A clip","published_at":"2020"},
                   {"site":"YouTube","type":"Trailer","key":"t1","name":"Trailer","official":false,"published_at":"2021"},
                   {"site":"YouTube","type":"Trailer","key":"t2","name":"Official","official":true,"published_at":"2019"},
                   {"site":"YouTube","type":"Trailer","key":"t3","name":"Newer official","official":true,"published_at":"2022"},
                   {"site":"Vimeo","type":"Trailer","key":"v"}]},
                 "release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"type":4,"certification":"R?"},{"type":3,"certification":" R "}]}]}}
                """#)
            default:
                return HTTPResponse(404, "")
            }
        }
        let tmdb = Tmdb(http: http)
        let film = Meta(id: "tt1", type: "movie", name: "Film")
        let extras = try #require(await tmdb.extras("KEY", film, region: "IN"))
        #expect(extras.cast == [CastMember(name: "Ann", character: "Lead", photo: "https://image.tmdb.org/t/p/w185/a.jpg", id: 7)])
        #expect(extras.related.map(\.id) == ["tmdb:movie:1", "tmdb:movie:3"])
        #expect(extras.related[0].imdbRating == "7.3" && extras.related[0].releaseInfo == "2001")
        #expect(extras.clips.map(\.ytId) == ["t3", "t2", "t1", "c"])
        #expect(extras.rating == "R")
        let kids = try #require(await tmdb.extras("KEY", film, kidsOn: "2030-01-01"))
        #expect(kids.related.map(\.id) == ["tmdb:movie:1"])
        // Found once: the second time asks for the title alone.
        #expect(http.sent.filter { $0.url.contains("/find/") }.count == 1)
        #expect(http.sent.allSatisfy { $0.url.contains("api_key=KEY") })
    }

    /// Cinemeta and Harbor's own service send TMDB's number along with a title.
    @Test func aNumberThatCameWithTheTitleIsNotAskedFor() async throws {
        let http = StubHTTP { r in
            let path = String(r.url.dropFirst("https://api.themoviedb.org/3/".count).prefix { $0 != "?" })
            return switch path {
            case "find/tt2": HTTPResponse(200, #"{"tv_results":[{"id":8}]}"#)
            case "tv/7", "tv/8": HTTPResponse(200, #"{"name":"Show"}"#)
            default: HTTPResponse(404, "")
            }
        }
        let tmdb = Tmdb(http: http)
        let show = try #require(Meta(json: ["id": "tt1", "type": "series", "name": "Show", "moviedb_id": 7]))
        #expect(await tmdb.extras("KEY", show)?.tmdbId == "tmdb:tv:7")
        #expect(await tmdb.showId("KEY", show) == "7")
        #expect(!http.sent.contains { $0.url.contains("/find/") })
        // TMDB no longer knows that number: it is asked for its own, once.
        let moved = try #require(Meta(json: ["id": "tt2", "type": "series", "name": "Show", "moviedb_id": "404"]))
        #expect(await tmdb.extras("KEY", moved)?.tmdbId == "tmdb:tv:8")
        #expect(await tmdb.showId("KEY", moved) == "8")
        #expect(http.sent.filter { $0.url.contains("/find/") }.count == 1)
        #expect(Meta(json: ["id": "tt3", "moviedb_id": 0])?.tmdb == nil)
    }

    /// None there is one thing, and nobody to ask another: only the first is an answer.
    @Test func aTitlesVideosAreNoneOnlyWhereTmdbSaysSo() async throws {
        let film = Meta(id: "tmdb:movie:1", type: "movie", name: "Film")
        func tmdb(_ status: Int, _ body: String = "{}") -> Tmdb { Tmdb(http: StubHTTP { _ in HTTPResponse(status, body) }) }
        #expect(try await tmdb(200, #"{"results":[{"site":"YouTube","type":"Trailer","key":"a"}]}"#).videos("KEY", film).map(\.ytId) == ["a"])
        #expect(try await tmdb(200, #"{"results":[]}"#).videos("KEY", film).isEmpty)
        #expect(try await tmdb(404).videos("KEY", film).isEmpty)
        #expect(try await tmdb(200, #"{"movie_results":[]}"#).videos("KEY", Meta(id: "tt1", type: "movie", name: "Film")).isEmpty)
        await #expect(throws: BrowseFailure.refused(503)) { try await tmdb(503).videos("KEY", film) }
        await #expect(throws: BrowseFailure.unreachable) { try await Tmdb(http: StubHTTP { _ in throw URLError(.notConnectedToInternet) }).videos("KEY", film) }
    }

    @Test func aChildsTitleIsRefusedOnlyOnceItIsKnown() async throws {
        func gate(_ status: Int, _ body: String = "{}") -> KidsGate { KidsGate(tmdb: browsing(StubHTTP { _ in HTTPResponse(status, body) }).tmdb, viewer: .kid(age: 7)) }
        let good = #"{"adult":false,"release_date":"2001-01-01","release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"type":3,"certification":"G"}]}]}}"#
        #expect(try await gate(200, good).knows(id: "tmdb:movie:1", type: "movie"))
        #expect(try await !gate(404).knows(id: "tmdb:movie:1", type: "movie"))
        await #expect(throws: (any Error).self) { try await gate(503).knows(id: "tmdb:movie:1", type: "movie") }
        #expect(await !gate(503).allows(id: "tmdb:movie:1", type: "movie"))
    }

    @Test func cameosAreLeftOutOfTheActing() {
        #expect(Tmdb.cameo("Himself", tv: false, episodes: 0))
        #expect(Tmdb.cameo("Self - Host", tv: true, episodes: 3))
        #expect(!Tmdb.cameo("Self - Host", tv: true, episodes: 8))
        #expect(!Tmdb.cameo("Selfish Man", tv: false, episodes: 0))
        #expect(Tmdb.cameo("Bob (uncredited)", tv: false, episodes: 0))
    }

    @Test func aCollectionIsInReleaseOrderAndKept() async throws {
        let http = StubHTTP { _ in
            HTTPResponse(200, #"{"name":"Saga","parts":[{"id":2,"title":"Two","poster_path":"/2","release_date":"2005-01-01"},{"id":9,"title":"Soon","poster_path":"/9"},{"id":1,"title":"One","poster_path":"/1","release_date":"2001-01-01"}]}"#)
        }
        let tmdb = Tmdb(http: http)
        #expect(await tmdb.collection("KEY", id: 10)?.parts.map(\.name) == ["One", "Two", "Soon"])
        _ = await tmdb.collection("KEY", id: 10)
        #expect(http.sent.count == 1)
    }

    @Test func anImdbIdForATmdbTitle() async {
        let tmdb = Tmdb(http: StubHTTP { r in HTTPResponse(200, r.url.contains("/tv/5/") ? #"{"imdb_id":"tt5"}"# : #"{"imdb_id":""}"#) })
        #expect(await tmdb.imdbId("KEY", id: "tmdb:tv:5") == "tt5")
        #expect(await tmdb.imdbId("KEY", id: "tmdb:movie:6") == nil)
        #expect(await tmdb.imdbId("KEY", id: "tt5") == nil)
    }
}

struct ShelfTests {
    func url(_ id: String) -> String { "https://\(id).example.invalid/manifest.json" }
    func entry(_ id: String, _ order: Int) -> AddonEntry { AddonEntry(url: url(id), id: id, name: id.uppercased(), order: order) }

    @Test func theShelfKeepsAddonsAsAddressesAndLetsAnyGo() async throws {
        let (_, _, _, vault) = unlockedVault()
        func described(_ id: String) -> JSON.Object {
            ["transportUrl": .string(url(id)), "manifest": ["id": .string(id), "name": .string(id.uppercased()), "resources": []], "flags": ["official": true, "protected": true]]
        }
        let shelf = HarborShelf(vault: vault, syncId: "p1", http: StubHTTP { _ in throw Unreachable() })
        try await shelf.write(before: [], next: [described("a"), described("b")])
        #expect(await vault.addons("p1") == [entry("a", 0), entry("b", 1)])
        let list = try await shelf.read()
        #expect(list.compactMap(AddonManager.idOf) == ["a", "b"])
        // Stremio's protected addons are its own rule: here nothing is kept against the owner's wish.
        try await shelf.write(before: list, next: try #require(AddonManager.remove(list, url: url("a"), keepProtected: false)))
        #expect(await vault.addons("p1").map(\.id) == ["b"])
    }

    @Test func anAddonNotYetDescribedIsAskedAndOneThatDoesntAnswerKeepsItsPlace() async throws {
        let (_, _, _, vault) = unlockedVault()
        #expect(try await vault.recordAddons("p2", before: [], after: [entry("asked", 0), entry("silent", 1)]))
        let http = StubHTTP { r in
            r.url.contains("asked") ? HTTPResponse(200, #"{"id":"asked","name":"Asked","version":"1","resources":["stream"],"types":["movie"]}"#) : HTTPResponse(500, "")
        }
        let list = try await HarborShelf(vault: vault, syncId: "p2", http: http).read()
        #expect(list.compactMap(AddonManager.idOf) == ["asked", "silent"])
        #expect(list[0]["manifest"]?["resources"] != nil)
        #expect(list[1] == ["transportUrl": .string(url("silent")), "manifest": ["id": "silent", "name": "SILENT"]])
    }

    @Test func aLockedVaultRefusesTheWrite() async {
        let store = MemoryStore(["harborUserId": "acct"])
        let vault = Vault(store: store, secrets: MemoryStore(), harbor: HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test"), sync: FakeService())
        await #expect(throws: NotSealed.self) {
            try await HarborShelf(vault: vault, syncId: "p1").write(before: [], next: [["transportUrl": "u", "manifest": ["id": "a"]]])
        }
    }
}

struct RetrySaveTests {
    let waits = [0, 5_000, 20_000, 60_000]

    func run(_ stillWanted: @escaping () -> Bool = { true }, _ attempt: @escaping () -> Bool) async -> (Bool, Int) {
        var slept = 0
        let saved = await retrySave(waitsMs: waits, stillWanted: stillWanted, sleep: { slept += $0 }, attempt: attempt)
        return (saved, slept)
    }

    @Test func firstTrySucceedsAtOnce() async {
        var tries = 0
        let (saved, slept) = await run { tries += 1; return true }
        #expect(saved && tries == 1 && slept == 0)
    }

    @Test func aTimedOutSaveIsTriedAgainAfterTheWaits() async {
        var tries = 0
        let (saved, slept) = await run { tries += 1; return tries == 3 }
        #expect(saved && tries == 3 && slept == 25_000)
    }

    @Test func givesUpAfterTheLastWait() async {
        var tries = 0
        let (saved, _) = await run { tries += 1; return false }
        #expect(!saved && tries == 4)
    }

    @Test func aNewerSaveStopsTheRetry() async {
        var tries = 0, newer = false
        let (saved, _) = await run({ !newer }) { tries += 1; newer = true; return false }
        #expect(!saved && tries == 1)
    }

    @Test func theListIsRefreshedAfterAWriteEvenAFailedOne() async {
        var log: [String] = []
        await writeThenRefresh({ log.append("write") }, refresh: { log.append("refresh") }, onFailure: { _ in log.append("failed") })
        #expect(log == ["write", "refresh"])
        log = []
        await writeThenRefresh({ throw networkFailure() }, refresh: { log.append("refresh") }, onFailure: { _ in log.append("failed") })
        #expect(log == ["failed", "refresh"])
        var seen = 0
        await writeThenRefresh({}, refresh: { throw unexpectedAnswer() }, onFailure: { _ in seen += 1 })
        #expect(seen == 1)
    }
}
