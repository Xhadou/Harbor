import Foundation
import Testing
@testable import HarborKit

/// What Trakt and Simkl give Home and My Library. The answers in tracker-shelves.json are the released app's.
struct TrackerShelvesTests {
    private static let golden = try! Golden.load("tracker-shelves")

    private func cache() -> SimklCache {
        var c = SimklCache()
        for (k, v) in Self.golden["items"]!.object! {
            c.items[k] = .init(kind: v["type"]!.text!, title: v["title"]!.text!, status: v["status"]!.text!, imdb: v["imdb"]?.text, tmdb: v["tmdb"]?.int, mal: v["mal"]?.int, kitsu: v["kitsu"]?.int)
        }
        return c
    }

    @Test func whatAirsNextOfWhatIsWatched() {
        let g = Self.golden
        let got = cache().upNext(g["pages"]!.array!, now: g["now"]!.int!, today: g["today"]!.int!)
        #expect(got.map(\.name) == g["upNext"]!.array!.map { $0.text! })
    }

    @Test func todaysTrendTakesTheKindsInTurn() {
        let got = SimklToday.trending(Self.golden["trending"]!["page"]), want = Self.golden["trending"]!["order"]!.array!
        #expect(got.map(\.name) == want.map { $0[1]!.text! })
        #expect(got.map(\.isMovie) == want.map { $0[0]!.text == "movie" })
        #expect(got.map(\.year) == want.map { $0[2]?.int })
        #expect(got.map(\.imdb) == want.map { $0[3]?.text })
        #expect(got.map(\.tmdb) == want.map { $0[4]?.int })
        #expect(got.first { $0.name == "Anime 1" }?.ids == ["mal:7", "kitsu:8"])
    }

    @Test func theListOnItsWayToTrakt() {
        let g = Self.golden["export"]!, plan = WatchlistMove(g["list"]!.array!.map { ($0["id"]!.text!, $0["type"]!.text!) })
        #expect(plan.films.map { JSON.object(["ids": .object($0)]) } == g["plan"]!["movies"]!.array!)
        #expect(plan.shows.map { JSON.object(["ids": .object($0)]) } == g["plan"]!["shows"]!.array!)
        #expect(plan.anime == g["plan"]!["skippedAnime"]!.int)
    }

