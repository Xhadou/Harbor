import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// The site in memory: lists with their titles, places, what was marked, and a way to fail.
private final class Site: Sendable {
    struct Item { var id: String; var tmdb: Int; var media: String }
    struct State {
        var key = "pm-1", lists: [(id: String, name: String, type: String)] = [], items: [String: [Item]] = [:]
        var marked: [String] = [], places: [JSON.Object] = [], fail: [Int] = [], numbers: [String: Int] = [:], paths: [String] = []
    }
    let state = Mutex(State())
    var http: StubHTTP { StubHTTP { r in self.answer(r) } }
    private static func ok(_ j: JSON) -> HTTPResponse { HTTPResponse(200, j.serialized) }

    private func answer(_ r: HTTPRequest) -> HTTPResponse {
        state.withLock { s in
            let u = URLComponents(string: r.url)!, q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
            if u.host == "api.ani.zip" {
                return q["kitsu_id"] == "7" ? HTTPResponse(200, #"{"mappings":{"themoviedb_id":65942,"imdb_id":"tt5607616","type":"TV"},"episodes":{"3":{"seasonNumber":2,"episodeNumber":3,"absoluteEpisodeNumber":28}}}"#) : HTTPResponse(404, "")
            }
            s.paths.append("\(r.method) \(u.path)")
            if r.headers["Authorization"] != "Bearer \(s.key)" { return HTTPResponse(401, "") }
            if !s.fail.isEmpty { return HTTPResponse(s.fail.removeFirst(), "") }
            let body = (try? JSON(parsing: r.bodyText))?.object ?? JSON.Object(), parts = u.path.split(separator: "/").map(String.init)
            switch (r.method, parts.dropFirst(2).first ?? "", parts.count) {
            case ("GET", "ratings", _): return Self.ok(["ok": true])
            case ("GET", "lists", 3):
                let page = Int(q["page"] ?? "1")!, all = s.lists.dropFirst((page - 1) * 100).prefix(100)
                return Self.ok(["items": .array(all.map { ["id": .string($0.id), "name": .string($0.name), "type": .string($0.type), "item_count": 1] }), "total": JSON(s.lists.count)])
            case ("POST", "lists", 3):
                s.lists.append(("made", "Watchlist", "watchlist"))
                return Self.ok(["item": ["id": "made", "name": "Watchlist", "type": "watchlist"]])
            case ("GET", "lists", 5):
                let i = s.items[parts[3]] ?? []
                return Self.ok(["items": .array(i.map { ["id": .string($0.id), "tmdb_id": JSON($0.tmdb), "media_type": .string($0.media), "list_id": .string(parts[3]), "title": "A film", "year": 1999, "poster": "/p.jpg", "created": "2026-01-02 03:04:05.000Z"] }), "total": JSON(i.count)])
            case ("POST", "lists", 5):
                s.items[parts[3], default: []].append(Item(id: "i\(s.items.count)", tmdb: body.int("tmdb_id")!, media: body.content("media_type")!))
                return Self.ok(["success": true])
            case ("DELETE", "lists", 6): s.items[parts[3]]?.removeAll { $0.id == parts[5] }; return HTTPResponse(204, "")
            case ("GET", "mappings", _): return s.numbers[q["id_value"] ?? ""].map { Self.ok(["data": [["tmdb_id": JSON($0)]]]) } ?? HTTPResponse(404, "")
            case ("POST", "watched", _): s.marked.append("+\(body.int("tmdb_id")!):\(body.int("season") ?? -1):\(body.int("episode") ?? -1)"); return Self.ok(["success": true])
            case ("DELETE", "watched", _): s.marked.append("-\(q["tmdb_id"]!):\(q["season"] ?? ""):\(q["episode"] ?? "")"); return HTTPResponse(204, "")
            case ("POST", "resume", _):
                s.places.append(["id": .string("p\(s.places.count)"), "tmdb_id": body["tmdb_id"] ?? .null, "media_type": body["media_type"] ?? .null, "season": body["season"] ?? 0, "episode": body["episode"] ?? 0, "position_ms": body["position_ms"] ?? 0, "runtime_ms": body["runtime_ms"] ?? 0])
                return Self.ok(["action": "saved"])
            case ("GET", "resume", _): return Self.ok(["items": .array(s.places.map(JSON.object)), "totalPages": 1])
            case ("DELETE", "resume", _): s.places.removeAll { $0.content("id") == parts[3] }; return HTTPResponse(204, "")
            case ("POST", "dropped", _): return Self.ok(["success": true])
            default: return HTTPResponse(404, "")
            }
        }
    }
}

private final class Waits: Sendable { let all = Mutex<[Int]>([]) }

struct PublicMetaDbTests {
    private let site = Site()
    private let secrets = MemoryStore(), store = MemoryStore(), clock = TestClock(), waits = Waits()
    private var trackers: Trackers { Trackers(store: store, secrets: secrets, version: "t", primary: { "me" }, http: site.http, now: clock.read) }
    private func made(_ t: Trackers) -> PublicMetaDb {
        PublicMetaDb(trackers: t, http: site.http, store: store, now: clock.read, sleep: { [waits, clock] ms in waits.all.withLock { $0.append(ms) }; clock.advance(ms) })
    }

