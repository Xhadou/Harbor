import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// Somebody else comes in while the account still has to answer: nothing of the last one is theirs. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct TwoPeopleTests {
        private let house = Household()
        private var cloud: Locked<Household.Cloud> { house.cloud }

        enum Next: CaseIterable { case withoutLogin, ownLogin, onTheOwners }

        @Test(arguments: Next.allCases) func nothingOfTheFirstReachesTheNext(_ next: Next) async throws {
            let me = house.me, p = next == .onTheOwners ? house.guest : house.other
            cloud.withLock { $0.logins = ["k": ["tt1": 1_000_000, "tt2": 2_000_000], "k2": ["tt6": 3_000_000]] }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            if next == .ownLogin { #expect(try await set.vault.writeStremio(p.syncId, authKey: "k2", user: [:])) }
            // Seen by the next one long before the first began it: his library would take that mark off.
            _ = await set.vault.keep(p.syncId, [.marks(id: "tt1", episodes: [], on: true, t: 1_600_000_000_000)])
            let app = try await house.app(web, on: me)
            #expect(app.libraryIsOurs && app.home.continueWatching.map(\.id) == ["tt2", "tt1"])

            // Something is held back under his finger.
            app.keepsStill = { _ in .all }
            cloud.withLock { $0.films["tt3"] = 5_000_000 }
            await app.readLibraryAgain(beside: true)
            #expect(app.owesHome && app.library.count == 3)
            app.keepsStill = nil

            cloud.withLock { $0.held = true }
            app.enter(p)
            #expect(!app.owesHome && app.library.isEmpty && app.watchedFilms.isEmpty && app.addons.isEmpty && app.center.connections.isEmpty && app.center.keys.isEmpty)
            let states = cloud.withLock { $0.states }
            try await house.until { app.phase == .main && cloud.withLock { $0.states } > states }
            // Her own login by now, where she has one.
            #expect(app.activeKey == [.withoutLogin: nil, .ownLogin: "k2", .onTheOwners: "k"][next]! && app.hasStremioLogin == (next == .ownLogin))
            let read = cloud.withLock { $0.libraries }
            app.settleHome()
            await app.homeTurn(beside: true)
            await app.readLibraryAgain(beside: true)
            await app.showWatched(p)
            await app.readMarks(p)
            await app.watching.read()
            app.refreshContinue()
            try await Task.sleep(for: .milliseconds(100))
            #expect(app.library.isEmpty && app.home.continueWatching.isEmpty && app.watching.places == KeptPlaces() && cloud.withLock { $0.libraries } == read)
            #expect(await app.vault.waiting(p.syncId) == 0)
            // Watched before the account answered: into her own account, or her own record.
            app.keepPlace(PlaceNow(id: "tt5", type: "movie", name: "tt5", poster: nil, videoId: "tt5", offsetMs: 1_200_000, durationMs: 6_000_000, t: nowMs()), videos: nil, resting: true)

            cloud.withLock { $0.held = false }
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            await app.progressSaved()
            await app.readLibraryAgain()
            let again = app.home.continueWatching.map(\.id).sorted()
            #expect(again == (next == .ownLogin ? ["tt5", "tt6"] : ["tt5"]))
            #expect(HomeContent.cached(p.syncId).map { $0.continueWatching.allSatisfy { ["tt5", "tt6"].contains($0.id) } } ?? true)
            #expect(app.watching.left(["tt1"], nil) == nil && app.watching.left(["tt2"], nil) == nil && app.watching.left(["tt5"], nil)?.ms == 1_200_000)
            #expect(cloud.withLock { $0.puts } == (next == .ownLogin ? ["k2"] : []))
            #expect(app.watchedFilms.contains("tt1"))
            await set.vault.ingest(try await set.account.state())
            #expect(await set.vault.watchedMarks(p.syncId).movies == ["tt1"])

            // And the other way round.
            app.enter(me)
            #expect(app.library.isEmpty)
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            #expect(app.library.map(\.id).sorted() == ["tt1", "tt2", "tt3"] && app.watching.left(["tt5"], nil) == nil && !app.watchedFilms.contains("tt1"))
        }

        /// In again without a connection: what was read of the same person's stays.
        @Test func whoComesInAgainHasWhatWasRead() async throws {
            cloud.withLock { $0.films = ["tt1": 1_000_000] }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(house.me.syncId, authKey: "k", user: [:]))
            let app = try await house.app(web, on: house.me)
            cloud.withLock { $0.down = true }
            app.enter(house.me)
            #expect(app.library.map(\.id) == ["tt1"] && app.activeKey == "k")
            try await house.until { app.homeLoading }
            try await house.until { !app.homeLoading }
            #expect(app.library.map(\.id) == ["tt1"] && app.home.continueWatching.map(\.id) == ["tt1"])
        }
    }
}

