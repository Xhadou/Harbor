import XCTest

@testable import HarborNative

final class ScrollBarsTests: XCTestCase {
    func testBarsShowOnlyWhileScrollingEvenWithAMousePluggedIn() {
        XCTAssertEqual(scrollBarsOverride(userSetting: nil), "WhenScrolling")
        XCTAssertEqual(scrollBarsOverride(userSetting: "Automatic"), "WhenScrolling")
    }

    func testAChosenAlwaysIsLeftAlone() {
        XCTAssertNil(scrollBarsOverride(userSetting: "Always"))
    }
}
