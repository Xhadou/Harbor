import Foundation
import Testing
@testable import HarborKit

/// Days, moments and months, wherever the viewer is (tests/calendar-release-time.test.ts).
struct ReleaseDaysTests {
    @Test func aMomentFallsOnTheDayItIsHere() throws {
        let iso = "2026-08-31T18:30:00Z"
        let kolkata = try #require(clock(zone: "Asia/Kolkata").release(iso))
        #expect(kolkata.at == ISODate.instantMs(iso))
        #expect(kolkata.date == "2026-09-01")
        #expect(clock(zone: "UTC").release(iso)?.date == "2026-08-31")
        #expect(clock(zone: "America/Los_Angeles").release("2026-12-25T02:00:00.000Z")?.date == "2026-12-24")
    }

    @Test func aBareDateIsTheSameEverywhere() throws {
        for zone in ["Asia/Kolkata", "America/Los_Angeles"] {
            let r = try #require(clock(zone: zone).release("2026-12-25"))
            #expect(r.date == "2026-12-25")
            #expect(r.at == nil)
        }
        #expect(clock().release("") == nil)
        #expect(clock().release("soon") == nil)
    }

    @Test func aMonthStartsAtMidnightHereAcrossTheClocksChange() {
        #expect(clock(zone: "Asia/Kolkata").start(year: 2026, month: 12, day: 1) == ISODate.instantMs("2026-11-30T18:30:00Z"))
        #expect(clock(zone: "America/New_York").start(year: 2026, month: 3, day: 9) == ISODate.instantMs("2026-03-09T04:00:00Z"))
        #expect(clock(zone: "America/New_York").start(year: 2026, month: 3, day: 8) == ISODate.instantMs("2026-03-08T05:00:00Z"))
        #expect(clock().start(year: 2026, month: 13, day: 1) == ISODate.instantMs("2027-01-01T00:00:00Z"))
    }

    private func release(_ id: String, _ date: String, type: String = "series", anime: Bool = false, name: String? = nil) -> Release {
        Release(title: meta(id, name ?? id, type: type), date: date, isAnime: anime)
    }

    @Test func sixWeeksFromASundayOrAMonday() {
        let list = [release("a", "2026-12-22"), release("b", "2026-12-24"), release("c", "2026-12-24"), release("d", "2026-12-02")]
        let m = ReleaseMonth(year: 2026, month: 12, releases: list, clock: clock())
        #expect(m.days.count == 42)
        // 1 December 2026 is a Tuesday.
        #expect(m.days[0].date == "2026-11-29")
        #expect(!m.days[0].inMonth)
        #expect(m.days[2].date == "2026-12-01")
        #expect(m.days.first(where: \.isToday)?.date == "2026-12-22")
        #expect(m.days.first { $0.date == "2026-12-24" }?.releases.map(\.id) == ["b", "c"])
        #expect(ReleaseMonth(year: 2026, month: 12, releases: [], mondayFirst: true, clock: clock()).days[0].date == "2026-11-30")
        #expect(m.busy().map(\.date) == ["2026-12-02", "2026-12-22", "2026-12-24"])
        #expect(m.busy(upcoming: true).map(\.date) == ["2026-12-22", "2026-12-24"])
        // A month past the last is the next year's.
        let next = ReleaseMonth(year: 2026, month: 13, releases: [], clock: clock())
        #expect(next.year == 2027)
        #expect(next.month == 1)
        // February that starts on a Sunday has no days before it.
        #expect(ReleaseMonth(year: 2026, month: 2, releases: [], clock: clock()).days[0].date == "2026-02-01")
    }

    /// The episode's own score before the show's; none where neither has one.
    @Test func theScoreIsTheEpisodesOwn() {
        var r = release("a", "d")
        #expect(r.score == nil)
        r.title.imdbRating = "8.1"
        #expect(r.score == 8.1)
        r.vote = 6.4
        #expect(r.score == 6.4)
        r.vote = 0
        #expect(r.score == nil)
    }

