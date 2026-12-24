import Foundation
import Testing
@testable import HarborKit

struct ChanceTests {
    // What the Mac's own TypeScript gives for the same input.
    @Test func theNumbersAreTheMacs() {
        #expect(Chance.hash("Comédie:_") == 3_191_471_674)
        var n = Chance.Numbers(Chance.mixSeed(20444, 90001))
        #expect([n.next(), n.next(), n.next()] == [0.7877457474824041, 0.09938839450478554, 0.7949375635944307])
        var s = Chance.Numbers(1425)
        #expect(s.shuffled(Array(1...10)) == [7, 10, 3, 6, 9, 8, 5, 1, 2, 4])
        #expect(Chance.pick(["Drama", "Comedy", "Action", "Crime", "Sci-Fi", "Thriller", "Horror", "Romance"], 5, seed: 20_261_222) == ["Action", "Sci-Fi", "Comedy", "Thriller", "Crime"])
    }

    @Test func theClockOnTheWallFollowsTheZone() {
        #expect(clock("2026-12-22T23:30:00Z").today == "2026-12-22")
        #expect(clock("2026-12-22T23:30:00Z", zone: "Asia/Tokyo").today == "2026-12-23")
        #expect(clock("2026-07-01T03:00:00Z", zone: "America/New_York").wall().hour == 23)
        #expect(clock("2026-02-03T00:00:00Z").dayOfYear == 34)
    }
}

struct MoodTests {
    @Test func theRowsFollowTheHourAndTheSeason() {
        func titles(_ iso: String) -> [String] { Mood.rows(clock(iso)).map { "\($0.id)|\($0.title)" } }
        #expect(titles("2026-12-22T09:00:00Z") == [
            "mood-holiday|Holiday Warmth", "mood-laugh|This Morning · Laugh Out Loud", "mood-animation-night|This Morning · Animation Night",
            "mood-coming-of-age|This Morning · Coming of Age", "mood-feel-good|This Morning · Feel-Good Hits", "mood-epic-adventure|This Morning · Epic Adventures",
        ])
        #expect(titles("2026-12-22T21:00:00Z") == [
            "mood-holiday|Holiday Warmth", "mood-heist|Tonight · Heists & Cons", "mood-slow-burn|Tonight · Slow-Burn Dramas", "mood-mystery-box|Tonight · Whodunit",
            "mood-visually-stunning|Tonight · Eye Candy", "mood-date-night|Tonight · Date Night",
        ])
        #expect(titles("2026-07-04T23:30:00Z") == [
            "mood-summer|Summer Blockbusters", "mood-war-stories|Late Night · War Stories", "mood-after-dark|Late Night · After Dark",
            "mood-mind-benders|Late Night · Mind Benders", "mood-true-crime|Late Night · True Crime Files", "mood-adrenaline|Late Night · Adrenaline Rush",
        ])
        #expect(titles("2027-04-02T13:00:00Z") == [
            "mood-spring|Spring Awakening", "mood-space|This Afternoon · Into the Stars", "mood-westerns|This Afternoon · Saddle Up",
            "mood-history-buff|This Afternoon · History Buff", "mood-epic-adventure|This Afternoon · Epic Adventures", "mood-fantasy|This Afternoon · Sword & Sorcery",
        ])
    }
}

/// The streaming services with only these on.
private func only(_ on: String...) -> JSON { .object(StreamingService.all.reduce(into: JSON.Object()) { $0[$1.key] = .bool(on.contains($1.key)) }) }

struct DailyRowsTests {
    let options = BrowseOptions(settings: ["streaming": only("netflix", "hulu", "mubi")])

    func keys(_ iso: String, taste: Taste = Taste(), store: Store = MemoryStore()) -> [String] {
        DailyRows.today(clock: clock(iso), options: options, taste: taste, store: store, profile: "p").map(\.key)
    }

