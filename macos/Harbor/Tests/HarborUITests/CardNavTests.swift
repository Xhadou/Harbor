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

    @Test func aRowsButtonStandsAfterItsLastCard() {
        let n = nav(), end = CardID(row: "a", item: CardNav.end)
        n.set(CardID(row: "a", item: "3"))
        #expect(!n.move(dx: 1, dy: 0)) // it has none
        var pressed = false
        n.pressing(end) { pressed = true }
        #expect(n.move(dx: 1, dy: 0) && n.focus == end && n.press() && pressed)
        #expect(!n.move(dx: 1, dy: 0))
        n.move(dx: 0, dy: 1)
        #expect(n.focus?.row == "grid")
        n.set(end)
        n.move(dx: -1, dy: 0)
        #expect(n.focus?.item == "3")
    }

    /// Clearing the last card must not leave the keys on "Dismiss all".
    @Test func clearingTheLastCardGoesBackAndNotToTheButton() {
        let n = nav()
        n.pressing(CardID(row: "a", item: CardNav.end)) {}
        n.clearing(CardID(row: "a", item: "3")) {}
        n.set(CardID(row: "a", item: "3"))
        #expect(n.clear() && n.focus?.item == "2")
        n.clearing(CardID(row: "a", item: "2")) {}
        #expect(n.clear() && n.focus?.item == "3")
    }
}
