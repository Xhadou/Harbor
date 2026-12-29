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

        /// Lea was added on the TV, on Sam's login: her title isn't his, however long the account takes to say so.
        @Test func somebodyNewOnTheLoginKeepsWhatIsTheirs() async throws {
            let me = house.me, lea = house.guest, web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            let (alone, both) = (try JSON(parsing: encodeRoster([me])), try JSON(parsing: encodeRoster([me, lea])))
            cloud.withLock { $0.logins = ["k": ["tt1": 1_000_000]]; $0.docs["account:profiles"] = (2, alone) }
            let app = try await house.enters(web, me)
            try await house.until { app.browse?.early == false && !app.homeLoading && app.profiles.count == 1 }

            #expect(try await set.vault.recordOwnership(lea.syncId, ids: ["tt5"], on: true))
            cloud.withLock { $0.logins["k"]?["tt5"] = 2_000_000; $0.docs["account:profiles"] = (3, both); $0.held = true }
            app.enter(me)
            try await house.until { app.phase == .main && app.browse?.early == true }
            let b = try #require(app.browse)
            // Pressed before anybody knows of her: it waits till they do.
            let taken = Task { await b.save(TitleRef(id: "tt5", type: "movie", name: "tt5"), false) }
            try await Task.sleep(for: .milliseconds(200))
            cloud.withLock { $0.held = false }
            #expect(await taken.value == .done)
            try await house.until { app.libraryIsOurs && !app.homeLoading && b.libraryState == .ready }
            #expect(!web.requests.contains { $0.path.hasSuffix("/datastorePut") && $0.body.contains("tt5") })
            // The page he is on stays, and has his own alone.
            try await house.until { b.library.saved.map(\.id) == ["tt1"] }
            #expect(app.browse === b && app.profiles.count == 2)
        }

        /// What waited for the account is done after Home read its list of the library: that list doesn't undo it.
        @Test func whatWaitedForTheAccountStays() async throws {
            let me = house.me, web = try await house.serve(), set = try await house.tv(web), listed = Locked(false)
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            cloud.withLock { $0.logins = ["k": ["tt1": 1_000_000, "tt2": 2_000_000]] }
            let app = try await house.enters(web, me)
            try await house.until { app.browse?.early == false && !app.homeLoading }

            cloud.withLock { $0.held = true }
            app.enter(me)
            try await house.until { app.phase == .main && app.browse?.early == true }
            let b = try #require(app.browse)
            await b.loadLibrary()
            #expect(Set(b.library.saved.map(\.id)) == ["tt1", "tt2"])
            let put = Task { await b.save(TitleRef(id: "tt5", type: "movie", name: "tt5"), true) }
            let taken = Task { await b.save(TitleRef(id: "tt1", type: "movie", name: "tt1"), false) }
            try await Task.sleep(for: .milliseconds(200))
            #expect(!web.requests.contains { $0.path.hasSuffix("/datastorePut") && $0.body.contains("tt5") })

            // Nothing is written before Home has its list, and Home isn't through before both are.
            cloud.withLock {
                $0.holds = "/catalog/movie/new"
                $0.also = { r in
                    if r.path.hasSuffix("/datastorePut"), r.body.contains("tt5") || r.body.contains("tt1") { while !listed.withLock({ $0 }) { usleep(5_000) } }
                    return nil
                }
                $0.held = false
            }
            try await house.until { app.libraryIsOurs }
            #expect(Set(app.savedTitles().map(\.id)) == ["tt1", "tt2"])
            listed.withLock { $0 = true }
            let answers = await [put.value, taken.value]
            #expect(answers == [.done, .done] && app.homeLoading)
            #expect(Set(b.library.saved.map(\.id)) == ["tt2", "tt5"])
            cloud.withLock { $0.holds = nil }
            try await house.until { !app.homeLoading }
            try await Task.sleep(for: .milliseconds(500))
            #expect(app.browse === b && Set(b.library.saved.map(\.id)) == ["tt2", "tt5"])
            #expect(b.isSaved(TitleRef(id: "tt5", type: "movie", name: "tt5")) && !b.isSaved(TitleRef(id: "tt1", type: "movie", name: "tt1")))
        }

        /// Left before the account answered: nothing is written, and the next one isn't told of it.
        @Test func aPressLeftBehindSaysNothing() async throws {
            let web = try await house.serve(), app = try await house.enters(web, house.me)
            try await house.until { app.browse?.early == false && !app.homeLoading }
            cloud.withLock { $0.held = true }
            app.enter(house.me)
            try await house.until { app.phase == .main && app.browse?.early == true }
            app.save(TitleRef(id: "tt5", type: "movie", name: "tt5"), true)
            try await Task.sleep(for: .milliseconds(100))
            app.enter(house.other)
            for _ in 0..<40 {
                #expect(app.saying?.text != tr("Couldn't save. Check your internet connection and try again."))
                try await Task.sleep(for: .milliseconds(20))
            }
            cloud.withLock { $0.held = false }
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            #expect(!web.requests.contains { $0.body.contains("tt5") })
        }

        /// Sports and one's own page come with the account: a link to them waits for it, one to a title doesn't.
        @Test func aLinkWaitsForWhatItNeeds() async throws {
            let web = try await house.serve(), app = try await house.enters(web, house.me)
            try await house.until { app.browse?.early == false && !app.homeLoading }
            for (link, waits) in [(OpenedLink.match("m1"), true), (.ownProfile, true), (.title(SharedTitle(type: "movie", id: "tt1"), video: nil), false)] {
                cloud.withLock { $0.held = true }
                app.enter(house.me)
                app.linked = link
                try await house.until { app.phase == .main && app.browse?.early == true && !app.settingUp }
                app.openLinked()
                #expect((app.linked == link) == waits)
                cloud.withLock { $0.held = false }
                try await house.until { app.libraryIsOurs && !app.homeLoading && app.linked == nil }
            }
        }
    }
}