    @Test func aDaysRowsAreTheMacsForThatDay() {
        #expect(keys("2026-12-22T12:00:00Z") == [
            "trending:_", "critically_loved:_", "award_winning:_", "hidden_gem_decade:70s", "animated:_", "tv_genre:new:Family", "top_genre:Animation",
            "language:es", "top_genre:Drama", "hidden_gem_decade:2010s", "country:CN", "hidden_gems_anchor:_", "tv_genre:top:Documentary",
            "provider:netflix", "recently_released:_", "cult:_",
        ])
        #expect(keys("2026-12-23T12:00:00Z") == [
            "trending:_", "critically_loved:_", "award_winning:_", "recently_released:_", "runtime_short:Music", "tv_genre:top:War", "animated:_",
            "hidden_gem_decade:90s", "top_genre:Comedy", "fresh_genre:Thriller", "country:SE", "provider:hulu", "documentaries:_", "language:ja",
            "tv_genre:top:Family", "hidden_gems_anchor:_",
        ])
        #expect(keys("2027-03-05T12:00:00Z").suffix(4) == ["fresh_genre:Mystery", "recently_released:_", "country:FR", "cult:_"])
    }

    @Test func whatTheProfileLikesWeighsIn() {
        let taste = Taste(genres: ["Drama": 5, "Horror": 2, "Comedy": -1], decades: ["1990s": 3], languages: ["fr": 2])
        #expect(keys("2026-12-22T12:00:00Z", taste: taste) == [
            "trending:_", "critically_loved:_", "award_winning:_", "hidden_gems_anchor:_", "animated:_", "genre_blend:Drama_Romance", "tv_genre:new:Family",
            "language:es", "top_genre:Drama", "top_genre:Animation", "provider:netflix", "hidden_gem_decade:70s", "country:CN", "best_decade:2010s",
            "tv_genre:top:Documentary", "cult:_",
        ])
    }

    @Test func rowsShownLatelyComeAfterTheOthers() {
        let store = MemoryStore()
        let first = keys("2026-12-22T12:00:00Z", store: store)
        #expect(keys("2026-12-22T20:00:00Z", store: store) == first, "the same day keeps its rows")
        let alone = keys("2026-12-23T12:00:00Z")
        let after = keys("2026-12-23T12:00:00Z", store: store)
        #expect(after != alone)
        let body = after.dropFirst(3).dropLast()
        let stale = body.map { first.contains($0) }
        #expect(stale == stale.sorted { !$0 && $1 })
        // Ten days are kept, no more.
        for d in 1...14 { _ = keys("2027-01-\(pad(d, 2))T12:00:00Z", store: store) }
        #expect(JSON.parse(store.string("discover.rows.p")!).array?.count == 10)
    }

    @Test func aRowThatComesBackShortIsAskedLessStrictly() {
        let r = DailyRow(key: "a", title: "A", params: ["vote_count.gte": "300", "vote_average.gte": "7.2", "sort_by": "x"])
        #expect(r.relaxed == ["vote_count.gte": "180", "vote_average.gte": "6.8", "sort_by": "x"])
        #expect(DailyRow(key: "a", title: "A", params: ["vote_count.gte": "25"]).relaxed["vote_count.gte"] == "20")
    }
}

struct TmdbBrowseTests {
    /// A page pulled down on the phone: what TMDB said a minute ago isn't what was asked for.
    @Test func forgottenListsAreAskedForAgain() async throws {
        let http = web { _ in results([film(1)]) }
        let tmdb = TmdbBrowse(http: http, key: "k", clock: clock(), sleep: noWait)
        _ = try await tmdb.trending("movie")
        _ = try await tmdb.trending("movie")
        #expect(http.sent.count == 1)
        await tmdb.forget()
        _ = try await tmdb.trending("movie")
        _ = try await tmdb.trending("movie")
        #expect(http.sent.count == 2)
    }

    @Test func aListIsAskedOnceInFiveMinutesAndTheKeyStaysOut() async throws {
        let http = web { _ in results([film(1), film(2)]) }
        let c = TestClock(testNoon)
        let tmdb = TmdbBrowse(http: http, key: "secret", clock: BrowseClock(now: c.read, zone: .gmt), sleep: noWait)
        async let a = tmdb.discover("movie", ["with_genres": "16,35"]), b = tmdb.discover("movie", ["with_genres": "16,35"])
        #expect(try await (a, b) == (try await tmdb.discover("movie", ["with_genres": "16,35"]), try await a))
        #expect(http.sent.count == 1)
        #expect(http.sent[0].url == "https://api.themoviedb.org/3/discover/movie?api_key=secret&page=1&with_genres=16%2C35")
        c.advance(5 * 60_000)
        _ = try await tmdb.discover("movie", ["with_genres": "16,35"])
        #expect(http.sent.count == 2)
    }

