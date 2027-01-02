import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// Letterboxd is there through an address of Stremboxd's that the profile has installed, and nothing else. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(2)))
    struct LetterboxdDeskTests {
        private let house = Household()

        /// Stand-ins at /lb (with a watchlist), /bare (without one) and /else (another addon).
        private func stands() {
            house.cloud.withLock { c in
                c.also = { r in
                    func addon(_ id: String, _ lists: [String]) -> Loopback.Response {
                        .text(JSON.object(["id": .string(id), "name": "Stremboxd", "version": "1.0.0", "types": ["movie"], "resources": ["catalog"],
                                           "catalogs": .array(lists.map { ["type": "movie", "id": .string($0), "name": .string($0)] })]).serialized)
                    }
                    if r.path.hasSuffix("/lb/manifest.json") { return addon("community.stremboxd", ["letterboxd-popular", "letterboxd-watchlist"]) }
                    if r.path.hasSuffix("/bare/manifest.json") { return addon("community.stremboxd", ["letterboxd-popular"]) }
                    if r.path.hasSuffix("/else/manifest.json") { return addon("somebody.else", ["watchlist"]) }
                    if r.path.hasSuffix("/lb/catalog/movie/letterboxd-watchlist.json") {
                        return .text(#"{"metas":[{"id":"tt1","type":"movie","name":"Heat"},{"id":"tt2","type":"movie","name":"Ran"},{"id":"tt1","type":"movie","name":"Heat"}]}"#)
                    }
                    return nil
                }
            }
        }

        private func sites(_ app: AppModel) -> SiteDesk { app.extras.sites }

        @Test func onlyAnAddressOfTheirsIsTaken() async throws {
            stands()
            let web = try await house.serve(), app = try await house.app(web, on: house.other), desk = sites(app)
            #expect(!desk.letterboxdOn && desk.stremboxd == nil && !desk.setUpAgain)
            #expect(await desk.install("not an address") == tr("Couldn't read that addon URL."))
            #expect(await desk.install(web.origin + "/nothing/manifest.json") == tr("Couldn't read that addon URL."))
            #expect(await desk.install(web.origin + "/else/manifest.json") == tr("That address isn't from stremboxd.com."))
            #expect(app.extras.addons.all.compactMap(AddonManager.idOf) == ["here"])

            #expect(await desk.install(web.origin + "/lb/manifest.json") == nil)
            #expect(desk.stremboxd != nil)
            try await house.until { desk.letterboxdOn }
            #expect(app.extras.addons.all.compactMap(AddonManager.idOf) == ["here", "community.stremboxd"])

            app.extras.addons.remove(try #require(desk.stremboxd))
            try await house.until { !desk.letterboxdOn }
            #expect(desk.stremboxd == nil)
        }

        @Test func theLibraryHasItsWatchlist() async throws {
            stands()
            let web = try await house.serve(), app = try await house.app(web, on: house.other), desk = sites(app)
            #expect(LibraryTab.letterboxd.offered(try #require(app.browse)) == false)
            #expect(await desk.install(web.origin + "/lb/manifest.json") == nil)
            try await house.until { desk.letterboxdOn && !app.homeLoading }
            let session = try #require(app.browse)
            #expect(LibraryTab.letterboxd.offered(session))
            await session.lists.load(.letterboxd)
            #expect(session.lists.phase(.letterboxd) == .ready && session.lists.sites.films.map(\.id) == ["tt1", "tt2"])
            #expect(desk.watchlist?.id == "letterboxd-watchlist")
            // Nothing but the manifest and what it lists was asked for.
            let asked = web.requests.map(\.path).filter { $0.contains("/lb/") || $0.contains("stremboxd") }
            #expect(!asked.isEmpty && asked.allSatisfy { $0.contains("/lb/manifest.json") || $0.contains("/lb/catalog/movie/letterboxd-") })
        }

        @Test func anAddressWithoutAWatchlistSaysSo() async throws {
            stands()
            let web = try await house.serve(), app = try await house.app(web, on: house.other), desk = sites(app)
            #expect(await desk.install(web.origin + "/bare/manifest.json") == nil)
            try await house.until { desk.letterboxdOn && !app.homeLoading }
            let session = try #require(app.browse)
            await session.lists.load(.letterboxd)
            #expect(session.lists.phase(.letterboxd) == .ready && session.lists.sites.films.isEmpty && desk.watchlist == nil)
        }

        /// Reviews stand on a film's page where an address is installed; friends' need a name known from before.
        @Test func aFilmsPageHasTheReviews() async throws {
            stands()
            let web = try await house.serve(), app = try await house.app(web, on: house.other), desk = sites(app)
            let film = TitleModel(ref: TitleRef(id: "tt1", type: "movie", name: "Heat"))
            film.meta = Meta(id: "tt1", type: "movie", name: "Heat")
            app.change("letterboxd", ["enabled": true, "username": "kay"])
            await film.trackSites(app)
            #expect(film.letterboxd == nil)
            #expect(await desk.install(web.origin + "/lb/manifest.json") == nil)
            try await house.until { desk.letterboxdOn }
            await film.trackSites(app)
            #expect(film.letterboxd?.member == "kay")
            app.change("letterboxd", ["enabled": true, "username": ""])
            await film.trackSites(app)
            #expect(film.letterboxd != nil && film.letterboxd?.member == nil)
        }

        /// Taken out from the Letterboxd page, it isn't asked to be set up again.
        @Test func removingItThereIsTheEndOfIt() async throws {
            stands()
            let web = try await house.serve(), app = try await house.app(web, on: house.other), desk = sites(app)
            app.change("letterboxd", ["enabled": true, "username": "kay"])
            #expect(await desk.install(web.origin + "/lb/manifest.json") == nil)
            try await house.until { desk.letterboxdOn }
            desk.remove(try #require(desk.stremboxd))
            try await house.until { desk.stremboxd == nil && !desk.letterboxdOn }
            #expect(!desk.setUpAgain)
            #expect(app.setting("letterboxd") == ["enabled": false, "username": "kay"])
        }

        /// Nothing there is rated for a child, whatever its profile has installed.
        @Test func aChildHasNone() async throws {
            stands()
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.recordAddons(house.child.syncId, before: [], after: [AddonEntry(url: web.origin + "/lb/manifest.json", id: "community.stremboxd", name: "Stremboxd", order: 1)]))
            let app = try await house.app(web, on: house.child)
            #expect(app.addons.contains { $0.id == "community.stremboxd" } && !sites(app).letterboxdOn)
        }

        @Test func theOldSignInGoesAndItsNameStays() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.me), desk = sites(app), id = house.me.syncId
            app.change("letterboxd", ["enabled": true, "mode": "full", "username": "", "later": 5])
            await app.trackers.keep(id, Letterboxd.key, #"{"userToken":"tok","userId":"u1","username":"kay","loginAt":1}"#)
            await desk.read(house.me)
            #expect(await app.trackers.kept(id, Letterboxd.key) == nil)
            #expect(app.setting("letterboxd") == ["enabled": true, "mode": "full", "username": "kay", "later": 5])
            #expect(await app.readSettings(id)["letterboxd"]?["username"] == "kay")
            // Used before, and no address yet.
            #expect(desk.setUpAgain && !desk.letterboxdOn)
            #expect(!web.requests.contains { $0.path.contains("stremboxd") })
        }

        @Test func aNameThatIsThereIsKept() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.me), desk = sites(app), id = house.me.syncId
            app.change("letterboxd", ["enabled": true, "username": "ann"])
            await app.trackers.keep(id, Letterboxd.key, #"{"userToken":"tok","userId":"u1","username":"kay","loginAt":1}"#)
            await desk.read(house.me)
            #expect(await app.trackers.kept(id, Letterboxd.key) == nil)
            #expect(app.setting("letterboxd")?["username"] == "ann")
        }
    }
}