extension Households {
    /// The TV renewed a sign-in while this device slept, which ended the token kept here.
    @MainActor
    @Suite(.timeLimit(.minutes(2)))
    struct SpentTokenTests {
        @Test func theAccountIsReadBeforeATrackerIsAsked() async throws {
            let house = Household(), me = house.me, asked = Locked((down: true, renewals: 0, told: [String]()))
            house.cloud.withLock {
                $0.also = { r in
                    guard r.path.contains("trakt.tv/") else { return nil }
                    return asked.withLock { a in
                        if a.down { return .text("{}", status: 503) }
                        if r.path.contains("/oauth/token") { a.renewals += 1; return .text("{}", status: 400) }
                        guard r.path.contains("/scrobble/") else { return .text("[]") }
                        a.told.append(r.headers["authorization"] ?? "")
                        return .text("{}", status: r.headers["authorization"] == "Bearer new" ? 201 : 401)
                    }
                }
            }
            let web = try await house.serve(), set = try await house.tv(web), app = try await house.app(web, on: me)
            func session(_ access: String) -> TrackerSession { TrackerSession(access: access, refresh: "r-\(access)", expiresAt: nowMs() + 30 * 86_400_000, username: "sam") }
            await app.trackers.save(me.syncId, .trakt, session("old"))
            #expect(await app.trackers.scrobble(me.syncId, .trakt, action: "stop", target: ScrobbleTarget(imdb: "tt1", tmdb: nil, movie: true), progress: 95) == .failed)
            #expect(await app.trackers.anyWaiting(me.syncId))
            await set.vault.ingest(try await set.account.state())
            #expect(try await set.vault.writeSignins(me.syncId, mine: [Tracker.trakt.key: SigninEntry(t: nowMs() + 1000, v: MacSession.encode(.trakt, session("new"), malApp: ""))], choices: [:]))
            asked.withLock { $0.down = false }
            app.watching.unlocked()
            try await house.until { !asked.withLock { $0.told.isEmpty } }
            let (told, renewals) = asked.withLock { ($0.told, $0.renewals) }
            #expect(told == ["Bearer new"] && renewals == 0)
            try await house.until { !app.watching.pushing }
            #expect(await !app.trackers.anyWaiting(me.syncId))
        }

        /// Refused before the film began, or while it played: its end goes out once the TV's token is here, without anything being opened anew.
        @Test(arguments: [true, false]) func aFilmSeenAfterTheRefusalGoesOutWithTheNextToken(_ before: Bool) async throws {
            let house = Household(), me = house.me, told = Locked<[String]>([])
            house.cloud.withLock {
                $0.also = { r in
                    guard r.path.contains("trakt.tv/") else { return nil }
                    if r.path.contains("/oauth/token") { return .text("{}", status: 400) }
                    let good = r.headers["authorization"] == "Bearer new"
                    if good, r.path.contains("/scrobble/") { told.withLock { $0.append(String(r.path.split(separator: "/").last!)) } }
                    return .text(r.path.contains("/scrobble/") ? "{}" : "[]", status: good ? r.path.contains("/scrobble/") ? 201 : 200 : 401)
                }
            }
            let web = try await house.serve(), set = try await house.tv(web), app = try await house.app(web, on: me)
            func session(_ access: String) -> TrackerSession { TrackerSession(access: access, refresh: "r-\(access)", expiresAt: nowMs() + 30 * 86_400_000, username: "sam") }
            await app.trackers.save(me.syncId, .trakt, session("old"))
            await app.readConnections()
            try await house.until { !app.watching.pushing }
            if before {
                _ = await app.trackers.scrobble(me.syncId, .trakt, action: "start", target: ScrobbleTarget(imdb: "tt2", tmdb: nil, movie: true), progress: 1)
                await app.readConnections()
                #expect(app.center.connections[.trakt]?.connected == false)
            }
            var film = app.scrobblers(for: PlaybackRequest(atHome: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: "tt1"))
            #expect(film.count == 1)
            for i in film.indices { film[i].playing(1000, 6_000_000); film[i].finished(5_990_000, 6_000_000) }
            await app.telling[.trakt]?.value
            #expect(await app.trackers.isLost(me.syncId, .trakt))
            #expect(told.withLock(\.isEmpty))
            await set.vault.ingest(try await set.account.state())
            #expect(try await set.vault.writeSignins(me.syncId, mine: [Tracker.trakt.key: SigninEntry(t: nowMs() + 1000, v: MacSession.encode(.trakt, session("new"), malApp: ""))], choices: [:]))
            #expect(await app.refreshAccount())
            try await house.until { !told.withLock(\.isEmpty) && !app.watching.pushing }
            #expect(told.withLock { $0 } == ["stop"])
            #expect(await !app.trackers.anyWaiting(me.syncId))
        }
    }
}