    @Test func aBusyServerIsAskedAgainAndARefusalIsNot() async {
        let tries = Locked(0)
        let busy = StubHTTP { _ in tries.withLock { $0 += 1; return $0 < 3 ? HTTPResponse(429, "") : HTTPResponse(200, #"{"results":[{"id":1,"title":"A","poster_path":"/a"}]}"#) } }
        #expect(try! await TmdbBrowse(http: busy, key: "k", sleep: noWait).trending("movie").count == 1)
        #expect(busy.sent.count == 3)
        let refused = StubHTTP { _ in HTTPResponse(401, "{}") }
        await #expect(throws: BrowseFailure.refused(401)) { try await TmdbBrowse(http: refused, key: "k", sleep: noWait).trending("movie") }
        #expect(refused.sent.count == 1)
        await #expect(throws: BrowseFailure.unreachable) { try await TmdbBrowse(http: StubHTTP { _ in throw Unreachable() }, key: "k", sleep: noWait).trending("movie") }
        await #expect(throws: BrowseFailure.noKey) { try await TmdbBrowse(http: refused, key: " ", sleep: noWait).trending("movie") }
    }

    @Test func aTitleWithoutATranslationGetsItsEnglishName() async throws {
        let http = web { q in
            q.query["language"] == "en-US"
                ? results([film(1, "The Host"), film(2, "Other")])
                : results([film(1, "괴물", ["original_title": "괴물", "original_language": "ko"]), film(2, "Autre", ["original_title": "Other"])])
        }
        let french = BrowseOptions(settings: ["tmdbLanguage": "fr-FR"])
        #expect(try await TmdbBrowse(http: http, key: "k", options: french, sleep: noWait).trending("movie").map(\.meta.name) == ["The Host", "Autre"])
        let own = BrowseOptions(settings: ["translateTitles": false])
        let untouched = web { _ in results([film(1, "The Host", ["original_title": "괴물"]), film(2, "Totoro", ["original_title": "となりのトトロ", "original_language": "ja", "genre_ids": [16]])]) }
        #expect(try await TmdbBrowse(http: untouched, key: "k", options: own, sleep: noWait).trending("movie").map(\.meta.name) == ["괴물", "Totoro"])
    }

    @Test func animeStaysOutWhenItIsHidden() async throws {
        let http = web { _ in results([film(1, nil, ["genre_ids": [16], "original_language": "ja"]), film(2, nil, ["genre_ids": [16]])]) }
        let hide = BrowseOptions(settings: ["hideContent": ["anime": true]])
        #expect(try await TmdbBrowse(http: http, key: "k", options: hide, sleep: noWait).trending("movie").map(\.number) == [2])
        #expect(try await TmdbBrowse(http: http, key: "k", sleep: noWait).trending("movie").map(\.isAnime) == [true, false])
    }

    @Test func theSettingsAreTheMacs() {
        let o = BrowseOptions(settings: ["region": "in", "preferredLanguages": ["Hindi", "Klingon", "fr"], "streaming": ["max": true, "hulu": false]])
        #expect(o.region == "IN" && o.languages == ["hi", "fr"] && o.services.contains("max") && !o.services.contains("hulu") && o.services.count == 11 && o.translateTitles && !o.hideAnime)
        #expect(BrowseOptions(settings: ["region": "JP"]).languages == ["ja"])
        #expect(BrowseOptions(settings: nil) == BrowseOptions())
        // What isn't written is as it is out of the box (load.ts).
        #expect(BrowseOptions(settings: ["streaming": ["netflix": false, "mubi": true]]).services.sorted()
            == ["amcplus", "apple", "crunchyroll", "disney", "hulu", "max", "mubi", "paramount", "peacock", "prime", "shudder", "starz"])
    }
}

struct BrowsePageTests {
    /// Every list gives twenty titles of its own, each page others.
    static func lists(_ q: WebAsk) -> JSON? {
        guard q.host == "api.themoviedb.org" else { return nil }
        let from = Int(Chance.hash(q.path + (q.query.filter { !["page", "api_key"].contains($0.key) }.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined())) % 900_000) * 1000 + q.page * 20
        return results((0..<20).map { q.path.contains("tv") ? show(from + $0) : film(from + $0) })
    }

    @Test func moviesHasTheMacsRowsInOrder() async {
        let page = await browsing(web(Self.lists)).movies().load()
        #expect(page.state == .ready && page.missing.isEmpty && page.hero.count == 5)
        #expect(page.rows.map(\.key).first == "top10" && page.rows[0].items.count == 10 && page.rows[0].ranked && page.rows[0].title == "Top 10 Movies Today")
        #expect(page.rows.map(\.key).dropFirst(2).prefix(6).allSatisfy { $0.hasPrefix("mood-") })
        #expect(page.rows.map(\.key).suffix(14) == [
            "critics-acclaim", "all-time-greats", "hidden-gems", "under-90", "coming-soon", "decade-2010", "decade-90", "decade-80", "decade-70", "black-and-white",
            "lang-jp", "lang-kr", "lang-fr", "doc",
        ])
        #expect(page.rows.first { $0.key == "black-and-white" }?.items.first?.name == "Casablanca")
        let all = page.rows.flatMap(\.items).map(\.id)
        #expect(Set(all).count == all.count, "a title shows once")
    }

    @Test func aRowGrowsToThirtyAndStops() async {
        let loader = browsing(web(Self.lists)).movies()
        await loader.load()
        func doc() async -> BrowseRow { await loader.page.rows.first { $0.key == "doc" }! }
        let first = await doc()
        #expect(first.items.count == 20 && first.hasMore)
        async let a = loader.more("doc", joining: true), b = loader.more("doc", joining: true)
        #expect(await [a, b] == [.came(10), .came(10)])
        #expect(await loader.more("doc") == .end)
        let last = await doc()
        #expect(last.items.count == 30 && !last.hasMore)
    }

    @Test func showsMayRepeatBetweenRowsButNotTheBigPicture() async {
        let http = web { q in q.path.hasPrefix("discover") || q.path.hasPrefix("tv/") ? results((1...20).map { show($0) }) : results((101...105).map { show($0) }) }
        let page = await browsing(http).shows().load()
        #expect(page.hero.count == 6)
        let hero = Set(page.hero.map(\.id))
        #expect(page.rows.first { $0.key == "comedy" }?.items.count == page.rows.first { $0.key == "crime" }?.items.count)
        #expect(!page.rows.flatMap(\.items).contains { hero.contains($0.id) })
    }

