import Foundation
import Testing
@testable import HarborKit

private func hit(_ name: String, _ kitsu: Int, _ year: String?, format: String? = "TV") -> AnimeHit {
    AnimeHit(meta: Meta(id: "kitsu:\(kitsu)", type: "series", name: name, releaseInfo: year), format: format, mal: kitsu)
}

// search-top-match.test.ts
struct TopMatchTests {
    @Test func anExactOrPrefixAnimeTitleBecomesTheTopMatch() {
        let hits = [
            hit("Rascal Does Not Dream of Santa Claus", 48917, "2025"), hit("Rascal Does Not Dream of Bunny Girl Senpai", 41056, "2018"),
            hit("Bleach: Thousand-Year Blood War", 41467, "2022"), hit("Bleach: Thousand-Year Blood War - The Separation", 49900, "2023"),
        ]
        #expect(animeTopMatch(hits, "Rascal Does Not Dream of Santa Claus")?.id == "kitsu:48917")
        #expect(animeTopMatch(hits, "rascal does not dream of")?.id == "kitsu:41056")
        #expect(animeTopMatch(hits, "santa claus")?.id == "kitsu:48917")
        #expect(animeTopMatch(hits, "bleach thousand")?.meta.name == "Bleach: Thousand-Year Blood War")
        #expect(animeTopMatch(hits, "claus") == nil && animeTopMatch(hits, " - ") == nil)
    }

    @Test func aSharedTitleIgnoresPunctuation() {
        #expect(sameSearchTitle("Bleach", "bleach") && !sameSearchTitle("Bleach", "bleach thousand"))
        #expect(!sameSearchTitle("Rascal Does Not Dream of Bunny Girl Senpai", "rascal santa claus") && !sameSearchTitle(nil, ""))
    }

    @Test func aFilmIsAnAnimesTwinOnlyWhenTitleAndYearAgree() {
        let anime = [hit("DUNE", 1, "2009"), hit("One Piece", 2, "1999"), hit("Mushishi", 3, "")]
        func twin(_ name: String, _ year: String? = nil, _ of: [AnimeHit]? = nil) -> Bool { isAnimeTwin(meta("tt1", name, year: year), of ?? anime) }
        #expect(!twin("Dune", "2021") && twin("One Piece", "1999-") && twin("One Piece", "2000") && !twin("One Piece", "2023-"))
        #expect(twin("One Piece") && twin("Mushishi", "2005") && !isAnimeTwin(Meta(id: "a"), anime) && !twin("Arrival", "2016"))
        // A music video often has no year at all; it is still not the film.
        let video = [hit("DUNE", 4, nil, format: "MUSIC")]
        #expect(!twin("Dune", "2021", video) && !twin("Dune", nil, video))
    }

    @Test func aMusicVideoDoesNotOutrankTheFilmThatSharesItsTitle() {
        let video = hit("DUNE", 1, "2009", format: "MUSIC"), film = meta("tt1160419", "Dune", year: "2021"), sequel = meta("tt15239678", "Dune: Part Two")
        #expect(chooseTopMatch(configured: nil, anime: [video], query: "dune", movies: [sequel, film], shows: [])?.id == "tt1160419")
        #expect(chooseTopMatch(configured: nil, anime: [video], query: "dune", movies: [sequel], shows: [])?.id == "kitsu:1")
    }

    @Test func aTelevisionAnimeKeepsTheTopAndAConfiguredExactMatchWins() {
        let show = hit("One Piece", 2, "1999"), live = meta("tt11737520", "One Piece", type: "series")
        #expect(chooseTopMatch(configured: nil, anime: [show], query: "one piece", movies: [], shows: [live])?.id == "kitsu:2")
        #expect(chooseTopMatch(configured: live, anime: [show], query: "one piece", movies: [], shows: []) == live)
        #expect(chooseTopMatch(configured: nil, anime: [], query: "one piece", movies: [], shows: []) == nil)
    }

    @Test func anAddonsMatchIsTheFirstAddonsClosest() {
        let a = [meta("1", "The Batman Files"), meta("2", "Batman Begins"), meta("3", "Batman"), meta("4", "Batman", type: "channel")]
        #expect(addonTopMatch([[], a, [meta("9", "Batman")]], "batman")?.id == "3" && addonTopMatch([[]], "x") == nil)
    }

    @Test func mergingKeepsEachTitleOnce() {
        #expect(mergeMetas([meta("a")], [meta("a"), Meta(name: "x"), meta("b")]).map(\.id) == ["a", "b"])
        #expect(mergeMetas([], (0..<150).map { meta("\($0)") }).count == 20 && mergeMetas([], (0..<150).map { meta("\($0)") }, most: 5).count == 5)
        let list = [meta("1", "Dune", year: "1984"), meta("2", "DUNE!", year: "2021-"), meta("3", "Dune", year: "2021"), meta("4", "Dune"), meta("5", "デューン"), meta("6", "デューン")]
        #expect(dedupeByTitle(list).map(\.id) == ["1", "2", "5", "6"])
    }

