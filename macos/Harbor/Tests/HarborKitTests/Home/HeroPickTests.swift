import Foundation
@testable import HarborKit
import Testing

struct HeroPickTests {
    private func trackers(_ http: StubHTTP) -> Trackers { Trackers(store: MemoryStore(), secrets: MemoryStore(), version: "test", primary: { "me" }, http: http, malApp: "") }

    @Test func eachListGivesItsFirstUnseenTitle() {
        let lists = [["a1", "a2"], ["b1", "b2"], ["a1", "c2"], ["d1"]]
        #expect(heroTurns(lists, id: { $0 }) == ["a1", "b1", "c2", "d1"])
        #expect(heroTurns(lists, id: { $0 }) { $0 != "b1" && $0 != "d1" } == ["a1", "b2", "c2", "a2"])
        // A list that didn't come is made up for by the others.
        #expect(heroTurns([[], ["b1", "b2", "b3"], [], ["d1"]], id: { $0 }) == ["b1", "d1", "b2", "b3"])
        #expect(heroTurns([[String]](), id: { $0 }).isEmpty)
        #expect(heroTurns([["a", "a", "b"]], most: 8, id: { $0 }) == ["a", "b"])
    }

    @Test func theFactsAreWhenHowLongAndWhat() {
        #expect(heroFacts(when: "2024", length: " 148 min ", genres: ["Action", " ", "Sci-Fi", "Drama"]) == ["2024", "148 min", "Action, Sci-Fi"])
        #expect(heroFacts(when: nil, length: "", genres: []).isEmpty)
    }

    @Test func aDragGoesOnWhenItWentFarEnoughOrWasThrown() {
        #expect(!HeroDrag.isDrag(6) && HeroDrag.isDrag(-7))
        #expect(HeroDrag.lands(-190, speed: 0, width: 1000, first: true, last: false) == 1)
        #expect(HeroDrag.lands(-100, speed: 0, width: 1000, first: true, last: false) == 0)
        #expect(HeroDrag.lands(-40, speed: -600, width: 1000, first: false, last: false) == 1)
        #expect(HeroDrag.lands(190, speed: 0, width: 1000, first: false, last: true) == -1)
        // Past either end there is nothing.
        #expect(HeroDrag.lands(400, speed: 900, width: 1000, first: true, last: false) == 0)
        #expect(HeroDrag.lands(-400, speed: -900, width: 1000, first: false, last: true) == 0)
        #expect(HeroDrag.place(-300, width: 1000, first: true, last: false) == -300)
        let band = HeroDrag.place(300, width: 1000, first: true, last: false)
        #expect(band > 100 && band < 200 && HeroDrag.place(-300, width: 1000, first: false, last: true) == -band)
    }