    @Test func aKeyIsTriedBeforeItIsKept() async throws {
        let t = trackers, p = made(t)
        #expect(await !p.connect("me", key: "wrong", username: nil))
        #expect(await p.session("me") == nil)
        #expect(await p.connect("me", key: " pm-1 ", username: " kay "))
        // The released apps' own shape, which their vault carries.
        let kept = try JSON(parsing: try #require(await t.entries("me")[PublicMetaDb.key]?.v))
        #expect(kept == ["apiKey": "pm-1", "validatedAt": JSON(clock.now), "username": "kay"])
        // Another profile takes the primary's until it connects its own.
        #expect(await p.session("second")?.username == "kay")
        await p.disconnect("second")
        #expect(await p.session("me") != nil)
        #expect(await p.connect("second", key: "pm-1", username: nil))
        #expect(await p.session("second")?.username == nil)
        // It travels like the trackers' sign-ins.
        let there = Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "t", primary: { "me" })
        _ = await there.merge("me", incoming: await t.entries("me"), incomingChoices: [:])
        #expect(await there.entries("me")[PublicMetaDb.key]?.v != nil)
    }

    @Test func aRefusedKeyIsGoneHereOnly() async throws {
        let t = trackers, p = made(t)
        #expect(await p.connect("me", key: "pm-1", username: nil))
        let at = await t.entries("me")[PublicMetaDb.key]?.t
        site.state.withLock { $0.key = "pm-2" }
        await #expect(throws: PmdbFailure.self) { try await p.lists("me") }
        let e = await t.entries("me")[PublicMetaDb.key]
        #expect(e?.v == nil && e?.t == at)
    }

    @Test func titlesGoOnTheListAndOff() async throws {
        let p = made(trackers), film = Meta(id: "tmdb:movie:550", type: "movie", name: "Fight Club")
        #expect(try await p.standing("me", film) == nil)
        _ = await p.connect("me", key: "pm-1", username: nil)
        // The first press makes the watchlist.
        let none = try #require(try await p.standing("me", film))
        #expect(none.list == nil && !none.on)
        #expect(try await p.toggle("me", none).on)
        #expect(site.state.withLock { $0.lists.count } == 1)
        let on = try #require(try await p.standing("me", film))
        #expect(on.on && on.list == "Watchlist")
        let items = try await p.items("me", of: "made")
        #expect(items[0].meta.id == "tmdb:movie:550" && items[0].poster == "https://image.tmdb.org/t/p/w500/p.jpg" && items[0].added == 1_767_323_045_000)
        #expect(try await !p.toggle("me", on).on)
        #expect(try await p.items("me", of: "made").isEmpty)
        // A list that is gone isn't another one.
        await p.setUsual("me", "gone")
        await #expect(throws: PmdbFailure.missing) { try await p.standing("me", film) }
    }

    @Test func aLongListIsReadWhole() async throws {
        let p = made(trackers)
        _ = await p.connect("me", key: "pm-1", username: nil)
        site.state.withLock { s in s.lists = (0..<230).map { ("l\($0)", "List \($0)", "custom") } }
        #expect(try await p.lists("me").count == 230)
    }