    @Test func withoutAKeyCinemetaStandsIn() async {
        let http = web { q in
            guard q.host == "v3-cinemeta.strem.io" else { return nil }
            let n = Int(Chance.hash(q.path) % 1000) * 100
            return ["metas": .array((0..<40).map { ["id": .string("tt\(n + $0)"), "type": "movie", "name": .string("C\(n + $0)"), "poster": "p", "background": "b"] })]
        }
        let page = await browsing(http, key: nil).movies().load()
        #expect(page.state == .ready && page.hero.count == 5)
        #expect(page.rows.map(\.key).prefix(3) == ["cinemeta-top", "cinemeta-genre-action", "cinemeta-genre-drama"] && page.rows.last?.key == "black-and-white")
        #expect(page.rows[1].items.count == 30 && !page.rows[1].hasMore)
        #expect(http.sent.allSatisfy { !$0.url.contains("themoviedb") })
    }

    @Test func aFailureIsToldAndCanBeTriedAgain() async {
        let down = Locked(true)
        let http = StubHTTP { r in
            if down.withLock({ $0 }) { throw Unreachable() }
            return HTTPResponse(200, Self.lists(WebAsk(r.url))?.serialized ?? "{}")
        }
        let loader = browsing(http).shows()
        #expect(await loader.load().state == .failed(.unreachable))
        down.withLock { $0 = false }
        let page = await loader.load()
        #expect(page.state == .ready && page.rows.contains { $0.key == "net-hbo" })
    }

    @Test func aFailedRowKeepsItsPlaceAndIsAskedForAlone() async {
        let down = Locked(true), asked = Locked(0)
        func good(_ k: String) -> RowSpec { RowSpec(k, k) { _ in (1...5).map { meta("\(k)\($0)") } } }
        let bad = RowSpec("bad", "Bad") { _ in
            asked.withLock { $0 += 1 }
            if down.withLock({ $0 }) { throw Unreachable() }
            return (1...5).map { meta("x\($0)") }
        }
        let loader = RowsLoader([bad, good("a"), bad.named("worse"), good("b"), good("c"), bad.named("last")])
        let page = await loader.load()
        #expect(page.state == .ready && page.missing == ["bad", "worse", "last"] && page.gaps.map(\.at) == [0, 1, 3])
        #expect(page.whole.map(\.key) == ["bad", "a", "worse", "b", "c", "last"])
        #expect(await !loader.retry("worse"))
        down.withLock { $0 = false }
        #expect(await loader.retry("worse") && asked.withLock { $0 } == 5)
        let now = await loader.page
        #expect(now.state == .ready && now.missing == ["bad", "last"] && now.rows.map(\.key) == ["a", "worse", "b", "c"])
        #expect(await loader.held { $0 != "worse" }.count == 15)
    }

    @Test func rowsArriveAsTheyComeInTheirPlace() async {
        let slow = RowSpec("a", "A") { _ in try await Task.sleep(for: .milliseconds(120)); return (1...5).map { meta("a\($0)") } }
        let fast = RowSpec("b", "B") { _ in (1...5).map { meta("b\($0)") } }
        let loader = RowsLoader([slow, fast])
        let updates = await loader.updates()
        let work = Task { await loader.load() }
        var seen: [[String]] = []
        for await p in updates {
            let keys = p.rows.map(\.key)
            if seen.last != keys { seen.append(keys) }
            if p.state == .ready { break }
        }
        #expect(seen == [[], ["b"], ["a", "b"]])
        _ = await work.value
    }

    @Test func discoverKeepsItsRowsFull() async {
        // The same twenty titles everywhere: later rows are topped up from their own list.
        let http = web { q in q.host == "api.themoviedb.org" ? results((1...20).map { q.path.contains("tv") ? show($0) : film($0) }) : nil }
        let page = await browsing(http).discover(store: MemoryStore(), profile: "p1").load()
        #expect(page.state == .ready && page.hero.count == 10)
        #expect(page.rows.map(\.key).prefix(3) == ["trending:_", "critically_loved:_", "award_winning:_"])
        #expect(page.rows[2].items.count == 24 && page.rows[2].items[0].id == "tt35410859")
        #expect(page.rows.allSatisfy { $0.items.count >= 16 })
        #expect(page.rows[0].kicker == "What people are watching")
    }

