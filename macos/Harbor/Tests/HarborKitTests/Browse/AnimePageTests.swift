import Foundation
import Testing
@testable import HarborKit

func animeEntry(_ id: Int, _ name: String, _ more: JSON.Object = [:]) -> JSON {
    .object((["mal_id": JSON(id), "title": .string(name), "type": "TV", "images": ["jpg": ["large_image_url": .string("/a\(id).jpg")]], "score": 8.0] as JSON.Object).merging(more))
}

func aniListMedia(_ id: Int, _ name: String, mal: Int? = nil, _ more: JSON.Object = [:]) -> JSON {
    .object((["id": JSON(id), "idMal": JSON(mal), "title": ["english": .string(name)], "coverImage": ["large": "c"], "bannerImage": "banner", "format": "TV"] as JSON.Object).merging(more))
}

struct AnimePageTests {
    /// 25 titles of its own for every list and page; AniList has its own two charts.
    static func answer(_ q: WebAsk) -> JSON? {
        if q.host == "graphql.anilist.co" { return ["data": ["Page": ["media": .array((1...20).map { aniListMedia($0, "Chart \($0)", mal: 9000 + $0) })]]] }
        guard q.host == "api.tenrai.org" else { return nil }
        let from = Int(Chance.hash(q.path + q.query.filter { $0.key != "page" }.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined()) % 9000) * 1000 + q.page * 25
        return ["data": .array((0..<25).map { animeEntry(from + $0, "Show \(from + $0)x", ["members": 9000, "scored_by": 5000]) })]
    }