    @Test func filters() {
        let list = [release("m", "d", type: "movie", name: "The Film!"), release("s", "d", name: "Show"), release("a", "d", anime: true)]
        #expect(ReleaseFilter()(list).count == 3)
        #expect(ReleaseFilter(.movie)(list).map(\.id) == ["m"])
        #expect(ReleaseFilter(.tv)(list).map(\.id) == ["s"])
        #expect(ReleaseFilter(.anime)(list).map(\.id) == ["a"])
        let saved = [LibraryEntry(LibItem(id: "tt1", name: "the film", type: "movie"), date: nil, point: nil), LibraryEntry(LibItem(id: "tt2", name: "Show", type: "movie"), date: nil, point: nil)]
        #expect(ReleaseFilter(onlySaved: saved)(list).map(\.id) == ["m"])
    }

    @Test func labels() {
        var r = release("tt1", "d", name: "Show")
        r.episode = SeasonEpisode(season: 2, episode: 3)
        r.episodeTitle = "Its name"
        #expect(r.label == "Show S02E03: Its name")
        #expect(r.id == "tt1:2:3")
        r.plainNumber = true
        #expect(r.number == "E03")
        #expect(CalendarSource(settings: ["calendarSource": "simkl-anticipated"]) == .premieres)
        #expect(CalendarSource(settings: nil) == .library)
    }
}

/// The library's own calendar (tests/calendar-library-watched.test.ts). It is December 2026.
struct LibraryCalendarTests {
    private func library(_ items: [LibItem], history: [LibItem] = []) -> ProfileLibrary {
        func entries(_ l: [LibItem]) -> [LibraryEntry] { l.map { LibraryEntry($0, date: isoMs($0.mtime), point: nil) } }
        return ProfileLibrary(saved: entries(items), history: entries(history))
    }

    private func ask(_ http: HTTPClient, _ l: ProfileLibrary, key: String? = "k", profile: Profile? = grownUp, settings: JSON.Object? = nil, clock c: BrowseClock = clock()) async throws -> [Release] {
        try await ReleaseCalendar(browsing: browsing(http, profile: profile, settings: settings, key: key, clock: c), settings: settings).month(2026, 12, from: .library, library: l)
    }

    private static let sequel: JSON = [
        "titles": ["en": "Tougen Anki: Nikko Kegon Falls Arc"], "mappings": [:],
        "episodes": ["1": ["episode": "1", "airdate": "2026-12-01"], "2": ["episode": "2", "airdate": "2026-12-02", "airDateUtc": "2026-12-02T23:30:00Z", "title": ["en": "Second"]]],
    ]

    @Test func anAnimeOnlyWatchedReachesTheCalendar() async throws {
        let http = web { a in a.host == "api.ani.zip" && a.query["mal_id"] == "63181" ? Self.sequel : nil }
        let l = library([], history: [LibItem(id: "mal:63181", name: "Tougen Anki", type: "series")])
        let out = try await ask(http, l, key: nil)
        #expect(out.map(\.id) == ["mal:63181:1:1", "mal:63181:1:2"])
        #expect(out.map(\.isAnime) == [true, true])
        #expect(out[1].episodeTitle == "Second")
        // The UTC moment counts before the bare date.
        let east = try await ask(http, l, key: nil, clock: clock(zone: "Asia/Tokyo"))
        #expect(east.map(\.date) == ["2026-12-01", "2026-12-03"])
        #expect(east[0].at == nil)
        #expect(east[1].at == ISODate.instantMs("2026-12-02T23:30:00Z"))
    }

    @Test func aSequelPutIntoTheSeasonBeforeItShowsOnce() async throws {
        let http = web { a in
            switch a.path {
            case "find/tt33258199": ["tv_results": [["id": 280042]]]
            case "tv/280042": ["name": "A Wild Last Boss Appeared!", "genres": [["id": 16]], "next_episode_to_air": ["season_number": 2], "last_episode_to_air": ["season_number": 1]]
            case "tv/280042/season/1": ["episodes": [["season_number": 1, "episode_number": 14, "air_date": "2026-12-10"]]]
            case "tv/280042/season/2": ["episodes": [["season_number": 2, "episode_number": 3, "air_date": "2026-12-10"]]]
            default: nil
            }
        }
        let out = try await ask(http, library([LibItem(id: "tt33258199", name: "Boss", type: "series")]))
        #expect(out.map(\.number) == ["S02E03"])
        #expect(out[0].title.name == "A Wild Last Boss Appeared!")
    }