    @Test func watchedTitlesComeLastAndRefusedOnesNotAtAll() async {
        let http = web { _ in results((1...20).map { film($0, $0 == 3 ? "Seen Film (2020)" : nil) }) }
        let seen = SeenTitles(ids: ["tmdb:movie:1"], names: ["Seen Film"], refused: ["tmdb:movie:2"])
        let page = await browsing(http).discover(store: MemoryStore(), profile: "p1", seen: seen).load()
        let loved = page.rows[1].items.map(\.id)
        #expect(loved.first == "tmdb:movie:4" || page.hero.map(\.id).contains("tmdb:movie:4"))
        #expect(!page.hero.map(\.id).contains("tmdb:movie:1") && !page.hero.map(\.id).contains("tmdb:movie:3"))
        #expect(!(page.hero + page.rows.flatMap(\.items)).map(\.id).contains("tmdb:movie:2"))
    }

    @Test func titlesInTheProfilesLanguagesComeFirst() async throws {
        let b = browsing(web { _ in nil })
        let list = [film(1, nil, ["original_language": "ko"]), film(2), film(3, nil, ["genre_ids": [27]])].compactMap { BrowseTitle($0, kind: "movie", options: b.options) }
        #expect(b.ranked(list, Taste()).map(\.number) == [2, 3, 1])
        #expect(b.ranked(list, Taste(genres: ["Horror": 2])).map(\.number) == [3, 2, 1])
        #expect(b.ranked(list, Taste(languages: ["ko": 1])).map(\.number) == [1, 2, 3])
    }

    @Test func aGenresPageAndItsGrid() async {
        let http = web(Self.lists)
        let b = browsing(http)
        let page = await b.titles(by: .genre(id: 27, name: "Horror"), kind: "movie").load()
        #expect(page.rows.map(\.title).prefix(4) == ["Trending in Horror", "Top Rated Horror", "Recent Horror", "Horror Documentaries"], "TMDB has no horror genre for shows")
        let around = page.rows.map(\.key).filter { $0.hasPrefix("topic-") || $0.hasPrefix(GenrePerson.row) }
        #expect(page.rows.last?.title == "Korean Horror" && page.rows.count - around.count == 16)
        #expect(http.sent.contains { WebAsk($0.url).query["with_genres"] == "27,99" })
        let grid = b.grid(by: .year(1999), kind: "movie", sort: .oldest, genre: 35)
        #expect(await grid.more().items.count == 20)
        #expect(await grid.more().items.count == 40)
        let q = WebAsk(http.sent.last!.url).query
        #expect(q["primary_release_year"] == "1999" && q["sort_by"] == "primary_release_date.asc" && q["with_genres"] == "35" && q["page"] == "2")
        #expect(TitleFilter.runtime(100).params("movie") == ["with_runtime.gte": "80", "with_runtime.lte": "120"])
    }

    @Test func aShortRowIsFilledFromItsNextPages() async {
        // "top" shares its first page with "trending"; its second is its own.
        let http = web { q in
            q.query["sort_by"] == "vote_average.desc" && q.query["vote_count.gte"] == "300" && q.page > 1
                ? results((100...119).map { film($0) }) : (q.page == 1 && q.query["vote_count.lte"] == nil ? results((1...20).map { film($0) }) : results([]))
        }
        let page = await browsing(http).titles(by: .year(1999), kind: "movie").load()
        #expect(page.rows.map(\.key) == ["trending", "top"])
        #expect(page.rows[1].items.map(\.id).first == "tmdb:movie:100" && page.rows[1].items.count == 20)
    }

    @Test func withoutAKeyAGenreComesFromCinemetaAndAYearSaysWhy() async {
        let http = web { q in q.path.contains("skip=100") ? ["metas": [["id": "tt9", "name": "Last", "type": "movie", "poster": "p"]]] : ["metas": .array((0..<100).map { ["id": .string("tt1\($0)"), "name": "N", "type": "movie", "poster": "p"] })] }
        let b = browsing(http, key: nil)
        #expect(await b.titles(by: .genre(id: 27, name: "Horror"), kind: "movie").load().rows.map(\.title) == ["Top Horror"])
        #expect(await b.titles(by: .year(1999), kind: "movie").load().state == .failed(.noKey))
        let grid = b.grid(by: .genre(id: 27, name: "Horror"), kind: "movie")
        await grid.more()
        let end = await grid.more()
        #expect(end.items.count == 101 && end.done && !end.loading)
    }

    @Test func aGridKeepsWhatItHasWhenAPageFails() async {
        let fail = Locked(false)
        let grid = TitleGrid { page, _ in
            if fail.withLock({ $0 }) { throw Unreachable() }
            return (0..<5).map { meta("m\(page * 10 + $0)") }
        }
        await grid.more()
        fail.withLock { $0 = true }
        let broken = await grid.more()
        #expect(broken.items.count == 5 && broken.failure == .unreachable && !broken.done)
        fail.withLock { $0 = false }
        #expect(await grid.more().items.count == 10)
        // An addon that ignores `skip` sends the same page for ever.
        let same = TitleGrid { _, _ in [meta("x")] }
        for _ in 0..<5 { await same.more() }
        #expect(await same.shown.done)
    }
}

