import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// The account takes its time at a start: what is kept here works meanwhile. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct AheadTests {
        private let house = Household()
        private var cloud: Locked<Household.Cloud> { house.cloud }

        @Test func thePlacesWorkWhileTheAccountIsRead() async throws {
            let me = house.me, web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            cloud.withLock { $0.logins = ["k": ["tt1": 1_000_000]] }
            let app = try await house.enters(web, me)
            try await house.until { app.browse?.early == false && !app.homeLoading }
            app.enter(house.other)
            try await house.until { app.browse?.early == false && !app.homeLoading }

            cloud.withLock { $0.held = true }
            app.enter(me)
            try await house.until { app.phase == .main && app.browse != nil }
            let b = try #require(app.browse)
            #expect(b.early && b.profile == me && app.settings != nil && app.homeAwaited && !app.homeLoading && !app.libraryIsOurs)
            // The library is this one's own, and nothing of it is the model's before the account answered.
            await b.loadLibrary()
            #expect(b.libraryState == .ready && b.library.history.map(\.id) == ["tt1"] && app.library.isEmpty)
            b.search.text = "matrix"
            b[.saved].kind = .movie

            cloud.withLock { $0.held = false }
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            // The same pages, with the addons: whoever typed goes on typing.
            #expect(app.browse === b && !b.early && b.descriptors.count == 1 && b.search.text == "matrix" && b[.saved].kind == .movie && !app.homeAwaited)
        }

        /// A child is held to its limits by what is kept, and its press isn't lost while they are being read.
        @Test func aChildsPressIsAnsweredAtOnce() async throws {
            let web = try await house.serve(), app = try await house.enters(web, house.me)
            try await house.until { app.browse?.early == false && !app.homeLoading }
            cloud.withLock { $0.held = true }
            app.enter(house.child)
            #expect(app.browse == nil)
            var opened: [String] = []
            app.phase == .main ? app.fits(TitleRef(id: "tt1", type: "movie", name: "x")) { opened.append("tt1") } : ()
            try await house.until { app.phase == .main && app.browse != nil }
            #expect(app.browse?.isKid == true && app.browse?.early == true)
            app.fits(TitleRef(id: "tt2", type: "movie", name: "x")) { opened.append("tt2") }
            try await house.until { app.saying?.text == tr("That isn't for this profile.") }
            #expect(opened.isEmpty)
            cloud.withLock { $0.held = false }
            try await house.until { app.libraryIsOurs && !app.homeLoading }
        }

        /// Made younger on another device: that holds as soon as the account says so.
        @Test func whatTheAccountChangedMakesThePagesAnew() async throws {
            let web = try await house.serve(), app = try await house.enters(web, house.child)
            try await house.until { app.browse?.early == false && !app.homeLoading }
            let before = try #require(app.browse)
            var younger = house.child
            younger.age = 5
            let roster = try JSON(parsing: encodeRoster([house.me, younger]))
            cloud.withLock { $0.docs["account:profiles"] = (2, roster) }
            app.enter(house.child)
            try await house.until { app.browse != nil && app.browse !== before && app.browse?.profile.age == 5 && !app.homeLoading }
            #expect(app.active?.age == 5)
        }
    }
}
