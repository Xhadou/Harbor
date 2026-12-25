import Foundation
@testable import HarborKit
@testable import HarborPhone
import Testing
import UIKit

/// Time that goes on when it is told to.
@MainActor
private final class Hours {
    private(set) var now = ContinuousClock.now
    private var waits: [UUID: (until: ContinuousClock.Instant, goes: CheckedContinuation<Void, any Error>)] = [:]

    func sleep(_ d: Duration) async throws {
        let id = UUID(), until = now + d
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { c.resume(throwing: CancellationError()) } else { waits[id] = (until, c) }
            }
        } onCancel: { Task { @MainActor in self.gone(id) } }
    }

    private func gone(_ id: UUID) { waits.removeValue(forKey: id)?.goes.resume(throwing: CancellationError()) }

    func pass(_ d: Duration) async {
        await quiet()
        let end = now + d
        while let next = waits.min(by: { $0.value.until < $1.value.until }), next.value.until <= end {
            now = next.value.until
            waits[next.key] = nil
            next.value.goes.resume()
            await quiet()
        }
        now = end
        await quiet()
    }

    /// Whatever is under way comes to its next wait.
    private func quiet() async { for _ in 0..<60 { await Task.yield() } }
}

/// A film runs, as Play leaves it.
@MainActor
private func plays(_ app: AppModel) {
    let film = AddonStream(json: .object(["name": .string("Film 1080p"), "url": .string("https://example.com/film.mkv")]))
    app.play(ScoredStream(parsed: StreamParser.parse(film), score: 0, reasons: [], tier: .rough), for: SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"), meta: nil, others: [])
    #expect(app.playback != nil)
}

@MainActor
struct ReturningTests {
    private final class Told { var opened = 0, read = 0, turns = 0, may = true, reads: () -> Void = {} }
    private let hours = Hours(), told = Told()

    private func returning(front: Bool = true) -> Returning {
        let hours = hours, told = told
        return Returning(front: front, rule: ComingBack(sleep: { try await hours.sleep($0) }), now: { hours.now },
                         .init(may: { told.may }, opened: { told.opened += 1 }, read: { told.read += 1; told.reads() }, turn: { told.turns += 1 }))
    }

    @Test func oncePerOpening() async {
        let r = returning()
        await hours.pass(.seconds(60))
        #expect(told.read == 0)
        r.leaves(); r.leaves()
        await hours.pass(.seconds(3600))
        #expect(told.read == 0 && told.opened == 0)
        // However many notices there are of it.
        r.opens(); r.opens()
        #expect(told.opened == 1)
        await hours.pass(.milliseconds(500))
        #expect(told.read == 0)
        r.opens()
        await hours.pass(.seconds(600))
        #expect(told.read == 1 && told.opened == 1)
        r.leaves()
        await hours.pass(.seconds(5))
        r.opens()
        await hours.pass(.seconds(1))
        #expect(told.read == 2 && told.opened == 2)
    }

    @Test func notAfterTwoSecondsAway() async {
        let r = returning()
        for _ in 0..<3 {
            r.leaves()
            await hours.pass(.seconds(2))
            r.opens()
            await hours.pass(.seconds(10))
        }
        #expect(told.read == 0 && told.opened == 0)
    }

    /// Opened, and left before the page was up: nothing was read, so the next look at it is still the opening.
    @Test func whatWasNotReadIsReadTheNextTime() async {
        let r = returning()
        r.leaves()
        await hours.pass(.seconds(60))
        r.opens()
        await hours.pass(.milliseconds(300))
        r.leaves()
        await hours.pass(.seconds(2))
        #expect(told.read == 0)
        r.opens()
        await hours.pass(.seconds(1))
        #expect(told.read == 1 && told.opened == 1)
    }

    @Test func aFilmIsWatchedToItsEndFirst() async {
        let r = returning()
        told.may = false
        r.leaves()
        await hours.pass(.seconds(60))
        r.opens()
        await hours.pass(.seconds(600))
        #expect(told.read == 0)
        told.may = true
        r.resumes()
        await hours.pass(.seconds(1))
        #expect(told.read == 1)
        r.resumes()
        await hours.pass(.seconds(1))
        #expect(told.read == 1)
        // One begun while it was read: the rest is read after it.
        r.leaves()
        await hours.pass(.seconds(60))
        told.reads = { [told] in told.may = false }
        r.opens()
        await hours.pass(.seconds(1))
        told.reads = {}; told.may = true
        r.resumes()
        await hours.pass(.seconds(1))
        r.resumes()
        await hours.pass(.seconds(1))
        #expect(told.read == 3)
    }

    /// iOS made the app for a download, hours before anybody opened it.
    @Test func startedInTheBackgroundItIsOpenedTheFirstTime() async {
        let r = returning(front: false)
        await hours.pass(.seconds(3600))
        r.opens()
        await hours.pass(.seconds(1))
        #expect(told.read == 1)
    }

    @Test func aConnectionThatComesBackIsAnOpeningOnlyInFront() async {
        let r = returning()
        r.online()
        await hours.pass(.seconds(1))
        #expect(told.read == 1 && told.opened == 0)
        r.leaves()
        r.online()
        await hours.pass(.seconds(2))
        #expect(told.read == 1)
        r.opens()
        await hours.pass(.seconds(1))
        #expect(told.read == 2)
    }

    @Test func everyHalfMinuteOnlyWhileHomeIsSeen() async {
        let r = returning()
        await hours.pass(.seconds(120))
        #expect(told.turns == 0)
        r.home(shows: true); r.home(shows: true)
        await hours.pass(.seconds(95))
        #expect(told.turns == 3)
        r.home(shows: false)
        await hours.pass(.seconds(120))
        #expect(told.turns == 3)
        r.home(shows: true)
        r.leaves()
        await hours.pass(.seconds(120))
        #expect(told.turns == 3)
        r.opens()
        await hours.pass(.seconds(31))
        #expect(told.turns == 4)
    }

    /// Another tab, a page over it, Settings, sparing battery or data, a film: Home isn't what is seen.
    @Test func whatHomeInSightIs() async throws {
        let app = AppModel(), way = Way(door: SettingsWay(), forgets: {})
        app.go(.main)
        while app.phase != .main { try await Task.sleep(for: .milliseconds(5)) }
        func shows(sparing: Bool = false) -> Bool { Returns.homeShows(app, way, sparing: sparing) }
        #expect(shows() && !shows(sparing: true))
        way.tab = .library
        #expect(!shows())
        way.tab = .home
        way.steps[.home] = [Step(what: .place(.movies))]
        #expect(!shows())
        way.steps[.home] = []
        way.settings = .init()
        #expect(!shows())
        way.settings = nil
        #expect(shows())
        plays(app)
        #expect(!shows())
        app.closePlayer()
        #expect(shows())
        app.go(.who)
        while app.phase == .main { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!shows())
    }
}

@MainActor
struct HandTests {
    private func item(_ id: String, _ ms: Int = 60_000) -> ContinueItem { ContinueItem(title: TitleRef(id: id, type: "movie", name: id), videoId: id, offsetMs: ms, durationMs: 600_000) }

    @Test func whatIsUnderTheHandStays() async throws {
        let hand = Hand(pause: .milliseconds(20)), row = UUID(), page = UUID(), card = UUID()
        var rested = 0
        hand.rests = { rested += 1 }
        #expect(hand.stillness(row: true) == .free)
        hand.set(.down, true, by: page)
        #expect(hand.stillness(row: false) == .free && hand.stillness(row: true) == .inPlace)
        hand.set(.along, true, by: row)
        #expect(hand.stillness(row: false) == .inPlace)
        hand.set(.pressed, true, by: card)
        #expect(hand.stillness(row: false) == .all)
        // The card went while it was pressed, the row with the page.
        hand.gone(card)
        #expect(hand.stillness(row: false) == .inPlace && rested == 0)
        hand.gone(row); hand.set(.down, false, by: page)
        #expect(hand.stillness(row: true) == .free)
        while rested == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(rested == 1)
    }

    @Test func cardsKeepTheirPlacesAndSayWhatIsNew() {
        #expect(ContinueItem.inPlace([item("a"), item("b"), item("c")], [item("new"), item("c", 9), item("a")]).map { "\($0.id)\($0.offsetMs)" } == ["a60000", "b60000", "c9"])
        #expect(ContinueItem.inPlace([], [item("a")]).isEmpty)
    }
}

/// Harbor on the phone and on the TV, with one account between them and Stremio beside it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct OpenedAgainTests {
    private struct Cloud { var docs: [String: (rev: Int, value: JSON)] = [:], states = 0, libraries = 0, films: [String: Int] = [:], held = false, down = false
        /// Requests with this in their path wait, and how many do.
        var holds: String?, waiting = 0
    }
    private let cloud = Locked(Cloud()), key = Data(repeating: 7, count: 32).base64EncodedString()
    private let me = Profile(syncId: "m_\(UUID().uuidString)", name: "Sam", color: "#888888", isPrimary: true, kid: false)
    private let other = Profile(syncId: "o_\(UUID().uuidString)", name: "Lea", color: "#888888", isPrimary: false, kid: false)
    private let child = Profile(syncId: "c_\(UUID().uuidString)", name: "Mia", color: "#888888", isPrimary: false, kid: true)

    private func serve() async throws -> Loopback {
        let cloud = cloud, roster = try JSON(parsing: encodeRoster([me, other, child]))
        cloud.withLock { $0.docs["account:profiles"] = (1, roster) }
        return try await Loopback { r in
            if cloud.withLock({ $0.down }) { return .text("{}", status: 503) }
            let body = (try? JSON(parsing: r.body))?.object ?? [:]
            if let part = cloud.withLock({ $0.holds }), r.path.contains(part) {
                cloud.withLock { $0.waiting += 1 }
                while cloud.withLock({ $0.holds != nil }) { usleep(5_000) }
            }
            func film(_ id: String, _ ms: Int) -> JSON {
                let t = JSON.string(isoOf(1_700_000_000_000 + ms))
                return ["_id": .string(id), "name": .string(id), "type": .string(id.hasPrefix("tt7") ? "series" : "movie"), "removed": false, "temp": false, "_ctime": t, "_mtime": t,
                        "state": ["lastWatched": t, "timeOffset": JSON(ms), "duration": 6_000_000, "timesWatched": 0, "flaggedWatched": 0, "video_id": .string(id)]]
            }
            if r.path.hasSuffix("/sync/v1/state") {
                let docs = cloud.withLock { c in c.states += 1; return c.docs }
                while cloud.withLock({ $0.held }) { usleep(5_000) }
                return .text(JSON.object(["rev": 1, "docs": .array(docs.map { ["key": .string($0.key), "rev": JSON($0.value.rev), "value": $0.value.value] })]).serialized)
            }
            if r.path.hasSuffix("/sync/v1/push") {
                let results = (body["writes"]?.array ?? []).map { w in
                    cloud.withLock { c -> JSON in
                        let key = w["key"]!.string!, had = c.docs[key]
                        if (had?.rev ?? 0) != w["baseRev"]?.looseInt ?? 0 { return ["key": .string(key), "ok": false, "current": ["key": .string(key), "rev": JSON(had?.rev ?? 0), "value": had?.value ?? .null]] }
                        c.docs[key] = ((had?.rev ?? 0) + 1, w["value"] ?? .null)
                        return ["key": .string(key), "ok": true, "rev": JSON((had?.rev ?? 0) + 1)]
                    }
                }
                return .text(JSON.object(["results": .array(results)]).serialized)
            }
            if r.path.hasSuffix("/datastoreMeta") { return cloud.withLock { c in c.libraries += 1; return .text(JSON.object(["result": .array(c.films.map { [.string($0.key), JSON($0.value)] })]).serialized) } }
            if r.path.hasSuffix("/datastoreGet") { return cloud.withLock { c in .text(JSON.object(["result": .array(c.films.map { film($0.key, $0.value) })]).serialized) } }
            // The Stremio account's one addon, here too.
            if r.path.hasSuffix("/addonCollectionGet") {
                let addon: JSON = ["transportUrl": .string("http://\(r.headers["host"] ?? "")/manifest.json"), "manifest": ["id": "here", "name": "Here", "version": "1.0.0", "types": ["movie", "series"], "resources": ["catalog", "meta"], "catalogs": [["type": "movie", "id": "top", "name": "Top"]]]]
                return .text(JSON.object(["result": ["addons": [addon]]]).serialized)
            }
            if r.path.contains("/catalog/movie/top") { return .text(#"{"metas":[{"id":"tt9","type":"movie","name":"x"}]}"#) }
            return .text("{}", status: 404)
        }
    }

    private func signIn(_ store: Store, _ secrets: Store) {
        store.set("sam", for: "harborUser"); store.set("acct-1", for: "harborUserId"); store.set(encodeRoster([me, other, child]), for: "roster")
        for (k, v) in ["harborToken": "t", "harborRefresh": "r", "vaultKey.acct-1": key] { secrets.set(v, for: k) }
    }

    private func phone(_ web: Loopback, on p: Profile) async throws -> AppModel {
        let app = try await enters(web, p)
        try await until { app.phase == .main && app.browse != nil && app.libraryOf != nil && !app.homeLoading }
        return app
    }

    private func enters(_ web: Loopback, _ p: Profile) async throws -> AppModel {
        let store = DefaultsStore(try #require(UserDefaults(suiteName: "opened-\(UUID().uuidString)"))), secrets = MemoryStore()
        signIn(store, secrets)
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": web.origin, "HARBOR_DEV_OUTSIDE": web.origin, "HARBOR_DEV_LANGUAGE": "en"], store: store, secrets: secrets)
        try await until { app.accountRead > 0 }
        app.enter(p)
        return app
    }

    private struct TV { let account: HarborAccount, vault: Vault }
    private func tv(_ web: Loopback) async throws -> TV {
        let store = MemoryStore(), secrets = MemoryStore()
        signIn(store, secrets)
        let account = HarborAccount(store: store, secrets: secrets, api: web.origin), vault = Vault(store: store, secrets: secrets, harbor: account)
        await vault.ingest(try await account.state())
        return TV(account: account, vault: vault)
    }

    private func until(_ done: () -> Bool) async throws { while !done() { try await Task.sleep(for: .milliseconds(10)) } }

    private func watch(_ id: String, _ ms: Int, _ p: Profile, _ tv: TV) async {
        let t = nowMs()
        #expect(await tv.vault.keep(p.syncId, VaultEdit.of(OwnProgress.make(id: id, type: "movie", name: id, poster: nil, videoId: id, offsetMs: ms, durationMs: 6_000_000, point: nil, now: t), now: t)))
        await tv.vault.sendAllWaiting()
    }

    /// Without a Stremio login, a child's, and one that has its own library on the owner's login.
    @Test func whatWasWatchedOnTheTVIsThere() async throws {
        let web = try await serve(), set = try await tv(web)
        // Without settings of its own a child has the owner's: each gets another value here.
        for (p, step) in [(me, 45), (child, 60)] {
            let app = try await phone(web, on: p)
            #expect(app.home.continueWatching.isEmpty && app.watchedFilms.isEmpty)
            await watch("tt100", 1_200_000, p, set)
            _ = await set.vault.keep(p.syncId, [.marks(id: "tt200", episodes: [], on: true, t: nowMs())])
            #expect(await VaultProfileSettings(vault: set.vault).write(p.syncId, ["seekForwardStepSec": JSON(step)]))
            #expect(app.setting("seekForwardStepSec")?.looseInt != step)
            let states = cloud.withLock { $0.states }
            await app.openedAgain()
            try await until { !app.homeLoading && !app.watchedFilms.isEmpty && (p.kid || !app.home.continueWatching.isEmpty) }
            #expect(cloud.withLock { $0.states } == states + 1)
            // A child has only what is known to be for its age, and nothing says so here.
            if !p.kid { #expect(app.home.continueWatching.map(\.id) == ["tt100"] && app.home.continueWatching.first?.offsetMs == 1_200_000) }
            #expect(app.watchedFilms == ["tt200"] && app.setting("seekForwardStepSec")?.looseInt == step)
        }
    }

    @Test func aStremioLibraryIsReadAgainAndAHeldRowStays() async throws {
        cloud.withLock { $0.films = ["tt1": 1_000_000, "tt2": 2_000_000, "tt3": 3_000_000] }
        let web = try await serve(), set = try await tv(web)
        #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
        let app = try await phone(web, on: me)
        #expect(app.activeKey == "k" && app.home.continueWatching.map(\.id) == ["tt3", "tt2", "tt1"])
        app.home.rows = [ShelfRow(id: "r", title: "r", addon: nil, type: "movie", items: [TitleRef(id: "tt9", type: "movie", name: "x")], key: "r")]
        // Nothing changed: nothing is drawn anew.
        let before = app.home
        await app.openedAgain()
        #expect(app.home == before)
        var still = Stillness.all
        app.keepsStill = { _ in still }
        cloud.withLock { $0.films = ["tt1": 4_500_000, "tt2": 2_000_000, "tt4": 4_000_000] }
        await app.openedAgain()
        #expect(app.home == before && app.owesHome && app.library.count == 3)
        still = .inPlace
        app.settleHome()
        try await until { app.home != before }
        #expect(app.home.continueWatching.map(\.id) == ["tt3", "tt2", "tt1"] && app.home.continueWatching.last?.offsetMs == 4_500_000 && app.owesHome)
        still = .free
        app.settleHome()
        try await until { !app.owesHome }
        #expect(app.home.continueWatching.map(\.id) == ["tt1", "tt4", "tt2"] && app.home.rows.count == 1)
    }

    /// Left soon after a start: Home was still on its way ("/catalog/"), or stood while what follows it went on ("/meta/series/").
    @Test(arguments: ["/catalog/", "/meta/series/"]) func leftRightAfterAStartItIsReadToo(_ part: String) async throws {
        cloud.withLock { $0.films = ["tt1": 1_000_000, "tt7": 2_000_000]; $0.holds = part }
        let web = try await serve(), set = try await tv(web)
        #expect(try await set.vault.writeStremio(me.syncId, authKey: "k", user: [:]))
        #expect(await VaultProfileSettings(vault: set.vault).write(me.syncId, ["homeNewEpisodes": true]))
        let app = try await enters(web, me)
        try await until { cloud.withLock { $0.waiting } > 0 }
        #expect(app.homeLoading && app.homeStands == (part != "/catalog/"))
        let states = cloud.withLock { $0.films["tt2"] = 3_000_000; return $0.states }
        let opened = Task { await app.openedAgain() }
        if part == "/catalog/" {
            try await until { cloud.withLock { $0.states } > states }
            cloud.withLock { $0.holds = nil }
        }
        await opened.value
        #expect(app.home.continueWatching.map(\.id) == ["tt2", "tt7", "tt1"])
        cloud.withLock { $0.holds = nil }
        try await until { !app.homeLoading }
        #expect(app.home.continueWatching.map(\.id) == ["tt2", "tt7", "tt1"])
    }

    @Test func oneOpeningAsksOnceAndNoneWhileOffline() async throws {
        let web = try await serve(), app = try await phone(web, on: me), hours = Hours()
        let r = Returning(front: true, rule: ComingBack(sleep: { try await hours.sleep($0) }), now: { hours.now }, .of(app))
        let before = cloud.withLock { $0.states }
        r.leaves()
        await hours.pass(.seconds(2))
        r.opens()
        await hours.pass(.seconds(2))
        #expect(cloud.withLock { $0.states } == before)
        r.leaves()
        await hours.pass(.seconds(60))
        r.opens(); r.opens()
        await hours.pass(.seconds(2))
        try await until { cloud.withLock { $0.states } > before }
        try await until { !app.homeLoading }
        #expect(cloud.withLock { $0.states } == before + 1)
        // The service doesn't answer: nothing is said, and nothing goes.
        cloud.withLock { $0.down = true }
        let home = app.home, settings = app.settings
        await app.openedAgain()
        try await until { !app.homeLoading }
        #expect(app.saying == nil && app.home == home && app.settings == settings && app.phase == .main && app.harbor.signedIn)
    }

    @Test func anotherProfileMeanwhileGetsNothingOfTheFirst() async throws {
        let web = try await serve(), set = try await tv(web), app = try await phone(web, on: me)
        await watch("tt100", 1_200_000, me, set)
        _ = await set.vault.keep(me.syncId, [.marks(id: "tt200", episodes: [], on: true, t: nowMs())])
        #expect(await VaultProfileSettings(vault: set.vault).write(other.syncId, ["seekForwardStepSec": 20]))
        #expect(await VaultProfileSettings(vault: set.vault).write(me.syncId, ["seekForwardStepSec": 45]))
        let states = cloud.withLock { $0.states }
        cloud.withLock { $0.held = true }
        let opened = Task { await app.openedAgain() }
        try await until { cloud.withLock { $0.states } > states }
        app.enter(other)
        cloud.withLock { $0.held = false }
        await opened.value
        try await until { app.phase == .main && app.browse != nil && !app.homeLoading && app.libraryOf?.hasPrefix(other.syncId) == true }
        #expect(app.active?.syncId == other.syncId && app.watchedFilms.isEmpty && app.home.continueWatching.isEmpty && app.library.isEmpty)
        #expect(app.setting("seekForwardStepSec") != 45)
    }

    /// "Who's watching" every quarter of an hour: asked as Harbor is opened, and never over a film.
    @Test func whoIsWatchingIsAskedOnceItsTimeIsUp() async throws {
        let web = try await serve(), app = try await phone(web, on: me), deeds = Returning.Deeds.of(app)
        deeds.opened()
        #expect(app.phase == .main)
        WhoPrompt(app.store).keep(interval: "15m")
        deeds.opened()
        #expect(app.phase == .main)
        WhoPrompt(app.store).chose(me.syncId, now: nowMs() - 16 * 60_000)
        plays(app)
        deeds.opened()
        #expect(app.phase == .main && !deeds.may())
        app.closePlayer()
        #expect(deeds.may())
        deeds.opened()
        try await until { app.phase == .who }
    }

    /// A held child's way out is its parent's PIN, however often Harbor is opened over the question.
    @Test func aHeldChildStaysWhereItIs() async throws {
        let web = try await serve(), app = try await phone(web, on: child), deeds = Returning.Deeds.of(app)
        app.pins.set(PinStore.parent(child.syncId), "1234")
        WhoPrompt(app.store).keep(interval: "15m")
        WhoPrompt(app.store).chose(child.syncId, now: nowMs() - 16 * 60_000)
        for _ in 0..<3 { deeds.opened() }
        #expect(app.phase == .main && app.active?.syncId == child.syncId && app.center.asksParent)
    }
}