    @Test func wordsThatNameAGenreOrAYear() {
        #expect(SearchIntent.of(" 1999 ")?.filter == .year(1999) && SearchIntent.of("1899") == nil && SearchIntent.of("19999") == nil)
        #expect(SearchIntent.of("Horror")?.label == "Horror movies" && SearchIntent.of("horror movies")?.kind == "movie")
        #expect(SearchIntent.of("comedy shows")?.kind == "tv" && SearchIntent.of("sci-fi & fantasy")?.kind == "tv" && SearchIntent.of("dune") == nil)
    }

    @Test func aSlipOfTheKeysStillFindsThePerson() {
        #expect(nameClose("Christopher Nolan", to: "cristopher nolan") && nameClose("Zendaya", to: "zendaya coleman") && !nameClose("Tom Hanks", to: "tom hardy jr") && !nameClose("", to: "a"))
    }
}

struct RecentSearchTests {
    @Test func eachProfileKeepsItsLastEight() {
        let store = MemoryStore()
        let mine = RecentSearches(store, profile: "a"), theirs = RecentSearches(store, profile: "b")
        for i in 1...10 { mine.add("query \(i)") }
        #expect(mine.list.count == 8 && mine.list.first == "query 10" && theirs.list.isEmpty)
        mine.add("  QUERY 5 ")
        #expect(mine.list.first == "QUERY 5" && mine.list.count == 8 && !mine.list.contains("query 5"))
        mine.remove("QUERY 5")
        #expect(mine.list.count == 7)
        #expect(JSON.parse(store.string("harbor.search.recent.a")!).array?.first == "query 10", "the Mac app's own list")
        mine.clear()
        #expect(mine.list.isEmpty)
    }