    @Test func theSameAnimeUnderACatalogueIdIsDropped() async throws {
        let http = web { a in
            switch (a.host, a.path) {
            case ("api.ani.zip", _): ["titles": ["en": "Bleach: The Calamity"], "mappings": ["themoviedb_id": "30984"], "episodes": ["9": ["seasonNumber": 17, "episodeNumber": 49, "airdate": "2026-12-01"]]]
            case (_, "tv/30984"): ["name": "Bleach", "poster_path": "/b.jpg", "next_episode_to_air": ["season_number": 2]]
            case (_, "tv/30984/season/2"): ["episodes": [["season_number": 2, "episode_number": 49, "air_date": "2026-12-02"]]]
            default: nil
            }
        }
        let out = try await ask(http, library([LibItem(id: "kitsu:49444", name: "Bleach", type: "series"), LibItem(id: "tmdb:tv:30984", name: "Bleach", type: "series")]))
        #expect(out.map(\.date) == ["2026-12-01"])
        #expect(out[0].number == "S17E49")
        #expect(out[0].title.poster == "https://image.tmdb.org/t/p/w342/b.jpg")
    }

    /// A day alone comes as midnight in Greenwich, and is that day everywhere.
    @Test(arguments: ["America/New_York", "Asia/Tokyo"])
    func anEpisodesDayIsTheSameWestOfGreenwichAsOnItsPage(zone: String) async throws {
        let http = web { a in
            guard a.path == "/meta/series/tt100.json" else { return nil }
            return ["meta": ["id": "tt100", "name": "Series", "videos": [["season": 1, "episode": 1, "released": "2026-12-27T00:00:00.000Z"], ["season": 1, "episode": 2, "released": "2026-12-28T02:30:00.000Z"]]]]
        }
        let out = try await ask(http, library([LibItem(id: "tt100", type: "series")]), key: nil, clock: clock(zone: zone))
        // One with its time of day falls on its day here.
        #expect(out.map(\.date) == ["2026-12-27", zone == "Asia/Tokyo" ? "2026-12-28" : "2026-12-27"])
        #expect(out.map { $0.at == nil } == [true, false])
    }

    @Test func showsAndFilmsFromCinemetaWithoutAKey() async throws {
        let http = web { a in
            switch (a.host, a.path) {
            case ("v3-cinemeta.strem.io", "/meta/series/tt100.json"):
                ["meta": ["id": "tt100", "name": "Series", "videos": [
                    ["season": 1, "episode": 1, "released": "2026-12-05T02:00:00.000Z", "name": "Episode"], ["season": 0, "episode": 0, "released": "2026-12-06T02:00:00.000Z"],
                    ["season": 1, "episode": 2, "released": "2027-01-05T02:00:00.000Z"], ["season": 1, "episode": 0, "released": "2020-01-05T02:00:00.000Z"],
                ]]]
            case ("v3-cinemeta.strem.io", "/meta/movie/tt200.json"): ["meta": ["id": "tt200", "type": "movie", "name": "Movie", "released": "2026-12-04T00:00:00.000Z", "imdbRating": "7.1"]]
            case ("api.tvmaze.com", "/lookup/shows"): ["id": 5, "name": "Maze", "genres": ["Anime"], "image": ["medium": "m"]]
            case ("api.tvmaze.com", "/shows/5/episodes"): [["season": 3, "number": 1, "airdate": "2026-12-24", "name": "N", "summary": "<p>Words</p>"]]
            default: nil
            }
        }
        let l = library([LibItem(id: "tt100", type: "series"), LibItem(id: "tt200", type: "movie"), LibItem(id: "tt300", type: "series")])
        let out = try await ask(http, l, key: nil)
        #expect(out.map(\.label) == ["Movie", "Series S01E01: Episode", "Maze S03E01: N"])
        #expect(out[2].title.description == "Words")
        #expect(out[2].isAnime)
        // Six in the evening of the day before, in New York.
        #expect(try await ask(http, l, key: nil, clock: clock(zone: "America/New_York")).map(\.date) == ["2026-12-04", "2026-12-04", "2026-12-24"])
        #expect(try await ask(http, l, key: nil, settings: ["hideContent": ["anime": true]]).count == 2)
    }

