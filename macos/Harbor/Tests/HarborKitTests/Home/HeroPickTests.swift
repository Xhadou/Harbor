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
                HTTPResponse(status: 200, body: Data((#"{"results":["# + of.map { #"{"id":\#($0.0),"title":"\#($0.1)","name":"\#($0.1)","original_language":"\#($0.2)","backdrop_path":"/b"}"# }.joined(separator: ",") + "]}").utf8))
            }
            if r.url.contains("simkl.in") { return HTTPResponse(status: 200, body: Data(#"{"movies":[{"title":"M","ids":{"imdb":"tt1"},"release_date":"01/02/2024"},{"title":"No id","ids":{}}],"tv":[{"title":"S","ids":{"imdb":"tt2"}}]}"#.utf8)) }
            if r.url.contains("/trending/movie/") { return films((1, "A", "en"), (2, "B", "ko")) }
            if r.url.contains("/trending/tv/") { return films((4, "D", "ja")) }
            if r.url.contains("/discover/movie") { return films((5, "Cinema", "en")) }
            if r.url.contains("/tv/on_the_air") { return films((6, "Air", "en")) }
            if r.url.contains("cinemeta"), r.url.contains("/movie/") { return HTTPResponse(status: 200, body: Data(#"{"metas":[{"id":"tt9","type":"movie","name":"Top"},{"id":"tt1","type":"movie","name":"M"}]}"#.utf8)) }
            return HTTPResponse(status: 404, body: Data())
        }
    }

    @Test func itsListsAreTheOnesHomeHas() async throws {
        let http = answers()
        func lists(_ feed: HeroFeed, _ settings: String = "{}") async throws -> [[String]] {
            await Browsing(profile: nil, settings: try JSON(parsing: settings).object, tmdbKey: "k", http: http).heroLists(feed, profile: "me", trackers: trackers(http), outside: http).map { $0.map(\.name) }
        }
        #expect(try await lists(.trending) == [["A", "B"], ["D"], ["Cinema"], ["Air"]])
        #expect(try await lists(.trending, #"{"homeLanguages":["en"]}"#) == [["A"], [], ["Cinema"], ["Air"]])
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
}