    @Test func thePageHasTheMacsRowsInOrder() async {
        let http = web(Self.answer)
        let page = await browsing(http, key: nil).anime().load()
        #expect(page.state == .ready && page.hero.map(\.name).first == "Chart 1" && page.hero.count == 12)
        #expect(page.rows.map(\.key) == [
            "anilistTrending", "anilistTop100", "airing", "top-airing", "upcoming", "top-tv", "top-movies", "popular", "all-time", "gems",
            "era-2020s", "era-2010s", "era-2000s", "era-1990s", "genre-action", "genre-romance", "genre-slice", "genre-mecha", "genre-fantasy", "genre-scifi", "genre-psych", "genre-horror",
        ])
        #expect(page.rows.filter(\.ranked).map(\.key) == ["top-airing", "top-tv"])
        #expect(page.rows[2].items.count == 25 && page.rows[2].hasMore && page.rows[2].items[0].id.hasPrefix("mal:"))
        #expect(http.sent.contains { $0.url == "https://api.tenrai.org/v1/top/anime?filter=airing&limit=25&sfw=true&page=1" })
        #expect(http.sent.contains { $0.url == "https://api.tenrai.org/v1/anime?genres=24&order_by=score&sort=desc&min_score=7&limit=25&sfw=true&page=1" })
    }

    @Test func aShowAndItsSeasonsAreOneTitleInEachPoolOfRows() async {
        let http = web { q in
            guard q.host == "api.tenrai.org" else { return nil }
            if q.page > 1 { return ["data": []] }
            switch q.path {
            case "/v1/seasons/now": return ["data": [animeEntry(2, "Bleach Season 2", ["year": 2006]), animeEntry(1, "Bleach", ["year": 2004]), animeEntry(3, "Naruto")]]
            case "/v1/seasons/upcoming": return ["data": [animeEntry(5, "Bleach Season 9")]]
            case "/v1/top/anime": return ["data": [animeEntry(4, "Bleach: Part 3"), animeEntry(6, "One Piece")]]
            case "/v1/anime" where q.query["genres"] == "1": return ["data": [animeEntry(1, "Bleach")]]
            default: return ["data": []]
            }
        }
        let rows = await browsing(http).anime().load().rows
        func names(_ key: String) -> [String] { rows.first { $0.key == key }?.items.map(\.name) ?? [] }
        #expect(names("airing") == ["Bleach", "Naruto"] && names("top-airing") == ["One Piece"])
        #expect(names("upcoming") == ["Bleach Season 9"], "what is announced keeps its own name")
        #expect(names("genre-action") == ["Bleach"], "another pool")
        #expect(rows.first { $0.key == "popular" } == nil, "nothing left to show")
    }

    @Test func theSecondMirrorStandsInAndTheFirstIsLeftAloneForAMinute() async throws {
        let time = TestClock(testNoon)
        let http = web { $0.host == "api.tenrai.org" ? nil : ["data": [animeEntry(1, "A")]] }
        let down = StubHTTP { r in r.url.contains("tenrai") ? HTTPResponse(503, "") : try await http.send(r) }
        let waits = Locked([Int]())
        let lists = AnimeCatalogs(http: down, hideAdult: true, clock: BrowseClock(now: time.read, zone: .gmt), sleep: { ms in waits.withLock { $0.append(ms) } })
        #expect(try await lists.list("/seasons/now").map(\.id) == ["mal:1"])
        _ = try await lists.list("/top/anime")
        #expect(down.sent.map { WebAsk($0.url).host } == ["api.tenrai.org", "jikanfortheweebs.midnightignite.me", "jikanfortheweebs.midnightignite.me"])
        #expect(waits.withLock { $0 } == [1100])
        _ = try await lists.list("/seasons/now")
        #expect(down.sent.count == 3, "kept for six hours")
        time.advance(60_001)
        _ = try await lists.list("/seasons/upcoming")
        #expect(WebAsk(down.sent[3].url).host == "api.tenrai.org")
    }

    @Test func bothMirrorsDownIsAFailure() async {
        let page = await browsing(StubHTTP { _ in HTTPResponse(500, "") }).anime().load()
        #expect(page.state == .failed(.refused(500)) && page.rows.isEmpty)
    }

    @Test func hiddenGemsAreLittleSeenAndNoSequels() async throws {
        let http = web { q in
            q.page == 1 ? ["data": [
                animeEntry(1, "Popular", ["members": 400_000, "scored_by": 9000]), animeEntry(2, "Unrated", ["members": 10, "scored_by": 10]),
                animeEntry(3, "Quiet", ["members": 90_000, "scored_by": 9000, "score": 7.9]), animeEntry(4, "Quiet Season 2", ["members": 9000, "scored_by": 9000]),
            ]] : ["data": [animeEntry(5, "Better", ["members": 90_000, "scored_by": 9000, "score": 8.6]), animeEntry(3, "Quiet", ["members": 90_000, "scored_by": 9000, "score": 7.9])]]
        }
        #expect(try await browsing(http).animeCatalogs.gems(1).map(\.name) == ["Better", "Quiet"])
        #expect(http.sent.map { WebAsk($0.url).page } == [1, 2])
    }

    @Test func adultTitlesStayOut() async throws {
        let http = web { _ in ["data": [animeEntry(1, "Fine"), animeEntry(2, "H3ntai Club"), animeEntry(3, "Other", ["title_japanese": "Naked"]), animeEntry(4, "X", ["rating": "Rx - Hentai"])]] }
        #expect(try await browsing(http).animeCatalogs.list("/seasons/now").map(\.id) == ["mal:1"])
        #expect(try await browsing(http, settings: ["hideContent": ["adult": false]]).animeCatalogs.list("/seasons/now").map(\.id) == ["mal:1", "mal:2", "mal:3"])
        #expect(AdultText.matches("P0rn Star") && AdultText.matches("Un-cen-sored") && AdultText.matches("Sex Education") && !AdultText.matches("Assassin's Class", "Essex", nil))
    }

    @Test func aniListSaysStopAndIsLeftAloneForAMinute() async throws {
        let time = TestClock(testNoon)
        let busy = StubHTTP { _ in HTTPResponse(429, "") }
        let a = AniListBrowse(http: busy, clock: BrowseClock(now: time.read, zone: .gmt))
        for _ in 0..<3 { await #expect(throws: BrowseFailure.refused(429)) { try await a.chart("SCORE_DESC") } }
        #expect(busy.sent.count == 1)
        time.advance(60_001)
        await #expect(throws: BrowseFailure.refused(429)) { try await a.chart("SCORE_DESC") }
        #expect(busy.sent.count == 2)
    }

    @Test func aChartsTitle() throws {
        let m = try #require(AniListBrowse.Media(aniListMedia(7, "Frieren Season 2", mal: 52991, [
            "description": "One<br>two <i>three</i>", "averageScore": 91, "seasonYear": 2026, "countryOfOrigin": "JP", "status": "NOT_YET_RELEASED",
        ])))
        #expect(m.meta.id == "mal:52991" && m.meta.description == "One two three" && m.meta.imdbRating == "9.1" && m.meta.releaseInfo == "2026" && m.unreleased)
        #expect(AniListBrowse.Media(aniListMedia(7, "X", ["format": "MOVIE"]))?.meta.id == "anilist:7")
        #expect(Browsing.franchises([m, m]).map(\.name) == ["Frieren"])
    }

    @Test func theBigPictureLeavesOutTheCountriesTurnedOff() async {
        let http = web { q in q.host == "graphql.anilist.co" ? ["data": ["Page": ["media": [aniListMedia(1, "A", mal: 1, ["countryOfOrigin": "CN"]), aniListMedia(2, "B", mal: 2), aniListMedia(3, "C", mal: 3, ["bannerImage": .null])]]]] : ["data": []] }
        #expect(await browsing(http, settings: ["animeExcludeOrigins": ["CN"]]).anime().load().hero.map(\.name) == ["B"])
    }

    @Test func aKidsAnimePageIsTheKidsPage() async {
        let http = web(BrowsePageTests.lists)
        let page = await browsing(http, profile: child(5)).anime().load()
        #expect(page.rows.map(\.title) == kidRows(5).map(\.title) && http.sent.allSatisfy { $0.url.contains("themoviedb") })
        #expect(try! await browsing(http, profile: child(5)).animeShelves(mal: TrackerSession(access: "t"), aniList: nil).isEmpty)
    }

    @Test func theProfilesOwnLists() async throws {
        @Sendable func entry(_ id: Int, _ status: String, _ at: String) -> JSON {
            ["node": ["id": JSON(id), "title": .string("A\(id)"), "mean": 8.25, "main_picture": ["medium": "m"], "my_list_status": ["status": .string(status), "updated_at": .string(at)]]]
        }
        let http = StubHTTP { r in
            if r.url.contains("offset=2") { return HTTPResponse(200, JSON.object(["data": [entry(3, "watching", "2026-12-01T00:00:00+00:00"), entry(1, "watching", "")], "paging": [:]]).serialized) }
            if r.url.contains("myanimelist") {
                return HTTPResponse(200, JSON.object([
                    "data": [entry(1, "watching", "2026-01-01T00:00:00+00:00"), entry(2, "plan_to_watch", "2026-01-01T00:00:00+00:00")],
                    "paging": ["next": "https://api.myanimelist.net/v2/users/@me/animelist?offset=2"],
                ]).serialized)
            }
            let lists: JSON = [
                ["status": "COMPLETED", "entries": [["media": aniListMedia(1, "Done")]]], ["status": "COMPLETED", "entries": [["media": aniListMedia(1, "Done")], ["media": aniListMedia(2, "Film")]]],
                ["status": "CURRENT", "entries": [["media": aniListMedia(3, "Now", mal: 33)]]], ["status": .null, "name": "Best", "isCustomList": true, "entries": [["media": aniListMedia(1, "Done")]]],
            ]
            return HTTPResponse(200, JSON.object(["data": ["MediaListCollection": ["lists": lists]]]).serialized)
        }
        let rows = try await browsing(http).animeShelves(mal: TrackerSession(access: "mal-token"), aniList: TrackerSession(access: "ani-token", userId: 5))
        #expect(rows.map(\.title) == ["Your MAL: Watching", "Your MAL: Plan to Watch", "Your AniList: Watching", "Your AniList: Completed", "Your AniList: Best"])
        #expect(rows[0].items.map(\.id) == ["mal:3", "mal:1"] && rows[2].items.map(\.id) == ["mal:33"] && rows[3].items.map(\.name) == ["Done", "Film"])
        // What AniList's viewers recommend is asked without the sign-in.
        let open = http.sent.filter { $0.headers["Authorization"] == nil }
        #expect(open.count == 1 && open.allSatisfy { String(decoding: $0.body ?? Data(), as: UTF8.self).contains("mediaRecommendation") })
        #expect(http.sent.filter { $0.headers["Authorization"] != nil }.allSatisfy { $0.headers["Authorization"] == ($0.url.contains("myanimelist") ? "Bearer mal-token" : "Bearer ani-token") })
    }

    @Test func theSignInOnlyGoesToMyAnimeList() async throws {
        let http = StubHTTP { _ in HTTPResponse(200, #"{"data":[],"paging":{"next":"https://elsewhere.example/v2/users"}}"#) }
        _ = try await browsing(http).animeShelves(mal: TrackerSession(access: "t"), aniList: nil)
        #expect(http.sent.count == 1)
        await #expect(throws: BrowseFailure.refused(401)) { try await browsing(StubHTTP { _ in HTTPResponse(401, "") }).animeShelves(mal: TrackerSession(access: "t"), aniList: nil) }
    }
}

struct AddonCatalogueTests {
    static func addon(_ id: String, _ catalogs: [JSON], url: String? = nil) -> JSON.Object {
        ["transportUrl": .string(url ?? "https://\(id).example/manifest.json"), "manifest": ["id": .string(id), "name": .string(id.uppercased()), "catalogs": .array(catalogs)]]
    }

    @Test func whatOpensWithoutBeingSearched() {
        let list = AddonCatalogue.of([Self.addon("one", [
            ["type": "movie", "id": "top", "name": "Popular", "extra": [["name": "Genre", "options": ["Action", "Sci-Fi"]], ["name": "skip"]]],
            ["type": "movie", "id": "find", "name": "Search", "extra": [["name": "search", "isRequired": true]]],
            ["type": "series", "id": "year", "name": "By year", "extra": [["name": "year", "isRequired": true, "options": ["2026", "2025"]]]],
            ["type": "series", "id": "ids", "name": "Ids", "extra": [["name": "lastVideosIds", "isRequired": true]]],
            ["type": "addon_catalog", "id": "all", "name": "Addons"], ["type": "movie", "id": "nameless"], "nonsense",
        ]), ["transportUrl": "x"]])
        #expect(list.map(\.key) == ["one-movie-top", "one-series-year"] && list[0].addon == "ONE" && list[0].genres == ["Action", "Sci-Fi"])
        #expect(list[0].path(genre: nil, skip: 0) == "catalog/movie/top.json")
        #expect(list[0].path(genre: "Sci-Fi & more", skip: 40) == "catalog/movie/top/Genre=Sci-Fi%20%26%20more&skip=40.json")
        #expect(list[1].path(genre: nil, skip: 20) == "catalog/series/year/year=2026&skip=20.json")
    }

    @Test func anAddonsSignInStaysAtTheEndOfItsAddress() {
        #expect(addonBase("https://a.example/cfg/manifest.json") == "https://a.example/cfg" && addonBase("https://a.example/manifest.json/") == "https://a.example")
        #expect(addonURL(addonBase("https://a.example/cfg/manifest.json?token=1"), "catalog/movie/top.json") == "https://a.example/cfg/catalog/movie/top.json?token=1")
    }

    @Test func pagesAreAsLongAsTheAddonMakesThem() async {
        let http = web { q in
            let skip = q.path.range(of: "skip=").flatMap { Int(q.path[$0.upperBound...].prefix { $0.isNumber }) } ?? 0
            return ["metas": .array((skip..<(skip + 15)).map { ["id": .string("tt\($0)"), "type": "movie", "name": "N", "poster": "p"] })]
        }
        let c = AddonCatalogue.of([Self.addon("one", [["type": "movie", "id": "top", "name": "Popular"]])])[0]
        let b = browsing(http)
        let spec = b.row(of: c)
        #expect(spec.addon == "ONE")
        _ = try! await (spec.fetch(1), spec.fetch(2))
        #expect(try! await spec.fetch(3).first?.id == "tt30")
        let grid = b.grid(of: c)
        await grid.more()
        #expect(await grid.more().items.map(\.id).last == "tt29")
        // A kid's profile gets none of them without a rating.
        #expect(await browsing(http, profile: child(8), key: nil).grid(of: c).more().items.isEmpty)
    }

    @Test func onlyAnimeCataloguesJoinTheAnimePageOnce() async {
        let http = web { q in
            if q.host != "one.example" { return q.host == "graphql.anilist.co" ? ["data": ["Page": ["media": []]]] : ["data": []] }
            let kitsu = q.path.contains("mixed")
            return ["metas": .array((1...4).map { ["id": .string(kitsu ? "kitsu:\($0)" : "tt\($0)"), "type": "series", "name": .string($0 == 4 ? "Hentai" : "N\($0)"), "poster": "p"] })]
        }
        let list = AddonCatalogue.of([Self.addon("one", [
            ["type": "anime", "id": "a", "name": "Seasonal"], ["type": "series", "id": "mixed", "name": "Picks"], ["type": "series", "id": "plain", "name": "Drama"],
            ["type": "series", "id": "cr", "name": "Crunchyroll shows"], ["type": "anime", "id": "again", "name": "Upcoming Season"],
        ])])
        let page = await browsing(http).anime(addons: list).load()
        #expect(page.rows.map(\.key) == ["addon:one-anime-a", "addon:one-series-mixed", "addon:one-series-cr"])
        #expect(page.rows.allSatisfy { $0.items.count == 3 && $0.addon == "ONE" })
        #expect(AddonCatalogue.plainName("Popular TV Shows") == AddonCatalogue.plainName("popular"))
    }

    @Test func pinnedCataloguesKeepTheMacsShapeAndWhatIsUnknown() async {
        let store = MemoryStore(["harbor.pinnedcatalogs.v1": #"[{"id":"x","source":"mal","name":"Mine","params":{"railKey":"watching"},"later":7},{"id":"old","source":"catalog","name":"Old","section":"movies","params":{"base":"https://one.example","type":"movie","id":"old"}}]"#])
        var pins = PinnedCatalogues(store)
        let c = AddonCatalogue.of([Self.addon("one", [["type": "movie", "id": "top", "name": "Popular"]])])[0]
        #expect(pins.sections(c.key).isEmpty && pins.sections("old") == [.movies] && pins.sections("x") == [.home])
        let pinned = pins.pin(c, to: [.shows, .movies])
        #expect(pinned)
        pins.save(store)
        let saved = JSON.parse(store.string("harbor.pinnedcatalogs.v1")!).array ?? []
        #expect(saved[0]["later"] == 7 && saved[0]["source"] == "mal")
        #expect(saved[2] == ["id": "one-movie-top", "source": "catalog", "name": "Popular", "sections": ["movies", "shows"], "params": ["base": "https://one.example", "type": "movie", "id": "top"]])
        let b = browsing(web { _ in ["metas": [["id": "tt1", "type": "movie", "name": "N", "poster": "p"]]] }, key: nil)
        let rows = PinnedCatalogues(store).rows(.movies, b)
        #expect(rows.map(\.key) == ["pinned:old", "pinned:one-movie-top"])
        #expect(await b.movies(lead: rows).load().rows.first?.items.count == 1, "a pinned row shows however short it is")
        pins.pin(c, to: [])
        #expect(pins.sections(c.key).isEmpty)
        for i in 0..<20 { pins.pin(AddonCatalogue.of([Self.addon("a\(i)", [["type": "movie", "id": "top", "name": "P"]])])[0], to: [.home]) }
        let thirteenth = pins.pin(c, to: [.home])
        #expect(pins.isFull && !thirteenth)
    }

    @Test func aCancelledWaitGivesUpItsPlace() async throws {
        let gate = RequestGate(1)
        let (entered, enter) = AsyncStream<Void>.makeStream(), (released, release) = AsyncStream<Void>.makeStream()
        let first = Task { try await gate.run { enter.finish(); for await _ in released {}; return 1 } }
        for await _ in entered {}
        // The place is held until it is let go below, so the second can only end by being cancelled.
        let second = Task { try await gate.run { 2 } }
        for _ in 0..<50 { await Task.yield() }
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        let last = Task { try await gate.run { 3 } }
        release.finish()
        let one = try await first.value, third = try await last.value
        #expect(third == 3 && one == 1)
    }
}