    @Test func placesAreKeptUntilTheyCanBeSent() async throws {
        let p = made(trackers), t = PmdbTarget(isMovie: false, season: 1, episode: 2, idType: "imdb", idValue: "tt1")
        _ = await p.connect("me", key: "pm-1", username: nil)
        site.state.withLock { $0.numbers["tt1"] = 9; $0.fail = [500, 500, 500, 500] }
        await p.left("me", t, pos: 600_000, dur: 2_400_000, watched: false)
        #expect(await p.waiting("me").map(\.pos) == [600_000])
        await p.catchUp("me")
        #expect(await p.waiting("me").isEmpty)
        #expect(site.state.withLock { $0.places.count } == 1)
        // At the end it is watched, and its place forgotten.
        site.state.withLock { $0.places[0]["tmdb_id"] = 9 }
        await p.left("me", t, pos: 2_390_000, dur: 2_400_000, watched: true)
        #expect(site.state.withLock { $0.marked } == ["+9:1:2"])
        #expect(site.state.withLock { $0.places.isEmpty })
        // A week later it is no news.
        site.state.withLock { $0.fail = [500, 500, 500, 500] }
        await p.left("me", t, pos: 700_000, dur: 2_400_000, watched: false)
        clock.advance(8 * 86_400_000)
        await p.catchUp("me")
        #expect(await p.waiting("me").isEmpty)
        #expect(site.state.withLock { $0.places.isEmpty })
    }

    @Test func aBusySiteIsAskedAgainWhenItSays() async throws {
        let p = made(trackers)
        _ = await p.connect("me", key: "pm-1", username: nil)
        site.state.withLock { $0.fail = [429, 503] }
        #expect(try await p.lists("me").isEmpty)
        #expect(waits.all.withLock { $0.filter { $0 >= 1000 } } == [1000, 2000])
    }

    @Test func anAnimesEpisodeIsNumberedAsItsShow() async throws {
        let p = made(trackers), m = Meta(id: "kitsu:7", type: "series", name: "Re:Zero")
        // TMDB has all of it in one season.
        let t = try #require(await p.target(m, episode: SeasonEpisode(season: 1, episode: 3)))
        #expect(t.tmdb == 65942 && t.season == 1 && t.episode == 28)
        #expect(await p.target(Meta(id: "tt5:1:2", type: "series", name: ""), episode: nil) == PmdbTarget(isMovie: false, season: 1, episode: 2, idType: "imdb", idValue: "tt5"))
        _ = await p.connect("me", key: "pm-1", username: nil)
        await p.mark("me", m, episodes: [SeasonEpisode(season: 1, episode: 3)], watched: true)
        await p.mark("me", m, episodes: [SeasonEpisode(season: 1, episode: 3)], watched: false)
        #expect(site.state.withLock { $0.marked } == ["+65942:1:28", "-65942:1:28"])
    }

    @Test func aPlaceIsToldWhenItMatters() {
        let told = Mutex<[String]>([])
        var k = PlaceKeeper(point: 0.9) { pos, _, watched in told.withLock { $0.append("\(pos / 1000)\(watched ? "w" : "")") } }
        let dur = 6_000_000
        k.playing(10_000, dur, now: 1_000_000) // under two in a hundred
        k.playing(200_000, dur, now: 1_060_000) // a jump
        for s in 1...59 { k.playing(200_000 + s * 1000, dur, now: 1_060_000 + s * 1000) }
        #expect(told.withLock { $0 } == ["200"])
        k.playing(260_000, dur, now: 1_120_000) // a minute later
        k.paused(300_000, dur, now: 1_160_000)
        k.paused(300_000, dur, now: 1_161_000)
        #expect(told.withLock { $0 } == ["200", "260", "300"])
        k.finished(5_900_000, dur, now: 2_000_000)
        k.finished(5_950_000, dur, now: 2_001_000)
        #expect(told.withLock { $0.last } == "5900w" && told.withLock { $0.count } == 4)
    }
}
