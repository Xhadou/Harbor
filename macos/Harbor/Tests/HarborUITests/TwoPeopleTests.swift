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

        enum Press: CaseIterable { case film, show, removed, dropped }

        /// The answer to a press comes after the next one is in: it goes to the accounts of whoever pressed, and nothing here is moved by it.
        @Test(arguments: Press.allCases, Next.allCases) func aPressIsWhoeversItWas(_ press: Press, _ next: Next) async throws {
            let me = house.me, p = next == .onTheOwners ? house.guest : house.other, heard = Locked((put: [JSON](), trakt: [String]()))
            cloud.withLock {
                $0.logins = ["k": ["tt1": 1_000_000, "tt2": 2_000_000], "k2": ["tt1": 700_000, "tt6": 3_000_000]]
                $0.videos = [1, 2].map { ["id": .string("tt7:1:\($0)"), "season": 1, "episode": JSON($0), "title": "E", "released": "2020-01-01T00:00:00.000Z"] }
                $0.also = { r in
                    if r.path.hasSuffix("/datastorePut") { heard.withLock { $0.put += (try? JSON(parsing: r.body))?["changes"]?.array ?? [] } }
                    guard r.path.contains("trakt.tv/") else { return nil }
                    if r.path.hasSuffix("/sync/history") { heard.withLock { $0.trakt.append(r.headers["authorization"] ?? "") } }
                    return .text("[]")
                }
            }
            let web = try await house.serve(), set = try await house.tv(web)
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            if next == .ownLogin { #expect(try await set.vault.writeStremio(p.syncId, authKey: "k2", user: [:])) }
            // His place in it is on the account too: a mark takes that away first.
            if press == .film || press == .removed { await house.watch("tt1", 1_000_000, me, set) }
            let app = try await house.app(web, on: me)
            for (who, token) in [(me, "his"), (p, "hers")] { await app.trackers.save(who.syncId, .trakt, TrackerSession(access: token, refresh: "r", expiresAt: nowMs() + 30 * 86_400_000, username: token)) }
            let card = try #require(app.home.continueWatching.first { $0.id == "tt1" })

            cloud.withLock { $0.holds = press == .show ? "/meta/series/" : press == .dropped ? "/datastorePut" : "\(me.syncId):sealed.watching" }
            var dropping: Task<DropLeft?, Never>?
            switch press {
            case .film: app.markFilm(card.title, true)
            case .show: app.markShow(TitleRef(id: "tt7", type: "series", name: "Show"), true)
            case .removed: app.removeFromContinue(card)
            case .dropped: dropping = Task { await app.drop(card.title, TitleStanding(ids: TrackedIds(imdb: "tt1", isMovie: true, isAnime: false))) }
            }
            try await house.until { cloud.withLock { $0.waiting } > 0 }
            app.enter(p)
            try await house.until { app.phase == .main && app.libraryIsOurs && !app.homeLoading }
            let library = app.library, films = app.watchedFilms, home = app.home, places = app.watching.places
            #expect(library.map(\.id).sorted() == (next == .ownLogin ? ["tt1", "tt6"] : next == .onTheOwners ? ["tt1", "tt2"] : []))
            let early = cloud.withLock { $0.puts }
            // Only the answer is held of what goes to Stremio at once.
            #expect(early == (press == .dropped ? ["k"] : []))

            cloud.withLock { $0.holds = nil }
            try await house.until { !cloud.withLock { $0.puts.isEmpty } }
            if press == .film || press == .show { try await house.until { !heard.withLock { $0.trakt.isEmpty } } }
            _ = await dropping?.value
            await app.progressSaved()
            try await Task.sleep(for: .milliseconds(100))
            let (put, trakt) = heard.withLock { ($0.put, $0.trakt) }
            let puts = cloud.withLock { $0.puts }
            #expect(puts == ["k"] && put.map { $0["_id"]?.string } == [press == .show ? "tt7" : "tt1"], "\(puts) \(put.map(\.serialized))")
            let state = try #require(put.first?["state"])
            switch press {
            case .film: #expect(state["timesWatched"]?.looseInt == 1 && state["timeOffset"]?.looseInt == 0)
            case .show: #expect(state["watched"]?.string?.isEmpty == false)
            case .removed, .dropped: #expect(state["timeOffset"]?.looseInt == 0)
            }
            #expect(trakt == (press == .film || press == .show ? ["Bearer his"] : []))

            #expect(app.library == library && app.watchedFilms == films && app.home == home && app.watching.places == places && app.saying == nil)
            // Kept beside the rest, a moment later.
            func kept() -> Bool { HomeContent.cached(p.syncId)?.continueWatching.map(\.id) == home.continueWatching.map(\.id) }
            for _ in 0..<500 where !kept() { try await Task.sleep(for: .milliseconds(10)) }
            #expect(kept())
            let marks = await app.vault.watchedMarks(p.syncId), waits = await app.vault.waiting(p.syncId)
            #expect(waits == 0 && marks.movies.isEmpty && marks.episodes.isEmpty && app.watching.waiting.all.isEmpty)

            // Back in, he finds it as he left it.
            app.enter(me)
            #expect(press == .show || app.watching.left(["tt1"], nil) == nil)
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            #expect(app.watching.left(["tt1"], nil) == nil || press == .show)
            #expect(app.home.continueWatching.contains { $0.id == "tt1" } == (press == .show))
        }

        /// Without Stremio the marks are in the vault: his, and none in hers.
        @Test func aMarkGoesIntoTheVaultOfWhoeverMadeIt() async throws {
            cloud.withLock { $0.logins = ["k": ["tt6": 3_000_000]] }
            let web = try await house.serve(), set = try await house.tv(web), first = house.other, next = house.me
            #expect(try await set.vault.writeStremio(next.syncId, authKey: "k", user: [:]))
            let app = try await house.app(web, on: first)
            cloud.withLock { $0.holds = "/sync/v1/push" }
            app.markFilm(TitleRef(id: "tt1", type: "movie", name: "Film"), true)
            try await house.until { cloud.withLock { $0.waiting } > 0 }
            app.enter(next)
            try await house.until { app.libraryIsOurs && !app.homeLoading }
            let home = app.home
            cloud.withLock { $0.holds = nil }
            await app.vault.sendAllWaiting()
            try await Task.sleep(for: .milliseconds(200))
            #expect(cloud.withLock { $0.puts.isEmpty } && !app.watchedFilms.contains("tt1") && app.home == home && app.library.map(\.id) == ["tt6"])
            await set.vault.ingest(try await set.account.state())
            let his = await set.vault.watchedMarks(first.syncId), hers = await set.vault.watchedMarks(next.syncId)
            #expect(his.movies == ["tt1"] && hers.movies.isEmpty)
        }

        /// Stremio doesn't answer: what stood on "Saved" stands.
        @Test func savedStaysWhileStremioIsAway() async throws {
            cloud.withLock { $0.films = ["tt1": 1_000_000] }
            let web = try await house.serve(), set = try await house.tv(web), me = house.me
            #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
            _ = try await house.app(web, on: me)
            try await house.until { HomeContent.cached(me.syncId)?.saved.map(\.id) == ["tt1"] }
            cloud.withLock { $0.fails = "/datastore" }
            let app = try await house.app(web, on: me)
            #expect(app.libraryUnread && app.library.isEmpty && app.home.saved.map(\.id) == ["tt1"])
            await app.showWatched(me)
            #expect(app.home.saved.map(\.id) == ["tt1"])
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