struct GenreFiltersTests {
    @Test func whatIsChosenIsAskedOfTmdb() {
        var f = GenreFilters()
        #expect(!f.active && f.params(genre: 18, kind: "movie", today: "2026-12-23") == ["with_genres": "18", "sort_by": "popularity.desc", "vote_count.gte": "40"])
        f.from = 1990; f.to = 1999; f.rating = 7.5; f.votes = 100; f.language = "fr"; f.country = "FR"; f.order = .rating
        #expect(f.active && f.params(genre: 18, kind: "tv", today: "2026-12-23") == [
            "with_genres": "18", "sort_by": "vote_average.desc", "vote_count.gte": "300", "vote_average.gte": "6.4", "first_air_date.gte": "1990-01-01",
            "first_air_date.lte": "1999-12-31", "with_original_language": "fr", "with_origin_country": "FR",
        ])
        // The newest are those already out.
        f = GenreFilters(); f.order = .newest
        #expect(f.params(genre: 18, kind: "movie", today: "2026-12-23")["primary_release_date.lte"] == "2026-12-23")
        f.to = 2020
        #expect(f.params(genre: 18, kind: "movie", today: "2026-12-23")["primary_release_date.lte"] == "2020-12-31")
    }

    @Test func aPageOfOnlyLowScoresIsPassedOver() async {
        let http = web { q in
            let page = Int(q.query["page"] ?? "1")!
            return results(page > 3 ? [] : (0..<4).map { film(page * 10 + $0) })
        }
        var f = GenreFilters(); f.rating = 7
        let grid = browsing(http).grid(genre: 18, name: "Drama", kind: "movie", filters: f) { m in
            let n = Int(m.id.split(separator: ":").last!)!
            return n < 20 ? 5 : n == 20 ? nil : n < 30 ? 8 : 6.9
        }
        #expect(await grid.more().items.count == 4)
        let end = await grid.more()
        #expect(end.items.count == 4 && end.done)
    }

    @Test func unfilteredItStartsFurtherIn() async {
        let http = web { q in results([film(Int(q.query["page"]!)!)]) }
        let grid = browsing(http).grid(genre: 18, name: "Drama", kind: "movie", filters: GenreFilters(), first: 3) { _ in nil }
        #expect(await grid.more().items.map(\.id) == ["tmdb:movie:3"])
        #expect(await grid.more().items.count == 2)
    }
}

struct PageRowsTests {
    let natural = ["recents", "recent-contexts", "fresh", "artists", "charts"]
    func rows(_ keys: [String]) -> [BrowseRow] { keys.map { BrowseRow(key: $0, title: $0.uppercased(), items: []) } }

    @Test func theNaturalOrderStandsWhenNothingWasChanged() {
        #expect(PageRows().ordered(natural) == natural)
        #expect(PageRows().arranged(rows(natural)).map(\.key) == natural && !PageRows().changed)
    }

    @Test func aRowTheOrderHasNeverSeenGoesAfterItsNaturalPredecessor() {
        let saved = PageRows(order: ["recents", "fresh", "artists", "charts"])
        #expect(saved.ordered(natural) == natural && saved.arranged(rows(natural)).map(\.key) == natural)
    }

    @Test func theSavedOrderIsKept() {
        let saved = PageRows(order: ["charts", "artists", "recents", "fresh"])
        #expect(saved.ordered(natural) == ["charts", "artists", "recents", "recent-contexts", "fresh"])
        #expect(saved.arranged(rows(natural)).map(\.key) == ["charts", "artists", "recents", "recent-contexts", "fresh"])
        #expect(PageRows(order: ["charts", "artists", "fresh", "recents"]).ordered(natural) == ["charts", "artists", "fresh", "recents", "recent-contexts"])
    }

    @Test func aRowThePageNoLongerHasIsDropped() {
        #expect(PageRows(order: ["gone", "charts", "recents"]).ordered(natural) == ["charts", "recents", "recent-contexts", "fresh", "artists"])
    }

    @Test func severalUnseenRowsEachFollowTheirOwn() {
        #expect(PageRows(order: ["c", "b", "a"]).ordered(["a", "newA", "b", "newB", "c"]) == ["c", "b", "newB", "a", "newA"])
    }

    @Test func hidingAndRenamingLeaveThePlacesAlone() {
        let saved = PageRows(order: ["charts", "recents", "fresh", "artists"], hidden: ["fresh"], renamed: ["recent-contexts": "Jump back in"])
        let shown = saved.arranged(rows(natural))
        #expect(shown.map(\.key) == ["charts", "recents", "recent-contexts", "artists"] && shown[2].title == "Jump back in")
        #expect(saved.arranged(rows(natural), includeHidden: true).map(\.key) == ["charts", "recents", "recent-contexts", "fresh", "artists"])
        #expect(saved.togglingHidden("fresh").hidden.isEmpty && saved.renaming("recent-contexts", to: " ").renamed.isEmpty)
    }