    @Test func aFilmFromTMDBInEnglishWhereThereIsNoTranslation() async throws {
        let http = web { a in
            a.path == "movie/7" && a.query["append_to_response"] == "translations"
                ? ["id": 7, "title": "Lekin", "original_title": "Lekin", "original_language": "hi", "release_date": "2026-12-25", "translations": ["translations": [["iso_639_1": "en", "data": ["title": "But"]]]]] : nil
        }
        let out = try await ask(http, library([LibItem(id: "tmdb:movie:7", type: "movie")]), settings: ["tmdbLanguage": "fr-FR"])
        #expect(out.map(\.title.name) == ["But"])
        #expect(out[0].title.id == "tmdb:movie:7")
    }

    @Test func whatWasFoundIsShownBeforeTheSlowest() async throws {
        // Whether the rest was shown, and who waits for that: either may come first.
        let gate = Locked<(open: Bool, waiting: [CheckedContinuation<Void, Never>])>((false, []))
        let http = StubHTTP { r in
            let a = WebAsk(r.url)
            if a.path.contains("tt99") {
                await withCheckedContinuation { c in
                    let open = gate.withLock { g in if !g.open { g.waiting.append(c) }; return g.open }
                    if open { c.resume() }
                }
            }
            let id = a.path.split(separator: "/").last!.replacingOccurrences(of: ".json", with: "")
            return HTTPResponse(200, #"{"meta":{"id":"\#(id)","name":"\#(id)","videos":[{"season":1,"episode":1,"released":"2026-12-05T02:00:00.000Z"}]}}"#)
        }
        let l = library((1...6).map { LibItem(id: "tt\($0)", type: "series") } + [LibItem(id: "tt99", type: "series")])
        let partial = Locked<[Int]>([])
        let all = try await ReleaseCalendar(browsing: browsing(http, key: nil), settings: nil).month(2026, 12, from: .library, library: l) { list in
            partial.withLock { $0.append(list.count) }
            let waiting = gate.withLock { g in defer { g = (true, []) }; return g.waiting }
            waiting.forEach { $0.resume() }
        }
        #expect(partial.withLock { $0 } == [6])
        #expect(all.count == 7)
    }

    @Test func aMonthLookedUpServesTheNextAndAFailureDoesnt() async throws {
        let up = Locked(false)
        let http = web { a in
            if !up.withLock({ $0 }) { return nil }
            return a.host == "api.ani.zip" ? Self.sequel : nil
        }
        let down = StubHTTP { _ in throw Unreachable() }
        let l = library([LibItem(id: "kitsu:1", type: "series")])
        #expect(try await ReleaseCalendar(browsing: browsing(down), settings: nil).month(2026, 12, from: .library, library: l).isEmpty)
        up.withLock { $0 = true }
        let c = ReleaseCalendar(browsing: browsing(http), settings: nil)
        #expect(try await c.month(2026, 12, from: .library, library: l).count == 2)
        let asked = http.sent.count
        #expect(try await c.month(2027, 1, from: .library, library: l).isEmpty)
        #expect(try await c.month(2026, 12, from: .library, library: l).count == 2)
        #expect(http.sent.count == asked)
    }

    @Test func aKidsCalendarHoldsOnlyWhatItsAgeMaySee() async throws {
        let rated: @Sendable (String, String) -> JSON = { name, cert in
            ["id": 1, "title": .string(name), "release_date": "2026-12-20", "genres": [["id": 10751]], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["certification": .string(cert)]]]]]]
        }
        let http = web { a in a.path == "movie/1" ? rated("Good", "G") : a.path == "movie/2" ? rated("Bad", "R") : nil }
        let l = library([LibItem(id: "tmdb:movie:1", type: "movie"), LibItem(id: "tmdb:movie:2", type: "movie")])
        #expect(try await ask(http, l, profile: child(7)).map(\.title.name) == ["Good"])
        #expect(try await ask(http, l).count == 2)
    }
}

