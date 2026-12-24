import Testing
@testable import HarborUI

struct OrderTests {
    @Test func oneLineIsTakenToAnotherPlace() {
        #expect(["a", "b", "c", "d"].moving(0, to: 2) == ["b", "c", "a", "d"])
        #expect(["a", "b", "c", "d"].moving(3, to: 0) == ["d", "a", "b", "c"])
        #expect(["a", "b"].moving(1, to: 1) == ["a", "b"])
        #expect(["a", "b"].moving(0, to: 5) == ["a", "b"])
    }
}