    @Test func aRowMovesThroughTheOrderItWasShownIn() {
        let next = PageRows(order: ["recents", "fresh", "artists", "charts"]).moved("recent-contexts", by: 1, among: natural)
        #expect(next.ordered(natural) == ["recents", "fresh", "recent-contexts", "artists", "charts"])
        #expect(next.moved("recents", by: -1, among: natural) == next)
    }

    @Test func itIsKeptPerProfileAndPage() {
        let store = MemoryStore()
        let c = PageRows(order: ["b"], hidden: ["a"], renamed: ["b": "Bee"])
        c.save(store, page: "movies", profile: "p1")
        #expect(PageRows.load(store, page: "movies", profile: "p1") == c)
        #expect(PageRows.load(store, page: "movies", profile: "p2") == PageRows() && PageRows.load(store, page: "shows", profile: "p1") == PageRows())
        #expect(PageRows(json: ["order": "nonsense", "renamed": [1]]) == PageRows())
    }
}

struct KidsBrowseTests {
    @Test func everyPageOfAKidIsTheKidsPage() async {
        let http = web(BrowsePageTests.lists)
        let b = browsing(http, profile: child(5))
        let titles = await b.kids().load().rows.map(\.title)
        #expect(titles == kidRows(5).map(\.title))
        #expect(await b.discover(store: MemoryStore(), profile: "k1").load().rows.map(\.title) == titles)
        #expect(await b.titles(by: .genre(id: 27, name: "Horror"), kind: "movie").load().rows.map(\.title) == titles)
        #expect(await b.movies().load().rows.map(\.title) == kidRows(5).filter { $0.kind == "movie" }.map(\.title))
        #expect(await b.shows().load().rows.map(\.title) == ["Kids TV"])
        #expect(await b.grid(by: .genre(id: 27, name: "Horror"), kind: "movie").more().items.isEmpty)
        for q in http.sent.map({ WebAsk($0.url) }) {
            #expect(q.path.hasPrefix("discover/") && q.query["include_adult"] == "false" && q.query["without_genres"]?.contains("27,53") == true)
            if q.path == "discover/movie" { #expect(q.query["certification.lte"] == "G" && q.query["certification_country"] == "US") }
        }
    }

    @Test func whatIsntOutOrIsAdultNeverShows() async {
        let http = web { _ in results((1...20).map { film($0, nil, $0 == 1 ? ["adult": true] : $0 == 2 ? ["release_date": "2026-12-23"] : [:]) }) }
        let page = await browsing(http, profile: child(nil)).kids().load()
        let ids = (page.hero + page.rows.flatMap(\.items)).map(\.id)
        #expect(!ids.contains("tmdb:movie:1") && !ids.contains("tmdb:movie:2") && ids.contains("tmdb:movie:3"))
    }

    @Test func withoutAKeyOnlyCinemetasFamilyFilmsShow() async {
        let http = web { q in
            ["metas": .array((1...6).map { ["id": .string("tt\($0)" + (q.path.contains("Animation") ? "1" : "2")), "name": "F", "type": "movie", "poster": "p", "background": "b", "imdbRating": .string($0 == 1 ? "5.1" : "7.0"), "genres": ["Family"], "releaseInfo": "2001"] }
                + [["id": "tt9", "name": "War", "type": "movie", "poster": "p", "background": "b", "imdbRating": "8", "genres": ["Family", "War"]]])]
        }
        let page = await browsing(http, profile: child(8), key: nil).kids().load()
        #expect(page.rows.map(\.title) == ["Family Movies"], "the big picture took the animated ones")
        #expect(page.hero.count == 5 && !(page.hero + page.rows.flatMap(\.items)).map(\.id).contains("tt9"))
        #expect(await browsing(http, profile: child(8), key: nil).shows().load().state == .empty)
    }

    @Test func aTitleIsJudgedByItsRating() {
        func f(_ kind: String, _ rating: String?, _ genres: [Int] = [10751], out: String? = "2001-01-01", adult: Bool = false) -> KidFacts {
            KidFacts(kind: kind, adult: adult, released: out, genres: genres, rating: rating)
        }
        let day = "2026-12-22"
        #expect(suits(f("movie", "G"), age: 5, today: day) && !suits(f("movie", "PG"), age: 5, today: day))
        #expect(suits(f("movie", "PG"), age: 8, today: day) && !suits(f("movie", "PG-13"), age: 12, today: day) && !suits(f("movie", nil), age: 12, today: day))
        #expect(!suits(f("movie", "PG", [16]), age: 9, today: day) && suits(f("movie", "PG", [16]), age: 10, today: day))
        #expect(!suits(f("movie", "PG", [10751, 27]), age: 12, today: day) && !suits(f("movie", "G", adult: true), age: 12, today: day))
        #expect(!suits(f("movie", "G", out: "2027-01-01"), age: 12, today: day) && !suits(f("movie", "G", out: nil), age: 12, today: day))
        #expect(suits(f("tv", "TV-Y7"), age: 8, today: day) && !suits(f("tv", "TV-Y7"), age: 5, today: day) && !suits(f("tv", "TV-14"), age: 12, today: day))
        #expect(suits(f("tv", nil, [10762]), age: 5, today: day) && !suits(f("tv", nil, [10751]), age: 5, today: day) && !suits(f("tv", "TV-MA", [10762]), age: 12, today: day))
    }

    @Test func theGateLetsNothingUnknownThrough() async {
        let http = web { q in
            func rated(_ r: String) -> JSON {
                ["release_date": "2001-01-01", "genres": [["id": 10751]], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["type": 3, "certification": .string(r)]]]]]]
            }
            switch q.path {
            case "find/tt1": return ["movie_results": [["id": 1]]]
            case "find/tt2": return ["movie_results": []]
            case "movie/1": return rated("PG")
            case "movie/3": return rated("R")
            case "tv/4": return ["first_air_date": "2001-01-01", "genres": [["id": 10762]], "content_ratings": ["results": []]]
            default: return nil
            }
        }
        let gate = browsing(http, profile: child(8)).gate
        let list = [meta("tt1"), meta("tt2"), meta("tmdb:movie:3"), meta("tmdb:tv:4", type: "series"), meta("kitsu:9", type: "series"), meta("tmdb:movie:77")]
        #expect(await gate.allowed(list).map(\.id) == ["tt1", "tmdb:tv:4"])
        let asked = http.sent.count
        #expect(await gate.allowed(list).count == 2 && http.sent.count == asked, "each title is asked about once")
        #expect(await gate.allowed([LibItem(id: "tmdb:movie:3", type: "movie"), LibItem(id: "tt1", type: "movie")]).map(\.id) == ["tt1"])
        #expect(await browsing(http).gate.allowed(list).count == list.count)
        #expect(await browsing(http, profile: child(8), key: nil).gate.allowed(list).isEmpty)
        #expect(Viewer(nil) == .kid(age: 7) && Viewer(child(nil)) == .kid(age: 7) && Viewer(grownUp) == .everyone)
    }

    @Test func aFailureIsNotRemembered() async {
        let down = Locked(true)
        let http = StubHTTP { _ in
            if down.withLock({ $0 }) { throw Unreachable() }
            return HTTPResponse(200, #"{"release_date":"2001-01-01","genres":[],"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[{"certification":"G"}]}]}}"#)
        }
        let gate = browsing(http, profile: child(8)).gate
        #expect(await gate.allowed([meta("tmdb:movie:1")]).isEmpty)
        down.withLock { $0 = false }
        #expect(await gate.allowed([meta("tmdb:movie:1")]).count == 1)
    }

    @Test func theProfilesOwnRowsPassTheGateToo() async {
        let lead = [RowSpec("collection-1", "Mine", own: true) { _ in [meta("tmdb:movie:3"), meta("tmdb:movie:4")] }]
        let page = await browsing(web(BrowsePageTests.lists), profile: child(8)).movies(lead: lead).load()
        #expect(!page.rows.contains { $0.key == "collection-1" }, "a kid's page is as it was made")
        let own = await browsing(web(BrowsePageTests.lists)).movies(lead: lead).load()
        #expect(own.rows.map(\.key).prefix(2) == ["top10", "collection-1"] && own.rows[1].items.count == 2)
    }
}