    private func answers() -> StubHTTP {
        StubHTTP { r in
            func films(_ of: (Int, String, String)...) -> HTTPResponse {
                HTTPResponse(status: 200, body: Data((#"{"results":["# + of.map { #"{"id":\#($0.0),"title":"\#($0.1)","name":"\#($0.1)","original_language":"\#($0.2)","backdrop_path":"/b","release_date":"2020-01-01","first_air_date":"2020-01-01","vote_average":7.5,"vote_count":900}"# }.joined(separator: ",") + "]}").utf8))
            }
            if r.url.contains("simkl.in") { return HTTPResponse(status: 200, body: Data(#"{"movies":[{"title":"M","ids":{"imdb":"tt1"},"release_date":"01/02/2024"},{"title":"No id","ids":{}}],"tv":[{"title":"S","ids":{"imdb":"tt2"}}]}"#.utf8)) }
            if r.url.contains("/trending/movie/") { return films((1, "A", "en"), (2, "B", "ko")) }
            if r.url.contains("/trending/tv/") { return films((4, "D", "ja")) }
            if r.url.contains("/tv/on_the_air") { return films((6, "Air", "en")) }
            if r.url.contains("cinemeta"), r.url.contains("/movie/") { return HTTPResponse(status: 200, body: Data(#"{"metas":[{"id":"tt9","type":"movie","name":"Top"},{"id":"tt1","type":"movie","name":"M"}]}"#.utf8)) }
            return HTTPResponse(status: 404, body: Data())
        }
    }

    @Test func itsListsAreTheOnesHomeHas() async throws {
        let http = answers()
        func lists(_ feed: HeroFeed, _ settings: String = "{}") async throws -> [[String]] {
            await Browsing(profile: nil, settings: try JSON(parsing: settings).object, tmdbKey: "k", http: http, clock: Self.clock(0)).heroLists(feed, profile: "me", trackers: trackers(http), outside: http).map { $0.map(\.name) }
        }
        #expect(try await lists(.trending) == [["A", "B"], ["D"], ["Air"]])
        #expect(try await lists(.trending, #"{"homeLanguages":["en"]}"#) == [["A"], [], ["Air"]])
        #expect(try await lists(.simkl) == [["M"], ["S"]])
        #expect(try await lists(.classic).isEmpty)
        // Nobody is signed in there: Home's own rows fill it.
        #expect(try await lists(.trakt).allSatisfy(\.isEmpty))
    }

    @Test func aTitleIsFoundInTodaysListsByAnyOfItsIds() async throws {
        let http = answers()
        let places = await Browsing(profile: nil, settings: nil, tmdbKey: "k", http: http).heroPlaces(profile: "me", trackers: trackers(http), outside: http)
        let m = places.of(["tt1", "tmdb:movie:2"], movie: true)
        #expect(m == [HeroPlace(list: .tmdb, number: 2), HeroPlace(list: .simkl, number: 1), HeroPlace(list: .cinemeta, number: 2)])
        #expect(HeroPlaces.first(m, feed: .trending)?.number == 2 && HeroPlaces.first(m, feed: .simkl)?.number == 1 && HeroPlaces.first(m, feed: .trakt)?.list == .tmdb)
        // A show by the same id is another title, and one far down is said nothing of.
        #expect(places.of(["tt1"], movie: false).isEmpty)
        #expect(HeroPlaces.first([HeroPlace(list: .simkl, number: 40)], feed: .simkl) == nil)
    }

    /// 2 January 2027, and `days` after.
    private static func clock(_ days: Int) -> BrowseClock { BrowseClock(now: { 1_798_891_200_000 + days * 86_400_000 }, zone: .gmt) }

    private func title(_ id: Int, _ name: String, date: String, score: Double = 7.5, votes: Int = 900, genres: [Int] = [18]) -> String {
        #"{"id":\#(id),"title":"\#(name)","name":"\#(name)","backdrop_path":"/b","release_date":"\#(date)","first_air_date":"\#(date)","vote_average":\#(score),"vote_count":\#(votes),"genre_ids":\#(genres)}"#
    }

    private func page(_ body: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(body.utf8)) }

    @Test func onlyWhatCanBeWatchedWellAtHomeAndIsWellThoughtOfStandsLarge() async {
        let films = [
            title(1, "Old", date: "2024-05-01"),
            title(2, "In cinemas", date: "2026-12-18"),
            title(3, "Home already", date: "2026-11-01"),
            title(4, "Home next week", date: "2026-11-02"),
            title(5, "Not out", date: "2027-05-01"),
            title(6, "Disliked", date: "2024-05-01", score: 5.9),
            title(7, "Hardly seen", date: "2024-05-01", votes: 12),
        ]
        let shows = [
            title(11, "Drama", date: "2020-01-01"),
            title(12, "Talk", date: "2020-01-01", genres: [10767]),
            title(13, "Soap", date: "2020-01-01", genres: [10766]),
            title(14, "New series", date: "2026-12-01", votes: 25),
            title(15, "Old and unseen", date: "2020-01-01", votes: 25),
            title(16, "Not aired", date: "2027-02-01"),
        ]
        @Sendable func dates(_ list: String) -> HTTPResponse { page(#"{"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[\#(list)]}]}}"#) }
        @Sendable func day(_ type: Int, _ date: String) -> String { #"{"type":\#(type),"release_date":"\#(date)T00:00:00.000Z"}"# }
        let http = StubHTTP { r in
            if r.url.contains("/trending/movie/") { return page(#"{"results":[\#(films.joined(separator: ","))]}"#) }
            if r.url.contains("/trending/tv/") { return page(#"{"results":[\#(shows.joined(separator: ","))]}"#) }
            if r.url.contains("/movie/2?") { return dates(day(3, "2026-12-18")) }
            if r.url.contains("/movie/3?") { return dates(day(3, "2026-11-01") + "," + day(4, "2026-12-20")) }
            if r.url.contains("/movie/4?") { return dates(day(4, "2027-01-09")) }
            return HTTPResponse(status: 404, body: Data())
        }
        let lists = await Browsing(profile: nil, settings: nil, tmdbKey: "k", http: http, clock: Self.clock(0)).heroLists(.trending, profile: "me", trackers: trackers(http), outside: http)
        #expect(lists.map { Set($0.map(\.name)) } == [["Old", "Home already"], ["Drama", "New series"], []])
        // A film long out of cinemas is not asked about.
        #expect(!http.sent.contains { $0.url.contains("/movie/1?") })
    }

    @Test func anotherDayStartsAtAnotherTitle() async {
        let films = (1...5).map { title($0, "F\($0)", date: "2024-05-01") }.joined(separator: ",")
        let http = StubHTTP { r in r.url.contains("/trending/movie/") ? page(#"{"results":[\#(films)]}"#) : HTTPResponse(status: 404, body: Data()) }
        func first(_ days: Int) async -> String? {
            await Browsing(profile: nil, settings: nil, tmdbKey: "k", http: http, clock: Self.clock(days)).heroLists(.trending, profile: "me", trackers: trackers(http), outside: http)[0].first?.name
        }
        let today = await first(0), again = await first(0), tomorrow = await first(1)
        #expect(today == again && today != tomorrow)
    }

    @Test func withoutTmdbAFilmHasToHaveBeenOutForAWhile() async {
        let http = StubHTTP { r in
            r.url.contains("/movie/") ? page(#"{"metas":[{"id":"tt1","type":"movie","name":"Old","released":"2024-05-01T00:00:00.000Z"},{"id":"tt2","type":"movie","name":"New","released":"2026-12-18T00:00:00.000Z"},{"id":"tt3","type":"movie","name":"This year","releaseInfo":"2027"},{"id":"tt4","type":"movie","name":"Years ago","releaseInfo":"2019"},{"id":"tt5","type":"movie","name":"Poor","releaseInfo":"2019","imdbRating":"4.8"}]}"#) : HTTPResponse(status: 404, body: Data())
        }
        let lists = await Browsing(profile: nil, settings: nil, tmdbKey: nil, http: http, clock: Self.clock(0)).heroLists(.trending, profile: "me", trackers: trackers(http), outside: http)
        #expect(Set(lists[0].map(\.name)) == ["Old", "Years ago"])
    }
}