/// The wider lists (calendar.ts, calendar-sources.ts, anilist/airing.ts).
struct CalendarSourcesTests {
    private func ask(_ http: HTTPClient, _ source: CalendarSource, settings: JSON.Object? = nil, trakt: TrackerSession? = nil, simkl: TrackerSession? = nil, dubbed: Bool = false, month: Int = 12, key: String? = "k", profile: Profile? = grownUp, clock c: BrowseClock = clock()) async throws -> [Release] {
        try await ReleaseCalendar(browsing: browsing(http, profile: profile, settings: settings, key: key, clock: c), settings: settings, trakt: trakt, simkl: simkl).month(2026, month, from: source, dubbed: dubbed)
    }

    @Test func everythingOfAMonth() async throws {
        let http = web { a in
            switch a.path {
            case "discover/movie":
                a.query["primary_release_date.gte"] == "2026-12-01" && a.query["primary_release_date.lte"] == "2026-12-31" && a.query["with_runtime.gte"] == "30"
                    ? results(a.page == 1 ? [film(1, nil, ["release_date": "2026-12-20"])] : [film(1, nil, ["release_date": "2026-12-20"]), film(2, nil, ["release_date": "2026-12-03"])]) : nil
            case "movie/upcoming": results([film(3, nil, ["release_date": "2027-02-01"]), film(4, nil, ["release_date": "2026-12-31"])])
            case "discover/tv": a.page == 1 ? results([show(5, nil, ["first_air_date": "2026-12-04"]), show(6, nil, ["first_air_date": "2026-12-04", "original_language": "ja", "genre_ids": [16]])]) : results([])
            default: nil
            }
        }
        #expect(try await ask(http, .all).map(\.title.id) == ["tmdb:movie:2", "tmdb:tv:5", "tmdb:movie:1", "tmdb:movie:4"])
        await #expect(throws: BrowseFailure.noKey) { try await ask(http, .all, key: nil) }
        await #expect(throws: BrowseFailure.unreachable) { try await ask(StubHTTP { _ in throw Unreachable() }, .all) }
        #expect(try await ask(http, .all, profile: child(7)).isEmpty)
    }