    @Test func aPastedLinkIsNotKept() {
        let store = MemoryStore(["harbor.search.recent.a": #"["dune","magnet:?xt=1",4,"https://a.example/film.mkv?token=1"]"#])
        let r = RecentSearches(store, profile: "a")
        #expect(r.list == ["dune"])
        for q in ["magnet:?xt=urn", String(repeating: "a1", count: 20), "https://a.example/x.mp4", "   "] { r.add(q) }
        #expect(r.list == ["dune"])
        r.add("https://a.example/page")
        #expect(r.list.count == 2)
    }
}

struct TitleSearchTests {
    static let addons: [JSON.Object] = ["one", "two", "three"].map { id in
        AddonCatalogueTests.addon(id, [
            ["type": "movie", "id": "find", "extra": [["name": "search"]]], ["type": "Channel", "id": "tv", "extraSupported": ["search"]], ["type": "movie", "id": "top", "name": "Top"],
        ])
    }

    static func tmdb(_ q: WebAsk) -> JSON? {
        switch q.path {
        case "search/multi": return results([
            film(1, "Dune", ["media_type": "movie", "popularity": 50, "release_date": "2021-10-01"]), show(2, "Dune: Prophecy", ["media_type": "tv", "popularity": 80]),
            film(3, "No Poster", ["media_type": "movie", "poster_path": .null, "popularity": 900]),
            ["media_type": "person", "id": 9, "name": "Dune Doe", "popularity": 1, "known_for": [["title": "A"], ["name": "B"], ["title": "C"]]],
        ])
        case "search/person": return results([["id": 10, "name": "Dun Doe", "popularity": 4, "known_for_department": "Directing"], ["id": 11, "name": "Somebody Else"], ["id": 9, "name": "Dune Doe"]])
        default: return nil
        }
    }

    @Test func everySourceIsMergedIntoOneAnswer() async {
        let http = web { q in
            switch q.host {
            case "api.themoviedb.org": return Self.tmdb(q)
            case "v3-cinemeta.strem.io": return ["metas": q.path.contains("movie") ? [["id": "tt1", "name": "DUNE", "type": "movie", "releaseInfo": "2021"], ["id": "tt2", "name": "Dune", "type": "movie", "releaseInfo": "1984"]] : []]
            case "graphql.anilist.co": return ["data": ["Page": ["media": [aniListMedia(1, "DUNE", mal: 5, ["format": "MUSIC", "seasonYear": 2009])]]]]
            case "api.tenrai.org": return ["data": [animeEntry(5, "Dune (again)"), animeEntry(6, "Dune Buggy")]]
            case "kitsu.io": return ["data": [["id": "77", "attributes": ["canonicalTitle": "Dune Kitsu", "subtype": "movie", "averageRating": "81.2"]], ["id": "78", "attributes": ["canonicalTitle": "Never", "ageRating": "R18"]]]]
            case "one.example": return ["metas": q.path.contains("/tv/") ? [["id": "ch1", "name": "Dune TV"]] : [["id": "tt2", "name": "Dune", "type": "movie", "releaseInfo": "1984"], ["id": "one:1", "name": "Dune Extras", "type": "movie"]]]
            case "two.example": return ["metas": []]
            default: return nil
            }
        }
        let search = TitleSearch(browsing: browsing(http), addons: Self.addons)
        await search.type("Dune")
        let s = await search.finished()
        #expect(s.status == .done && !s.noResults)
        #expect(s.results.movies.map(\.id) == ["tmdb:movie:1", "tt2", "one:1"] && s.results.shows.map(\.id) == ["tmdb:tv:2"])
        #expect(s.results.top?.id == "tmdb:tv:2", "TMDB's most popular; the music video of the name gives way")
        #expect(s.results.anime.map(\.id) == ["mal:5", "mal:6", "kitsu:77"] && s.results.anime[2].meta.imdbRating == "8.1")
        #expect(s.results.people.map(\.name) == ["Dune Doe"] && s.results.people[0].knownFor == "A, B")
        #expect(s.results.addons.map(\.state) == [.ok, .empty, .failed] && s.results.addons[0].titles.map(\.id) == ["ch1"])
        #expect(s.results.addons[0].titles[0].type == "Channel")
        #expect(http.sent.filter { $0.url.contains("one.example") }.count == 2, "each catalogue is asked once")
        #expect(http.sent.contains { $0.url == "https://one.example/catalog/movie/find/search=Dune.json" })
    }

    @Test func aFullNameIsLookedForAmongPeopleToo() async {
        let http = web { Self.tmdb($0) }
        let search = TitleSearch(browsing: browsing(http), addons: [])
        await search.type("dune  doe")
        let s = await search.finished()
        #expect(s.results.people.map(\.id) == [10, 9] && s.results.people[0].knownFor == "Directing")
        #expect(http.sent.contains { WebAsk($0.url).path == "search/person" && WebAsk($0.url).query["query"] == "dune" })
    }

    @Test func aLaterQueryStopsTheOneBefore() async {
        let http = StubHTTP { r in
            if r.url.contains("slow") { try await Task.sleep(for: .seconds(60)) }
            return HTTPResponse(200, Self.tmdb(WebAsk(r.url))?.serialized ?? "{}")
        }
        let b = browsing(http)
        let search = TitleSearch(browsing: b, addons: [])
        await search.type("slow")
        try? await Task.sleep(for: .milliseconds(60))
        #expect(await search.shown.status == .loading)
        let start = ContinuousClock.now
        await search.type("dune")
        #expect(await search.shown.results.isEmpty, "nothing of the old query stays")
        let s = await search.finished()
        #expect(s.query == "dune" && s.status == .done && s.results.movies.count == 1 && ContinuousClock.now - start < .seconds(30))
    }

    @Test func onlyThePauseInTypingStartsASearch() async {
        let http = web { Self.tmdb($0) }
        let b = Browsing(profile: grownUp, settings: ["hideContent": ["anime": true]], tmdbKey: "k", http: http, clock: clock())
        let search = TitleSearch(browsing: b, addons: [])
        for t in ["d", "du", "dun", "dune"] { await search.type(t) }
        #expect(await search.shown.status == .typing && http.sent.isEmpty)
        let s = await search.finished()
        #expect(s.results.top != nil && http.sent.allSatisfy { !$0.url.contains("query=d&") && !$0.url.contains("query=dun&") })
        let asked = http.sent.filter { $0.url.contains("themoviedb") }.count
        await search.type("  DUNE ")
        #expect(await search.shown.status == .done, "the same search, however it is typed")
        await search.type("")
        #expect(await search.shown == TitleSearch.Shown())
        await search.type("dune")
        _ = await search.finished()
        #expect(http.sent.filter { $0.url.contains("themoviedb") }.count == asked, "a minute's answers are kept")
    }

    @Test func anOutageIsNotNothingFound() async {
        let search = TitleSearch(browsing: browsing(StubHTTP { _ in HTTPResponse(500, "") }), addons: Self.addons)
        await search.type("batman")
        let s = await search.finished()
        #expect(s.results.tmdbUnavailable && s.results.isEmpty && !s.noResults && s.results.addons.allSatisfy { $0.state == .failed })
        let empty = TitleSearch(browsing: browsing(web { _ in ["results": [], "metas": [], "data": []] }), addons: [])
        await empty.type("batman")
        #expect(await empty.finished().noResults)
        let keyless = TitleSearch(browsing: browsing(web { _ in ["metas": [], "data": []] }, key: nil), addons: [])
        await keyless.type("batman")
        #expect(await keyless.finished().noResults)
    }

    @Test func slowAddonsShowTheirPlaceFromTheStart() async {
        let http = StubHTTP { r in
            if r.url.contains("two.example") { try await Task.sleep(for: .milliseconds(150)) }
            return HTTPResponse(200, #"{"metas":[{"id":"x\#(WebAsk(r.url).host)","name":"X","type":"movie"}]}"#)
        }
        let search = TitleSearch(browsing: browsing(http, settings: ["hideContent": ["anime": true]], key: nil), addons: Self.addons)
        var seen: [[SearchResults.AddonAnswer.State]] = []
        let updates = await search.updates()
        await search.type("x")
        for await s in updates {
            let now = s.results.addons.map(\.state)
            if s.query == "x", seen.last != now, !now.isEmpty { seen.append(now) }
            if s.status == .done { break }
        }
        #expect(seen.allSatisfy { $0.count == 3 } && seen.contains([.ok, .pending, .ok]) && seen.last == [.ok, .ok, .ok])
    }

    // aiometadata-search-cap.test.mjs
    @Test func aioMetadataKeepsItsLongerAnswer() async {
        let http = web { q in q.host.hasSuffix("example") ? ["metas": .array((0..<150).map { ["id": .string((q.path.contains("channel") ? "ch" : "tt") + "\($0)"), "name": .string("Result \($0)"), "type": "movie"] })] : nil }
        for (id, most, group) in [("COM.AIO.METADATA", 100, 100), ("aio-metadata-other", 20, 14)] {
            let search = TitleSearch(browsing: browsing(http, key: nil), addons: [AddonCatalogueTests.addon(id, [["type": "channel", "id": "tv", "extra": [["name": "search"]]], ["type": "movie", "id": "movies", "extra": [["name": "search"]]]], url: "https://a.example/manifest.json")])
            await search.type("test")
            let r = await search.finished().results
            #expect(r.movies.count == most && r.addons[0].state == .ok && r.addons[0].titles.count == group)
        }
    }

    @Test func aKidsProfileFindsNothingAndAsksNobody() async {
        let http = web { Self.tmdb($0) }
        let search = TitleSearch(browsing: browsing(http, profile: child(12)), addons: Self.addons)
        await search.type("dune")
        #expect(await search.finished().results.isEmpty && http.sent.isEmpty)
        #expect(try! await browsing(http, profile: child(12)).searchAnime("dune").isEmpty)
    }

    /// Where a child may search, each title is asked about, and nobody but TMDB and Cinemeta is.
    @Test func aChildsOwnSearchFindsOnlyWhatItsAgeMaySee() async {
        let http = web { q in
            guard q.host == "api.themoviedb.org" else { return nil }
            if q.path.hasSuffix("search/multi") {
                return results([["id": 1, "media_type": "movie", "title": "Dune Pups", "poster_path": "/a.jpg", "popularity": 1], ["id": 2, "media_type": "movie", "title": "Dune", "poster_path": "/b.jpg", "popularity": 9],
                                ["id": 3, "media_type": "person", "name": "Dune Smith", "popularity": 5]])
            }
            let fit = q.path.hasSuffix("movie/1")
            return ["id": 1, "release_date": "2001-01-01", "genres": [["id": 10751]], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["certification": .string(fit ? "G" : "R"), "type": 3]]]]]]
        }
        let search = TitleSearch(browsing: browsing(http, profile: child(7)), addons: Self.addons, children: true)
        await search.type("dune")
        let r = await search.finished().results
        #expect(r.movies.map(\.name) == ["Dune Pups"] && r.top?.name == "Dune Pups")
        #expect(r.people.isEmpty && r.anime.isEmpty && r.addons.isEmpty && r.intent == nil)
        #expect(!http.sent.contains { $0.url.contains("example") || $0.url.contains("anilist") || $0.url.contains("kitsu") })
    }

    @Test func hiddenAnimeStaysOutOfEveryList() async {
        let http = web { q in
            q.host == "one.example" ? ["metas": [["id": "kitsu:1", "name": "Dune", "type": "movie"], ["id": "tt5", "name": "Dune Five", "type": "movie"]]] : q.host == "api.themoviedb.org" ? results([]) : nil
        }
        let search = TitleSearch(browsing: browsing(http, settings: ["hideContent": ["anime": true]]), addons: Self.addons)
        await search.type("dune")
        let r = await search.finished().results
        #expect(r.top?.id == "tt5" && r.movies.map(\.id) == ["tt5"] && r.anime.isEmpty && !http.sent.contains { $0.url.contains("anilist") })
    }
}