    @Test func picturesAndCodes() {
        for f in Self.golden["faces"]!.array! { #expect(trackerFace(f[0]!.text) == f[1]?.text) }
        for c in Self.golden["codes"]!.array! { #expect(malCode(c[0]!.text!) == c[1]!.text) }
    }

    @Test func howLongAgo() {
        let day = 86_400_000
        #expect([0, 1, 2, 29, 30, 59, 60, 400].map { trackerAge(0, now: $0 * day).text } == ["today", "{n} day ago", "{n} days ago", "{n} days ago", "{n} month ago", "{n} month ago", "{n} months ago", "{n} months ago"])
        #expect(trackerAge(0, now: 400 * day).n == 13)
    }

    @Test func aTrackersOwnBesideTheProfiles() {
        func entry(_ id: String, _ date: Int, _ more: [String] = []) -> LibraryEntry { LibraryEntry(LibItem(id: id, name: id, type: "movie"), ids: [id] + more, date: date, watched: false, point: nil) }
        let got = LibraryEntry.beside([entry("tt1", 50), entry("tt2", 10)], [entry("tmdb:movie:1", 99, ["tt1"]), entry("tt3", 30), entry("tt3", 20)])
        #expect(got.map(\.id) == ["tt1", "tt3", "tt2"] && got.map(\.date) == [50, 30, 10])
    }

    @Test func simklsRowsAsSettingsWantThem() {
        #expect(!SimklShelves(settings: nil).on)
        let s = SimklShelves(settings: ["simklHomeRailsEnabled": true, "simklGranularFilters": ["shows": ["watching": false]]])
        #expect(s.on && !s.upNext && !s.trending && !s.showsWatching && s.showsPlanned && s.moviesPlanned && s.animeWatching)
    }

    // MARK: Asked and told

    private func lists(_ sessions: [Tracker], _ answer: @escaping @Sendable (HTTPRequest) -> (Int, String)) async -> (TrackerLists, Trackers, StubHTTP) { await TrackerListsTests().lists(sessions, answer) }

    private static func trakt(_ n: Int, _ kind: String, from: Int = 1) -> String {
        "[" + (from..<from + n).map { #"{"title":"T\#($0)","year":2000,"ids":{"imdb":"tt\#($0)"}}"# }.map { kind.isEmpty ? $0 : #"{"\#(kind)":\#($0)}"# }.joined(separator: ",") + "]"
    }

    @Test func traktsRowsNeedFour() async {
        let (l, _, _) = await lists([.trakt]) { r in
            if r.url.contains("/calendars/") { return (200, Self.trakt(3, "show")) }
            if r.url.contains("/recommendations/movies") { return (200, Self.trakt(5, "")) }
            return (500, "")
        }
        let b = browsing(web { _ in nil })
        let watchlist = (1...4).map { ListedTitle(name: "W\($0)", isMovie: false, imdb: "tt\($0)") }
        let got = await l.traktShelves(b, watchlist: watchlist)
        #expect(got.map(\.key) == ["trakt-watchlist", "trakt-recs-movies"])
        #expect(got.map(\.isMovies) == [false, true] && got[1].items.count == 5)
    }

    /// Taking a title off here never costs what Simkl knows was watched of it.
    @Test func whatSimklHasFurtherAlongIsLeftAlone() async {
        let answer: @Sendable (HTTPRequest) -> (Int, String) = { r in
            if r.url.contains("/sync/activities") { return (200, #"{"all":"2024-01-01T00:00:00Z"}"#) }
            if r.url.contains("/all-items/shows/") { return (200, #"{"shows":[{"status":"watching","show":{"title":"On","ids":{"simkl":1,"imdb":"tt1"}}},{"status":"plantowatch","show":{"title":"Planned","ids":{"simkl":2,"imdb":"tt2"}}}]}"#) }
            return (200, "{}")
        }
        func told(_ imdb: String, _ on: Bool) async -> [String] {
            let (l, _, http) = await lists([.trakt, .simkl], answer)
            await l.save(TrackedIds(imdb: imdb, isMovie: false, isAnime: false), on)
            return http.sent.filter { $0.method == "POST" && !$0.url.contains("activities") }.map { URL(string: $0.url)!.host()! + URL(string: $0.url)!.path() }.sorted()
        }
        #expect(await told("tt1", false) == ["api.trakt.tv/sync/watchlist/remove"])
        #expect(await told("tt1", true) == ["api.trakt.tv/sync/watchlist"])
        #expect(await told("tt2", false) == ["api.simkl.com/sync/history/remove", "api.trakt.tv/sync/watchlist/remove"])
        #expect(await told("tt3", true) == ["api.simkl.com/sync/add-to-list", "api.trakt.tv/sync/watchlist"])
    }

    @Test func aLongListGoesInHundreds() async throws {
        let plan = WatchlistMove((1...150).map { ("tt\($0)", "movie") } + [("tt900", "series")])
        let (l, _, http) = await lists([.trakt]) { r in
            let b = try! JSON(parsing: r.body!), films = b["movies"]?.array?.count ?? 0
            return films == 50 ? (500, "") : (201, #"{"added":{"movies":\#(films),"shows":\#(b["shows"]?.array?.count ?? 0)},"existing":{"movies":0}}"#)
        }
        #expect(try await l.export(plan) == 101)
        #expect(http.sent.count == 3)
        let (full, _, _) = await lists([.trakt]) { _ in (420, "") }
        await #expect { try await full.export(plan) } throws: { WatchlistMove.words($0).text.contains("limit") }
        #expect(WatchlistMove.words(BrowseFailure.refused(503)).n == 503)
        #expect(WatchlistMove.words(BrowseFailure.unreachable).text.hasPrefix("Couldn't reach"))
    }

    @Test func sinceWhenAndWhoseFace() async {
        let (_, t, _) = await lists([.trakt, .simkl, .mal, .aniList]) { r in
            if r.url.contains("trakt") { return (200, #"{"images":{"avatar":{"full":"//t.test/a"}}}"#) }
            if r.url.contains("simkl") { return (200, #"{"user":{"avatar":null}}"#) }
            if r.url.contains("myanimelist") { return (200, #"{"name":"u","picture":"https://m.test/a"}"#) }
            return (200, #"{"data":{"Viewer":{"avatar":{"large":null,"medium":"https://a.test/a"}}}}"#)
        }
        let t0 = 1_800_000_000_000
        #expect(await t.since("me", .trakt) == t0)
        #expect(await t.since("me", .mal) == t0)
        #expect(await t.since("me", .aniList) == t0)
        #expect(await t.since("me", .simkl) == nil)
        // One who uses the primary's sees the primary's date.
        #expect(await t.since("nobody", .trakt) == t0)
        #expect(await t.face("me", .trakt) == "https://t.test/a")
        #expect(await t.face("me", .simkl) == nil)
        #expect(await t.face("me", .mal) == "https://m.test/a")
        #expect(await t.face("me", .aniList) == "https://a.test/a")
    }

    // MARK: PublicMetaDB on Continue Watching

    @Test func publicMetasPlaces() {
        func place(_ id: String, _ n: Int?, _ pos: Int, _ dur: Int = 100, film: Bool = true, _ s: Int? = nil, _ e: Int? = nil) -> PmdbPlace {
            PmdbPlace(id: id, target: PmdbTarget(tmdb: n, isMovie: film, season: s, episode: e), pos: pos, dur: dur, title: nil, poster: nil, at: 1_700_000_000_000)
        }
        let got = TrackerPlaces.publicMeta([
            place("a", 5, 40), place("b", 5, 60), place("c", 6, 1), place("d", 7, 99), place("e", nil, 50), place("f", 8, 0, 0),
            place("g", 9, 30, film: false, 2, 3), place("h", 9, 30, film: false, 2, 4),
        ]) { $0 == "tmdb:tv:9" ? "tt9" : nil }
        #expect(got.map(\.place) == ["a", "g", "h"])
        #expect(got[0].item.id == "tmdb:movie:5" && got[0].item.name == "Movie (5)" && got[0].from == "publicmetadb" && got[0].alternates.isEmpty)
        #expect(got[1].item.id == "tt9" && got[1].item.state?.videoId == "tt9:2:3" && got[1].alternates == ["tmdb:tv:9"])
    }

    @Test func publicMetaIsAskedForAndKeptOutOfAPrivateRow() {
        #expect(!ContinueRules(settings: nil, apart: false).publicMeta)
        #expect(ContinueRules(settings: ["cwSources": ["publicmetadb": true]], apart: false).publicMeta)
        #expect(!ContinueRules(settings: ["cwSources": ["publicmetadb": true]], apart: true).publicMeta)
    }
}
