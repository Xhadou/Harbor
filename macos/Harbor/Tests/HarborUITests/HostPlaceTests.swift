import HarborKit
import Testing
@testable import HarborUI

/// Every page the released app can say its host is on has one here.
@MainActor
struct HostPlaceTests {
    @Test func pagesByTheReleasedNames() {
        #expect(Party.place(of: "home") == .home && Party.place(of: "anime") == .anime && Party.place(of: "queue") == .library)
        #expect(Party.place(of: "addon-detail") == .addons && Party.place(of: "something-new") == .discover)
    }
}