    @Test func theFiltersKeepWhatTheyDontKnow() throws {
        let settings = try JSON(parsing: #"{"customCalendar":{"trackedPeople":[{"id":7,"name":"Ana","profile":"/a.jpg","role":"cast"}],"genres":[{"id":18,"name":"Drama","mediaType":"tv"}],"originCountries":["SE"],"later":1}}"#).object
        var c = CalendarChoices(settings: settings)
        #expect(c.active == 3 && c.shows(.movie) && c.names(.countries) == ["SE"] && c.people.first?.photo == "/a.jpg")
        let drama = try #require(CalendarChoices.genres.first { $0.number == 18 })
        #expect(!c.has(drama))
        c.toggle(drama)
        #expect(c.has(drama) && c.count(.genres) == 2)
        c.toggle(.anime); c.toggle(country: "FR"); c.toggle(service: CalendarChoices.services[0]); c.toggle(.anticipated)
        let person = try #require(PersonHit(JSON(parsing: #"{"id":9,"name":"Bo","profile_path":"/b.jpg"}"#)))
        c.follow(person); c.follow(person)
        #expect(c.people.map(\.number) == [7, 9] && c.people.last?.photo == "/b.jpg")
        // What the calendar itself reads out of it.
        let read = CustomCalendar(settings: ["customCalendar": .object(c.json)])
        #expect(read.people == [7, 9] && read.movieGenres == [18] && read.showGenres == [18] && read.services == [8] && read.countries == ["SE", "FR"])
        #expect(read.movies && read.shows && !read.anime && read.traktAnticipated && !read.traktWatchlist)
        c.unfollow(7)
        #expect(c.people.map(\.number) == [9])
        c.clear()
        #expect(c.active == 0 && !c.shows(.anime) && c.json.int("later") == 1)
        #expect(CalendarChoices.genres.filter { $0.kind == .tv }.map(\.name) == ["Action & Adventure", "Sci-Fi & Fantasy"])
    }

    @Test func theCustomCalendar() async throws {
        let http = web { a in
            switch a.path {
            case "person/9/movie_credits": ["cast": [film(1, nil, ["release_date": "2026-12-20"]), film(2, nil, ["release_date": "2025-12-20"])], "crew": [film(1, nil, ["release_date": "2026-12-20"])]]
            case "person/9/tv_credits": ["cast": [show(3, nil, ["first_air_date": "2026-12-21"])]]
            case "discover/movie":
                a.query["with_genres"] == "28,12" && a.query["with_watch_providers"] == "8|9" && a.query["watch_region"] == "IN" && a.query["with_origin_country"] == "IN|KR"
                    ? results([film(4, nil, ["release_date": "2026-12-22"])]) : nil
            default: nil
            }
        }
        let settings: JSON.Object = ["region": "IN", "customCalendar": [
            "trackedPeople": [["id": 9, "name": "P", "role": "any"]], "genres": [["id": 28, "mediaType": "movie"], ["id": 12, "mediaType": "movie"]],
            "watchProviders": [["id": 8], ["id": 9]], "originCountries": ["IN", "KR"], "mediaTypes": ["movie": true, "tv": false, "anime": false],
        ]]
        #expect(try await ask(http, .custom, settings: settings).map(\.title.id) == ["tmdb:movie:1", "tmdb:movie:4"])
        #expect(try await ask(http, .custom).isEmpty)
    }

    @Test func animeAsItAirsHere() async throws {
        let http = StubHTTP { r in
            let v = try JSON(parsing: r.body!)["variables"]
            // The month is this viewer's own, from its own midnight.
            #expect(v?["start"] == JSON(ISODate.instantMs("2026-11-30T18:30:00Z")! / 1000))
            guard v?["page"] == 1 else { return HTTPResponse(200, #"{"data":{"Page":{"airingSchedules":[],"pageInfo":{"hasNextPage":false}}}}"#) }
            func media(_ id: Int, _ more: String = "") -> String { #"{"id":\#(id),"idMal":\#(id + 100),"type":"ANIME","format":"TV","title":{"english":"Name Season 2"},"coverImage":{"large":"p"},"averageScore":81,"description":"A<br>b <i>c</i>"\#(more)}"# }
            let at = ISODate.instantMs("2026-12-10T20:00:00Z")! / 1000
            return HTTPResponse(200, #"{"data":{"Page":{"airingSchedules":[{"airingAt":\#(at),"episode":5,"media":\#(media(1))},{"airingAt":\#(at),"episode":5,"media":\#(media(2, #","isAdult":true"#))}],"pageInfo":{"hasNextPage":true}}}}"#)
        }
        let out = try await ask(http, .anime, clock: clock(zone: "Asia/Kolkata"))
        #expect(out.map(\.id) == ["mal:101:1:5"])
        #expect(out[0].label == "Name S2 E05")
        #expect(out[0].date == "2026-12-11")
        #expect(out[0].title.description == "A b c")
        #expect(out[0].title.imdbRating == "8.1")
    }

    @Test func dubbedEpisodes() async throws {
        let at = ISODate.instantMs("2026-12-10T20:00:00Z")! / 1000
        let http = web { a in
            a.host == "raw.githubusercontent.com" ? [["id": 3, "format": "TV", "title": ["romaji": "R"], "airingSchedule": ["nodes": [["episode": 2, "airingAt": JSON(at)], ["episode": 3, "airingAt": 5]]]]] : nil
        }
        #expect(try await ask(http, .anime, dubbed: true).map(\.id) == ["anilist:3:1:2"])
    }

    @Test func traktsOwnAndAnticipated() async throws {
        let http = StubHTTP { r in
            let a = WebAsk(r.url)
            if a.path == "/sync/watchlist" || a.path.hasPrefix("/calendars/") { #expect(r.headers["Authorization"] == "Bearer tok") } else { #expect(r.headers["Authorization"] == nil) }
            let body: JSON? = switch a.path {
            case "/calendars/my/shows/2026-12-22/31": [["first_aired": "2026-12-24T01:00:00.000Z", "episode": ["season": 1, "number": 2, "title": "E"], "show": ["title": "S", "ids": ["imdb": "tt1"]]]]
            case "/calendars/my/movies/2026-12-22/31": [["released": "2026-12-25", "movie": ["title": "M", "ids": ["tmdb": 5]]]]
            case "/shows/anticipated": [["show": ["title": "New", "first_aired": "2026-12-28T00:00:00Z", "overview": "O", "ids": ["imdb": "tt2"]]], ["show": ["title": "Later", "first_aired": "2027-03-28T00:00:00Z", "ids": ["imdb": "tt3"]]]]
            case "/movies/anticipated": []
            case "/meta/series/tt1.json": ["meta": ["id": "tt1", "name": "S", "poster": "p", "genres": ["Animation"]]]
            default: nil
            }
            return body.map { HTTPResponse(200, $0.serialized) } ?? HTTPResponse(404, "{}")
        }
        let session = TrackerSession(access: "tok")
        let mine = try await ask(http, .trakt, trakt: session, clock: clock(zone: "America/New_York"))
        #expect(mine.map(\.label) == ["S S01E02: E", "M"])
        #expect(mine.map(\.date) == ["2026-12-23", "2026-12-25"])
        #expect(mine[0].title.poster == "p")
        #expect(mine[0].isAnime)
        #expect(mine[1].title.id == "tmdb:movie:5")
        #expect(try await ask(http, .trakt, trakt: session, month: 11).isEmpty)
        await #expect(throws: BrowseFailure.refused(401)) { try await ask(http, .trakt) }
        let soon = try await ask(http, .anticipated)
        #expect(soon.map(\.id) == ["tt2:premiere"])
        #expect(soon[0].title.description == "O")
    }

    @Test func simklsLists() async throws {
        let http = StubHTTP { r in
            let a = WebAsk(r.url)
            let body: JSON? = switch a.path {
            case "/sync/all-items/all/watching": ["shows": [["show": ["title": "S", "ids": ["imdb": "tt1"]]]], "anime": [["show": ["title": "A", "ids": ["mal": 63181]]]]]
            case "/sync/all-items/all/plantowatch": .null
            case "/meta/series/tt1.json": ["meta": ["id": "tt1", "name": "S", "videos": [["season": 1, "episode": 1, "released": "2026-12-05T02:00:00.000Z"]]]]
            case "/mappings": ["titles": ["en": "A"], "episodes": ["1": ["airdate": "2026-12-01"]]]
            case "/calendar/v2/2026/12/tv.json": ["calendar": [["simkl_id": 4, "date": "2026-12-09T00:00:00Z", "episode": ["season": 1, "episode": 1]], ["simkl_id": 5, "date": "2026-12-09"]], "metadata": ["4": ["title": "T", "poster": "x/y", "ids": ["tmdb": "77"]]]]
            case "/calendar/v2/2026/12/anime.json": ["calendar": [["simkl_id": 6, "date": "2026-12-08"]], "metadata": ["6": ["title": "An", "ids": [:]]]]
            default: nil
            }
            return body.map { HTTPResponse(200, $0.serialized) } ?? HTTPResponse(404, "{}")
        }
        #expect(try await ask(http, .simkl, simkl: TrackerSession(access: "tok"), key: nil).map(\.id) == ["mal:63181:1:1", "tt1:1:1"])
        await #expect(throws: BrowseFailure.refused(401)) { try await ask(http, .simkl) }
        let new = try await ask(http, .premieres)
        #expect(new.map(\.id) == ["simkl:6", "tmdb:tv:77:1:1"])
        #expect(new[0].isAnime)
        #expect(new[1].title.poster == "https://wsrv.nl/?url=https://simkl.in/posters/x/y_m.webp&q=90")
    }
}
