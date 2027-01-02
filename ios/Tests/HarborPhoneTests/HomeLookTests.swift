import SwiftUI
import Testing
@testable import HarborKit
@testable import HarborPhone

@MainActor
struct HomeLookTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id) }
    private func left(_ id: String) -> ContinueItem { ContinueItem(title: film(id), videoId: id, offsetMs: 60_000, durationMs: 600_000) }
    private func row(_ id: String, ranked: Bool = false) -> HomePart {
        var r = ShelfRow(id: id, title: id, addon: nil, type: "movie", items: [film("\(id)0")], key: id)
        r.ranked = ranked ? true : nil
        return .row(r)
    }

    @Test func continueSplitTakesOneAndTwo() {
        let split = ContinueSplit(["a", "b", "c", "d"].map(left))
        #expect(split.lead?.videoId == "a")
        #expect(split.tiles.map(\.videoId) == ["b", "c"])
    }

    @Test func continueSplitOfOneHasNoTiles() {
        let split = ContinueSplit([left("a")])
        #expect(split.lead?.videoId == "a")
        #expect(split.tiles.isEmpty)
    }

    @Test func seeAllSkipsRankedAndBecauseRows() {
        #expect(HomePart.seeAllAfter([.hero, row("top", ranked: true), row(Because.key), row("first"), row("second")]) == "first")
        #expect(HomePart.seeAllAfter([.hero, row("top", ranked: true)]) == nil)
    }

    @Test func feedSeeAllSkipsTheTen() {
        #expect(FeedOrder.seeAll([("ten", true, true), ("short", false, false), ("long", false, true), ("more", false, true)]) == "long")
        #expect(FeedOrder.seeAll([("ten", true, true)]) == nil)
    }

    @Test func heroIsSeventyTwoPercent() {
        #expect(heroHeight(874) == 629)
        #expect(heroHeight(600) == 500)
    }

    @Test func featureNeedsFourItems() {
        let three = [film("a"), film("b"), film("c")]
        #expect(WallHead.feature(three).head == nil)
        #expect(WallHead.feature(three).rest == three)
        #expect(WallHead.feature([]).head == nil)
    }

    @Test func featureIsTheFirst() {
        let four = [film("a"), film("b"), film("c"), film("d")]
        #expect(WallHead.feature(four).head == film("a"))
        #expect(WallHead.feature(four).rest == [film("b"), film("c"), film("d")])
    }
}
