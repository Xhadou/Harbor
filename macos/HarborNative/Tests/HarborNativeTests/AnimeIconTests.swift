import AppKit
import XCTest

@testable import HarborNative

final class AnimeIconTests: XCTestCase {
    func testHarborsOwnSymbolNameIsNotReplacedAsUnknown() {
        XCTAssertEqual(SidebarItem.resolvedSymbol(for: AnimeIcon.symbolName), AnimeIcon.symbolName)
    }

    func testTheArtworkTakesTheSidebarsColourAndSitsAtSymbolSize() throws {
        let image = try XCTUnwrap(AnimeIcon.image)
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
    }
}
