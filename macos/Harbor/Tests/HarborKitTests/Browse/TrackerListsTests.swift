import Foundation
import Testing
@testable import HarborKit

struct TrackerListsTests {
    private static let t0 = 1_800_000_000_000

    func lists(_ sessions: [Tracker], kept: MemoryStore = MemoryStore(), left: Int = 6 * 86_400_000, _ answer: @escaping @Sendable (HTTPRequest) -> (Int, String)) async -> (TrackerLists, Trackers, StubHTTP) {
        let http = StubHTTP { r in let (code, text) = answer(r); return HTTPResponse(status: code, body: Data(text.utf8)) }
        let tr = Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http, malApp: "ours", now: { Self.t0 })
        var mine: [String: SigninEntry] = [:]
        for t in sessions {
            mine[t.key] = SigninEntry(t: 1, v: MacSession.encode(t, TrackerSession(access: "old", refresh: "r", expiresAt: Self.t0 + left, username: "u", userId: 7), nowMs: Self.t0, malApp: "ours"))
        }
        _ = await tr.merge("me", incoming: mine, incomingChoices: [:])
        return (TrackerLists(tr, profile: "me", kept: kept), tr, http)
    }

    @Test func traktsWatchlistAndHistory() async throws {
        let (l, _, http) = await lists([.trakt]) { r in
            r.url.contains("watchlist")
                ? (200, #"[{"type":"movie","listed_at":"2024-01-02T00:00:00.000Z","movie":{"title":"A","year":1999,"ids":{"imdb":"tt1","tmdb":5}}},{"type":"show","listed_at":"2024-01-01T00:00:00.000Z","show":{"title":"B","year":2001,"ids":{"tmdb":6}}},{"type":"season"}]"#)
                : (200, #"[{"type":"episode","watched_at":"2024-03-01T00:00:00.000Z","episode":{"season":1,"number":2},"show":{"title":"C","year":2010,"ids":{"imdb":"tt3"}}},{"type":"episode","watched_at":"2024-02-01T00:00:00.000Z","episode":{"season":1,"number":1},"show":{"title":"C","year":2010,"ids":{"imdb":"tt3"}}}]"#)
        }
        let got = try await l.trakt()
        #expect(got.watchlist.map(\.id) == ["tt1", "tmdb:tv:6"])
        #expect(got.watchlist[0].meta.poster?.contains("tt1") == true && got.watchlist[0].saved.year == 1999)
        #expect(got.history.map(\.id) == ["tt3"])
        #expect(http.sent.allSatisfy { $0.headers["Authorization"] == "Bearer old" })
    }

    /// Simkl asks not to be read whole each time: once, then only what changed.
    @Test func simklIsReadOnceAndThenByWhatChanged() async throws {
        let kept = MemoryStore()
        let first: @Sendable (HTTPRequest) -> (Int, String) = { r in
            if r.url.contains("/sync/activities") { return (200, #"{"all":"2024-01-01T00:00:00Z"}"#) }
            if r.url.contains("/all-items/movies/") { return (200, #"{"movies":[{"status":"plantowatch","movie":{"title":"Film","year":2000,"ids":{"simkl":1,"imdb":"tt1"}}},{"status":"completed","movie":{"title":"Anime film","ids":{"simkl":2,"mal":199}}}]}"#) }
            if r.url.contains("/all-items/anime/") { return (200, #"{"anime":[{"status":"completed","show":{"title":"Attack on Titan","year":2013,"ids":{"simkl":3,"mal":16498}}},{"status":"watching","show":{"title":"Attack on Titan Season 2","year":2017,"ids":{"simkl":4,"mal":25777}}}]}"#) }
            return (200, "null")
        }
        let (a, _, _) = await lists([.simkl], kept: kept, first)
        let got = try await a.simkl()
        #expect(got.movies.map(\.id) == ["tt1"] && got.movies[0].status == .planned)
        #expect(got.anime.map(\.meta.name) == ["Anime film", "Attack on Titan"])
        // The season being watched is the one it opens.
        #expect(got.anime[1].id == "mal:25777" && got.anime[1].statuses == [.completed, .watching] && got.anime[1].meta.releaseInfo == "2013-2017")

        let (same, _, quiet) = await lists([.simkl], kept: kept, first)
        #expect(try await same.simkl() == got)
        #expect(quiet.sent.count == 1)

        let (b, _, http) = await lists([.simkl], kept: kept) { r in
            if r.url.contains("/sync/activities") { return (200, #"{"all":"2024-02-01T00:00:00Z","movies":{"removed_from_list":"2024-01-20T00:00:00Z"}}"#) }
            if r.url.contains("simkl_ids_only") { return (200, #"{"movies":[{"movie":{"ids":{"simkl":5}}}],"anime":[{"show":{"ids":{"simkl":3}}}]}"#) }
            return (200, #"{"movies":[{"status":"dropped","movie":{"title":"New","ids":{"simkl":5,"imdb":"tt5"}}}]}"#)
        }
        let next = try await b.simkl()
        #expect(next.movies.map(\.id) == ["tt5"] && next.anime.map(\.id) == ["mal:16498"])
        #expect(http.sent.contains { $0.url.contains("date_from=2024-01-01T00") })
    }

    /// Sequels and films under another name, where Simkl says they belong together. The answers are anime-grouping.ts's.
    @Test func simklsAnimeAreJoinedByWhatBelongsTogether() async throws {
        let related = [10: [20, 30], 20: [10], 50: [60]]
        func entry(_ id: Int, _ title: String, _ year: Int) -> String { #"{"status":"completed","show":{"title":"\#(title)","year":\#(year),"ids":{"simkl":\#(id),"mal":\#(id)}}}"# }
        let anime = [entry(10, "Naruto", 2002), entry(20, "Boruto: Next Generations", 2017), entry(40, "Bleach", 2004), entry(41, "Bleach Season 2", 2006), entry(50, "Alpha", 2010), entry(60, "Beta", 2012)]
        let (l, _, http) = await lists([.simkl]) { r in
            if r.url.contains("/sync/activities") { return (200, #"{"all":"2024-01-01T00:00:00Z"}"#) }
            if r.url.contains("/all-items/movies/") { return (200, #"{"movies":[{"status":"completed","movie":{"title":"The Last","year":2014,"ids":{"simkl":30,"mal":30}}}]}"#) }
            if r.url.contains("/all-items/anime/") { return (200, #"{"anime":[\#(anime.joined(separator: ","))]}"#) }
            guard let id = r.url.substringBefore("?").split(separator: "/").last.flatMap({ Int($0) }) else { return (200, "null") }
            let list = (related[id] ?? []).map { #"{"is_direct":\#($0 != 60),"ids":{"simkl_id":\#($0)}}"# }
            return (200, #"{"relations":[\#(list.joined(separator: ","))]}"#)
        }
        #expect(try await l.simkl().anime.map(\.meta.name) == ["Alpha", "Beta", "Bleach", "Boruto: Next Generations", "Naruto", "The Last"])
        let joined = try #require(await l.simklJoined())
        #expect(joined.map(\.meta.name) == ["Alpha", "Beta", "Bleach", "Naruto"])
        #expect(joined.map(\.meta.releaseInfo) == ["2010", "2012", "2004-2006", "2002-2017"])
        #expect(Set(http.sent.compactMap { $0.url.contains("/sync/") ? nil : $0.url.substringBefore("?").replacingOccurrences(of: "https://api.simkl.com", with: "") }) == ["/anime/50", "/anime/60", "/anime/40", "/anime/20", "/anime/10", "/movies/30"])
        // Known from now on: nothing is asked again and the list opens joined.
        let asked = http.sent.count
        #expect(await l.simklKept()?.anime == joined)
        #expect(await l.simklJoined() == nil && http.sent.count == asked)
    }

    @Test func myAnimeListIsReadChangedAndCleared() async throws {
        let (l, _, http) = await lists([.mal]) { r in
            switch r.method {
            case "PATCH": (200, #"{"status":"completed","num_episodes_watched":12}"#)
            case "DELETE": (200, "[]")
            default: (200, #"{"data":[{"node":{"id":5,"title":"X","num_episodes":12,"media_type":"tv","my_list_status":{"status":"on_hold","num_episodes_watched":3}}},{"node":{"id":6,"title":"Y","num_episodes":0,"media_type":"movie","my_list_status":{"status":"watching","num_episodes_watched":0}}}],"paging":{"next":"https://elsewhere.test/v2/users/@me/animelist?offset=1000"}}"#)
            }
        }
        let got = try await l.anime(.mal)
        #expect(got.first { $0.status == .paused }?.items.map(\.id) == ["mal:5"])
        #expect(got.first { $0.status == .watching }?.items.first?.total == nil)
        // The sign-in never goes to another host's "next page".
        #expect(http.sent.count == 1)
        let x = got.first { $0.status == .paused }!.items[0]
        let saved = try await l.set(x, on: .mal, status: .completed)
        #expect(saved.status == .completed && saved.progress == 12)
        #expect(String(decoding: http.sent[1].body ?? Data(), as: UTF8.self) == "status=completed&num_watched_episodes=12")
        try await l.remove(x, from: .mal)
        #expect(http.sent[2].method == "DELETE" && http.sent[2].url.hasSuffix("/anime/5/my_list_status"))
    }

    @Test func aniListsOwnListsFollowTheStatuses() async throws {
        let entry = #"{"id":90,"status":"REPEATING","progress":4,"private":true,"media":{"id":8,"idMal":5,"title":{"romaji":"X"},"format":"TV","episodes":10,"averageScore":80,"seasonYear":2012,"coverImage":{"large":"p"}}}"#
        let (l, _, http) = await lists([.aniList]) { r in
            String(decoding: r.body ?? Data(), as: UTF8.self).contains("DeleteMediaListEntry") ? (200, #"{"data":{"DeleteMediaListEntry":{"deleted":false}}}"#)
                : (200, #"{"data":{"MediaListCollection":{"lists":[{"status":"REPEATING","isCustomList":false,"entries":[\#(entry)]},{"status":"REPEATING","isCustomList":false,"entries":[\#(entry)]},{"name":"Rainy","isCustomList":true,"entries":[\#(entry)]}]}}}"#)
        }
        let got = try await l.anime(.aniList)
        #expect(got.map(\.items.count) == [1, 0, 0, 0, 0, 1] && got.last?.name == "Rainy")
        #expect(got[0].items[0].isPrivate && got[0].items[0].status == .rewatching && got[0].items[0].meta.imdbRating == "8.0")
        await #expect(throws: (any Error).self) { try await l.remove(got[0].items[0], from: .aniList) }
        #expect(http.sent.allSatisfy { $0.url == "https://graphql.anilist.co" })
    }

    /// An hour's token is renewed when it is nearly over, and once when it is refused.
    @Test func myAnimeListsTokenIsRenewed() async throws {
        let answer: @Sendable (HTTPRequest) -> (Int, String) = { r in
            if r.url.contains("oauth2/token") { return (200, #"{"access_token":"new","refresh_token":"r2","expires_in":3600}"#) }
            return r.headers["Authorization"] == "Bearer new" ? (200, #"{"data":[]}"#) : (401, "")
        }
        for left in [60_000, 3_000_000] {
            let (l, tr, http) = await lists([.mal], left: left, answer)
            _ = try await l.anime(.mal)
            #expect(await tr.session("me", .mal)?.refresh == "r2")
            #expect(http.sent.count(where: { $0.url.contains("oauth2/token") }) == 1)
            #expect(http.sent.count == (left == 60_000 ? 2 : 3))
        }
    }

    @Test func torBoxListsVideosAndGivesALink() async throws {
        let http = StubHTTP { r in
            let text = r.url.contains("requestdl") ? #"{"success":true,"data":"https://cdn.test/f"}"#
                : r.url.contains("/torrents/") ? #"{"success":true,"data":[{"id":1,"name":"Pack","download_finished":true,"files":[{"id":2,"name":"Pack/E10.mkv","size":5},{"id":1,"name":"Pack/E2.mkv"},{"id":3,"name":"Pack/info.txt"}]},{"id":2,"name":"Going","files":[{"id":1,"name":"a.mkv"}]}]}"#
                : #"{"success":false,"detail":"no"}"#
            return HTTPResponse(status: 200, body: Data(text.utf8))
        }
        let cloud = TorBoxCloud(key: "k", http: http)
        let items = try await cloud.items()
        #expect(items.map(\.id) == ["torrents:1"] && items[0].videos.map(\.short) == ["E2.mkv", "E10.mkv"])
        #expect(try await cloud.link(items[0], items[0].videos[0]) == "https://cdn.test/f")
        #expect(http.sent.last!.url.contains("torrent_id=1&file_id=1"))
        let refused = TorBoxCloud(key: "k", http: StubHTTP { _ in HTTPResponse(status: 401, body: Data()) })
        await #expect(throws: TorBoxCloud.Failure.key) { try await refused.items() }
    }
}
