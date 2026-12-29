import Foundation
import Testing
@testable import HarborKit

struct TitleReasonsTests {
    private static let crew = """
    {"results":{"bindings":[
     {"tmdb":{"value":"9"},"otherLabel":{"value":"Same Hands"},"shared":{"value":"4"},"who":{"value":"Ann | http://x | Bob"}},
     {"tmdb":{"value":"5"},"otherLabel":{"value":"http://www.wikidata.org/entity/Q1"},"shared":{"value":"3"}},
     {"otherLabel":{"value":"No number"},"shared":{"value":"3"}}]}}
    """

    @Test func sharedCrewIsAskedOnceAMonth() async {
        let http = StubHTTP { _ in HTTPResponse(200, Self.crew) }
        let clock = TestClock(), b = TitleBackgrounds(http: http, kept: MemoryStore(), version: "1", clock: clock.read)
        let films = await b.sharedCrew(of: "tt1")
        #expect(films == [SharedCrewFilm(tmdb: 9, name: "Same Hands", shared: 4, who: ["Ann", "Bob"])])
        _ = await b.sharedCrew(of: "tt1")
        #expect(http.sent.count == 1)
        clock.advance(31 * 24 * 3_600_000)
        _ = await b.sharedCrew(of: "tt1")
        #expect(http.sent.count == 2)
        #expect(await b.sharedCrew(of: "tmdb:1").isEmpty && http.sent.count == 2)
    }

    @Test func thoseWithAReasonComeFirstInEachList() {
        let family = Adaptation(title: "The Book", authors: [], year: nil, versions: [.init(tmdb: 2, name: "Old", year: 1960, isMovie: true), .init(tmdb: 9, name: "Same Hands", year: 1970, isMovie: true)])
        let why = TitleReason.of(family, [SharedCrewFilm(tmdb: 9, name: "Same Hands", shared: 4, who: ["Ann", "Bob"])])
        #expect(why["tmdb:movie:2"] == TitleReason(why: .source, detail: "The Book", rank: 1))
        #expect(why["tmdb:movie:9"] == TitleReason(why: .crew(4), detail: "Ann, Bob", rank: 104))
        let all = [1, 2, 9, 4, 5].map { Meta(id: "tmdb:movie:\($0)", type: "movie", name: "\($0)") }
        #expect(TitleReason.ordered(all, first: 3, by: why).map(\.name) == ["9", "2", "1", "4", "5"])
        #expect(TitleReason.ordered(all, first: 1, by: why).map(\.name) == ["1", "9", "2", "4", "5"])
        #expect(TitleReason.ordered(all, first: 9, by: [:]) == all)
    }

    @Test func favouritesAreSaidShort() {
        #expect([842, 1000, 4210, 12_500, 128_400].map(AnimeDetails.count) == ["842", "1K", "4.2K", "12.5K", "128K"])
    }
}
