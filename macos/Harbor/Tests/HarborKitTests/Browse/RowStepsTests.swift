import HarborKit
import Testing

@Suite struct RowStepsTests {
    let row = RowSteps(stride: 200, view: 950, most: 3000)

    @Test func aTurnBringsTheFirstCutCardToTheFront() {
        #expect(row.turned(0, by: 1) == 800)
        #expect(row.turned(800, by: 1) == 1600)
        #expect(row.turned(1600, by: -1) == 800)
        #expect(row.turned(790, by: 1) == 1600)
    }

    @Test func aTurnStopsAtTheEnds() {
        #expect(row.turned(2800, by: 1) == 3000)
        #expect(row.turned(400, by: -1) == 0)
        #expect(RowSteps(stride: 200, view: 100, most: 900).turned(0, by: 1) == 200)
        #expect(RowSteps(stride: 200, view: 900, most: -4).turned(0, by: 1) == 0)
    }

    /// Cards that fill the view to the last point count as whole.
    @Test func aCardShortOfItsGapIsWhole() { #expect(RowSteps(stride: 200, view: 988, most: 3000).turned(0, by: 1) == 1000) }

    @Test func aSwipeSettlesOnACard() {
        #expect(row.settled(310) == 400)
        #expect(row.settled(290) == 200)
        #expect(row.settled(2950) == 3000)
        #expect(RowSteps(stride: 200, view: 950, most: 2950).settled(2860) == 2950)
    }

    @Test func aThrownRowGlidesOn() {
        #expect(row.thrown(500, speed: 0) == 600)
        #expect(row.thrown(500, speed: 2000) == 1000)
        #expect(row.thrown(500, speed: -2000) == 0)
        #expect(row.thrown(2500, speed: 9000) == 3000)
    }

    @Test func movementsTakeTheirTime() {
        #expect(RowSteps.seconds(10) == 0.28)
        #expect(RowSteps.seconds(-5000) == 0.62)
        #expect(RowSteps.seconds(20, short: true) == 0.14)
    }

    @Test func autoScrollHasARestingPlace() {
        #expect(AutoScroll.speed(18) == 0)
        #expect(AutoScroll.speed(-10) == 0)
        #expect(AutoScroll.speed(28) == 60)
        #expect(AutoScroll.speed(-28) == -60)
    }
}
