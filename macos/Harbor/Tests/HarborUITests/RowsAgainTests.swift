import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// Home's rows once they are hours old. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(2)))
    struct RowsAgainTests {
        private let house = Household()
        private var cloud: Locked<Household.Cloud> { house.cloud }
        private func rows(_ app: AppModel) -> [[String]] { app.home.rows.map { $0.items.map(\.id) } }
        private var hoursAgo: Int { nowMs() - 5 * 3_600_000 }

        private func read(_ app: AppModel) async throws {
            app.rowsAgain()
            #expect(app.rowsTask != nil && !app.homeLoading)
            await app.rowsTask?.value
        }

        @Test func onlyAfterFourHoursAndNotDuringAFilm() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            #expect(app.rowsRead > 0)
            app.rowsAgain()
            #expect(app.rowsTask == nil)
            app.rowsRead = nowMs() - 3 * 3_600_000
            app.rowsAgain()
            #expect(app.rowsTask == nil)
            app.rowsRead = hoursAgo
            app.playback = PlaybackRequest(atHome: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: "tt1")
            app.rowsAgain()
            #expect(app.rowsTask == nil)
            app.playback = nil
            try await read(app)
            #expect(app.rowsTask == nil && nowMs() - app.rowsRead < 60_000)
        }

        @Test func aRowThatDoesNotAnswerStays() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            #expect(rows(app) == [["tt9"], ["tt8"]])
            cloud.withLock { $0.row = ["tt10", "tt9"]; $0.fails = "/catalog/movie/new" }
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(rows(app) == [["tt10", "tt9"], ["tt8"]] && app.home.hero.map(\.id) == ["tt10", "tt9"] && nowMs() - app.rowsRead < 60_000)
            // Nothing answers: nothing goes, and the next opening asks again.
            let before = app.home, old = hoursAgo
            cloud.withLock { $0.row = ["tt11"]; $0.fails = "/catalog/" }
            app.rowsRead = old
            try await read(app)
            #expect(app.home == before && app.rowsRead == old)
            cloud.withLock { $0.fails = nil }
            try await read(app)
            #expect(rows(app) == [["tt11"], ["tt8"]])
        }

        /// A pinned row that doesn't answer stays; one taken off meanwhile goes.
        @Test func aPinnedRowStaysAsLongAsItIsPinned() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            let one = AddonCatalogue(key: "here-movie-pin", addonId: "here", addon: "Here", logo: nil, base: web.origin, type: "movie", catalogId: "pin", name: "Mine", genres: [], genreExtra: "genre", required: [])
            var pins = PinnedCatalogues(app.store)
            pins.pin(one, to: [.home]); pins.save(app.store)
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(app.home.rows.contains { $0.title == "Mine" && $0.items.map(\.id) == ["tt8"] })
            cloud.withLock { $0.fails = "/catalog/movie/pin" }
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(app.home.rows.contains { $0.title == "Mine" } && nowMs() - app.rowsRead < 60_000)
            pins.pin(one, to: []); pins.save(app.store)
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(!app.home.rows.contains { $0.title == "Mine" })
        }

        /// Read while a page was gone down: they come once it is at its top, with what was left part-way by then.
        @Test func theyWaitForTheHand() async throws {
            cloud.withLock { $0.films = ["tt1": 1_000_000] }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(house.me.syncId, authKey: "k", user: [:]))
            let app = try await house.app(web, on: house.me)
            app.keepsStill = { $0 ? .inPlace : .free }
            cloud.withLock { $0.row = ["tt10"] }
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(rows(app) == [["tt9"], ["tt8"]] && app.owesRows)
            cloud.withLock { $0.films["tt2"] = 2_000_000 }
            await app.homeTurn(beside: true)
            #expect(rows(app) == [["tt9"], ["tt8"]] && app.home.continueWatching.map(\.id) == ["tt2", "tt1"])
            app.keepsStill = nil
            app.settleHome()
            try await house.until { !app.owesRows }
            #expect(rows(app) == [["tt10"], ["tt8"]] && app.home.continueWatching.map(\.id) == ["tt2", "tt1"])
        }

        @Test func anEpisodeOutSinceIsThere() async throws {
            func out(_ e: Int, _ days: Int) -> JSON { ["id": .string("tt7:1:\(e)"), "season": 1, "episode": JSON(e), "title": "E", "released": .string(isoOf(nowMs() - days * 86_400_000))] }
            cloud.withLock { $0.films = ["tt7": 95_000_000_000]; $0.videos = [out(1, 500)] }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(house.me.syncId, authKey: "k", user: [:]))
            #expect(await VaultProfileSettings(vault: set.vault).write(house.me.syncId, ["homeNewEpisodes": true]))
            let app = try await house.app(web, on: house.me)
            #expect(app.newEpisodes.isEmpty && app.keptShows["tt7"] != nil)
            cloud.withLock { $0.videos.append(out(2, 1)) }
            // Its page is kept for six hours otherwise.
            await app.findNewEpisodes(house.me)
            #expect(app.newEpisodes.isEmpty)
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(app.newEpisodes.map(\.videoId) == ["tt7:1:2"])
            // The addon is silent: what is known of the show stays.
            cloud.withLock { $0.fails = "/meta/" }
            app.rowsRead = hoursAgo
            try await read(app)
            #expect(app.newEpisodes.map(\.videoId) == ["tt7:1:2"])
        }

        @Test func aRowIsPutBackWhereItStood() {
            func row(_ id: String, _ n: Int = 0) -> ShelfRow { ShelfRow(id: id, title: "\(n)", addon: nil, type: "movie", items: []) }
            let had = ["a", "b", "c", "d"].map { row($0) }
            #expect(AppModel.filled([row("b", 1), row("d", 1)], had).map { $0.id + $0.title } == ["a0", "b1", "c0", "d1"])
            #expect(AppModel.filled([], had) == had && AppModel.filled([row("x")], []).count == 1)
        }

        /// The Mac comes to the front while Home is still on its way ("/catalog/"), or while what follows it goes on ("/meta/series/").
        @Test(arguments: ["/catalog/", "/meta/series/"], [true, false]) func comingToTheFrontReadsTheLibraryBesideALoad(_ part: String, _ waits: Bool) async throws {
            cloud.withLock { $0.films = ["tt1": 1_000_000, "tt7": 2_000_000]; $0.holds = part }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(house.me.syncId, authKey: "k", user: [:]))
            #expect(await VaultProfileSettings(vault: set.vault).write(house.me.syncId, ["homeNewEpisodes": true]))
            let app = try await house.enters(web, house.me)
            try await house.until { cloud.withLock { $0.waiting } > 0 }
            #expect(app.homeLoading && app.homeStands == (part != "/catalog/"))
            let before = cloud.withLock { $0.films["tt2"] = 3_000_000; return $0.libraries }
            let back = Task { await app.cameBack() }
            if part == "/catalog/" {
                try await Task.sleep(for: .milliseconds(200))
                #expect(cloud.withLock { $0.libraries } == before)
                // Left again while it waits: nothing is read, and it doesn't go on waiting.
                if !waits { back.cancel(); await back.value }
                cloud.withLock { $0.holds = nil }
            }
            await back.value
            if waits || part != "/catalog/" { #expect(app.home.continueWatching.map(\.id) == ["tt2", "tt7", "tt1"]) } else { #expect(cloud.withLock { $0.libraries } == before) }
            cloud.withLock { $0.holds = nil }
            try await house.until { !app.homeLoading }
        }
    }
}