extension PageRowsTests {
    @Test func aRowTakesThePlaceOfAnother() {
        let start = PageRows(hidden: ["fresh"])
        let down = start.placing("recents", at: "artists", among: natural)
        #expect(down.ordered(natural) == ["recent-contexts", "fresh", "artists", "recents", "charts"] && down.hidden == ["fresh"])
        #expect(down.placing("recents", at: "recent-contexts", among: natural).ordered(natural) == natural)
        #expect(start.placing("recents", at: "gone", among: natural) == start)
        #expect(start.showing("fresh", true).hidden.isEmpty && start.showing("fresh", false) == start && start.showing("charts", false).hidden == ["fresh", "charts"])
    }

    @Test func aSitesOneRowStandsForAllItsLists() {
        let keys = ["mal:watching", "mal:planned", "anilist:watching", "anilistTrending", "season"]
        let saved = PageRows(order: ["season", "yourMalLists", "anilistTrending"], hidden: ["yourAnilistLists"]).splitting(among: keys)
        #expect(saved.ordered(keys) == ["season", "mal:watching", "mal:planned", "anilist:watching", "anilistTrending"])
        #expect(saved.hidden == ["anilist:watching"])
        // Signed out there is nothing to stand for: it waits.
        #expect(PageRows(hidden: ["yourMalLists"]).splitting(among: ["season"]).hidden == ["yourMalLists"])
    }

    @Test func aDocumentKeepsWhatItDoesntKnow() {
        let doc = PageRows.changing(["later": 1, "hidden": ["a"]]) { $0.showing("b", false) }
        #expect(doc["later"] == 1 && doc["hidden"] == ["a", "b"])
    }
}

private extension RowSpec {
    func named(_ key: String) -> RowSpec { RowSpec(key, key, fetch: fetch) }
}
