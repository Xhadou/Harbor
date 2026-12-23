import Testing
@testable import HarborUI

@MainActor
struct CardNavTests {
    private func nav() -> CardNav {
        let n = CardNav()
        n.lines = { [
            .init(row: "a", items: ["1", "2", "3"]),
            .init(row: "empty", items: []),
            .init(row: "grid", items: ["1", "2", "3", "4", "5"], columns: 2),
        ] }
        return n
    }

    @Test func theFirstKeyLandsOnTheFirstCard() {
        let n = nav()
        n.move(dx: 0, dy: 1)
        #expect(n.focus == CardID(row: "a", item: "1"))
        #expect(n.lit(CardID(row: "a", item: "1")).on)
    }

    @Test func rowsWithNothingInThemAreSteppedOver() {
        let n = nav()
        n.set(CardID(row: "a", item: "1"))
        n.move(dx: 0, dy: 1)
        #expect(n.focus?.row == "grid")
        n.move(dx: 0, dy: -1)
        #expect(n.focus?.row == "a")
    }

    /// What was pressed may be gone after: the keys go on from its row, not from the top of the page.
    @Test func aCardThatWentLeavesTheKeysInItsRow() {
        let n = nav()
        n.set(CardID(row: "grid", item: "gone"))
        n.move(dx: 0, dy: 1)
        #expect(n.focus == CardID(row: "grid", item: "1"))
        n.set(CardID(row: "left", item: "1"))
        n.move(dx: 0, dy: 1)
        #expect(n.focus == CardID(row: "a", item: "1"))
    }

    @Test func aGridIsWalkedByItsColumns() {
        let n = nav()
        n.set(CardID(row: "grid", item: "2"))
        n.move(dx: 0, dy: 1)
        #expect(n.focus?.item == "4")
        n.move(dx: 0, dy: 1) // the last row is shorter
        #expect(n.focus?.item == "5")
    }

    @Test func onlyOneCardIsLit() {
        let n = nav()
        n.set(CardID(row: "a", item: "1"))
        n.move(dx: 1, dy: 0)
        #expect(!n.lit(CardID(row: "a", item: "1")).on && n.lit(CardID(row: "a", item: "2")).on)
        n.set(nil)
        #expect(n.focus == nil)
    }
}
