import SwiftUI
import Testing
@testable import HarborUI

@MainActor
@Suite struct NavigationMarkTests {
    @Test func everyDestinationHasArtwork() throws {
        let pages = SettingsCatalog.pages.map { $0.navigationMark().name }
        let places = Place.allCases.map(\.rawValue)
        for key in places + pages + Array(NavigationMark.actions.values) + Array(navigationPaths.keys) {
            let path = try #require(navigationPaths[key], "Missing mark for \(key)")
            #expect(!path.isEmpty)
            #expect(CGRect(x: 0, y: 0, width: 24, height: 24).contains(path.boundingRect))
        }
        #expect(pages.contains("motion"))
        #expect(places.contains("anime"))
    }
}
