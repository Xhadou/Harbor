import Foundation
import Testing
@testable import HarborKit

private final class Day: @unchecked Sendable { var ms = 1_766_500_000_000 }

struct OmdbBudgetTests {
    @Test func countsToMidnightAndLeavesTheLastTenthToTitlePages() {
        let day = Day(), store = MemoryStore(), b = OmdbBudget(store: store, now: { day.ms })
        for _ in 0..<900 { b.took(HTTPResponse(200, #"{"Response":"True"}"#)) }
        #expect(b.state.used == 900 && b.allows() && !b.allows(list: true))
        #expect(OmdbBudget(store: store, now: { day.ms }).state.used == 900)
        b.took(HTTPResponse(200, #"{"Response":"False","Error":"Request limit reached!"}"#))
        #expect(b.state.exhausted && !b.allows())
        day.ms += 86_400_000
        #expect(b.state.used == 0 && b.allows(list: true))
    }

    @Test func aRefusedKeyIsNotAskedAgain() async {
        let b = OmdbBudget(), http = StubHTTP { _ in HTTPResponse(401, #"{"Response":"False","Error":"Invalid API key!"}"#) }
        _ = await Ratings.fetch(http, imdb: "tt1", movie: true, omdbKey: "k", mdblistKey: nil, budget: b)
        _ = await Ratings.fetch(http, imdb: "tt2", movie: true, omdbKey: "k", mdblistKey: nil, budget: b)
        #expect(http.sent.count == 1 && b.state.keyInvalid)
        b.newKey()
        #expect(b.allows())
    }
}
