import Foundation
import Testing
@testable import HarborKit

/// What a search learns of the addons that were asked before it began.
struct AnswersAheadTests {
    private let found: JSON = ["streams": [["url": "http://127.0.0.1/a.mkv"]]]

    @Test func nothingIsSaidUnlessEveryAddonWasAsked() async {
        let ahead = AnswersAhead(), answer = found
        await ahead.begin("a") { answer }
        #expect(await ahead.head([0: "a", 1: "b"]) == nil)
        #expect(await ahead.head([:]) == nil)
        // Two that ask the same get one answer between them.
        #expect(await ahead.head([0: "a", 1: "a"]) == nil)
    }

    @Test func theOnesThatAnsweredAreNamedByTheirPlaces() async throws {
        let ahead = AnswersAhead(), answer = found, before = ContinuousClock.now
        await ahead.begin("a") { answer }
        await ahead.begin("b") { try await Task.sleep(for: .seconds(60)); return answer }
        while await ahead.awaited > 1 { try await Task.sleep(for: .milliseconds(5)) }
        let head = try #require(await ahead.head([0: "a", 2: "b"]))
        #expect(head.ready == [0] && head.since >= before && head.since <= ContinuousClock.now)
        #expect(head.first != nil)
        // Looking takes nothing.
        #expect(await ahead.take("a") == answer)
        #expect(await ahead.head([0: "a", 2: "b"]) == nil)
    }
}
