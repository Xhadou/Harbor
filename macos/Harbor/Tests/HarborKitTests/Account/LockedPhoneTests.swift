import Foundation
import Security
import Testing
@testable import HarborKit

/// A phone's keychain: locked, it gives nothing and takes nothing.
private final class PhoneItems: KeychainItems {
    private let state: Locked<(locked: Bool, items: [String: Data])>
    /// How often it was tried, and whether something of that is left.
    let trial = Locked((count: 0, left: false))
    init(_ items: [String: String] = [:]) { state = Locked((false, items.mapValues { Data($0.utf8) })) }
    var locked: Bool { get { state.withLock { $0.locked } } set { state.withLock { $0.locked = newValue } } }
    subscript(key: String) -> String? { state.withLock { $0.items[key].map { String(decoding: $0, as: UTF8.self) } } }

    func read(_ service: String, _ key: String) -> (status: OSStatus, data: Data?) {
        state.withLock { s in s.locked ? (errSecInteractionNotAllowed, nil) : s.items[key].map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil) }
    }
    func all(_ service: String) -> (status: OSStatus, items: [String: Data]) { state.withLock { $0.locked ? (errSecInteractionNotAllowed, [:]) : (errSecSuccess, $0.items) } }
    func keys(_ service: String) -> (status: OSStatus, keys: [String]) { state.withLock { $0.locked ? (errSecInteractionNotAllowed, []) : (errSecSuccess, Array($0.items.keys)) } }
    func write(_ service: String, _ key: String, _ data: Data) -> OSStatus {
        state.withLock { s in
            if s.locked { return errSecInteractionNotAllowed }
            if service.hasSuffix(".open") { trial.withLock { $0 = ($0.count + 1, true) } } else { s.items[key] = data }
            return errSecSuccess
        }
    }
    func delete(_ service: String, _ key: String) -> OSStatus {
        state.withLock { s in
            if s.locked { return errSecInteractionNotAllowed }
            if service.hasSuffix(".open") { trial.withLock { $0.left = false } } else { s.items[key] = nil }
            return errSecSuccess
        }
    }

    func store(locks: Bool = true) -> KeychainStore {
        let s = KeychainStore(service: "test.\(UUID().uuidString)", items: self, locks: locks)
        _ = s.learn()
        return s
    }
}

/// Nothing that is good for one trade is traded while what comes back can't be kept.
struct LockedPhoneTests {
    private let store = MemoryStore()

    private func signedIn() -> PhoneItems {
        store.set("acct-1", for: "harborUserId"); store.set("sam", for: "harborUser")
        return PhoneItems(["harborToken": "t1", "harborRefresh": "s1.r1", "vaultKey.acct-1": testVaultKey.base64EncodedString()])
    }

    @Test func theKeychainSaysWhetherItTakesAnything() {
        let items = PhoneItems(["a": "1"]), s = items.store(), mac = items.store(locks: false)
        #expect(s.keeps && mac.keeps && MemoryStore().keeps)
        items.locked = true
        #expect(!s.keeps && mac.keeps)
        items.locked = false
        #expect(s.keeps && s.keys == ["a"])
        #expect(items.trial.withLock { $0.count == 2 && !$0.left })
    }

    @Test func aSessionThatRanOutWaitsForThePhoneToBeOpened() async throws {
        let harbor = FakeHarbor(), items = signedIn(), secrets = items.store()
        let account = HarborAccount(store: store, secrets: secrets, http: harbor.http, api: "https://harbor.test")
        let vault = Vault(store: store, secrets: secrets, harbor: account)
        harbor.expire()
        items.locked = true
        // Watched meanwhile.
        #expect(await vault.keep("me", [.marks(id: "tt9", episodes: [], on: true, t: 1)]))
        for _ in 0..<3 {
            do { _ = try await account.state(); Issue.record("answered") } catch { #expect(isPhoneLocked(error) && mayPassLater(error)) }
        }
        #expect(harbor.renewals == 0 && account.signedIn && !account.ended && harbor.docs.writes.isEmpty)
        #expect(await vault.waiting("me") == 1)
        #expect(await vault.watchedMarks("me").movies == ["tt9"])
        items.locked = false
        await vault.sendAllWaiting()
        #expect(harbor.renewals == 1 && !account.ended && harbor.docs.writes == ["me:sealed.watched"])
        #expect(await vault.waiting("me") == 0)
        #expect(items["harborToken"] == "t2" && items["harborRefresh"] == "s1.r2")
    }

    @Test func aRenewalUnderWayAsThePhoneLocksIsKeptAfterwards() async throws {
        let harbor = FakeHarbor(), items = signedIn(), secrets = items.store()
        let http = StubHTTP { r in
            if r.url.hasSuffix("/token/refresh") { items.locked = true }
            return try await harbor.http.send(r)
        }
        let account = HarborAccount(store: store, secrets: secrets, http: http, api: "https://harbor.test")
        harbor.expire()
        #expect(try await account.state().isEmpty)
        #expect(!account.ended && secrets.string("harborRefresh") == "s1.r2" && items["harborRefresh"] == "s1.r1")
        // It is not asked for a second time over the one that isn't written yet.
        harbor.expire()
        await #expect(throws: HarborError.self) { try await account.state() }
        #expect(harbor.renewals == 1)
        items.locked = false
        secrets.save()
        #expect(items["harborRefresh"] == "s1.r2" && harbor.renewals == 1)
        _ = try await account.state()
        // Locked under way once more.
        items.locked = false
        secrets.save()
        #expect(harbor.renewals == 2 && items["harborRefresh"] == "s1.r3")
    }

    // MARK: Trackers

    private func trackers(_ secrets: Store) -> (Trackers, StubHTTP) {
        let http = StubHTTP { r in
            let path = URL(string: r.url)!.path
            if path.hasSuffix("/token") { return HTTPResponse(200, #"{"access_token":"new","refresh_token":"ref-2","expires_in":604800}"#) }
            guard r.headers["Authorization"] == "Bearer new" else { return HTTPResponse(401, "{}") }
            if r.method == "PATCH" { return HTTPResponse(200, #"{"num_episodes_watched":3}"#) }
            return path.contains("/anime/") ? HTTPResponse(200, #"{"num_episodes":12,"my_list_status":{"status":"watching","num_episodes_watched":2}}"#) : HTTPResponse(201, "{}")
        }
        return (Trackers(store: store, secrets: secrets, version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in }), http)
    }
    private func renewals(_ http: StubHTTP) -> Int { http.sent.filter { URL(string: $0.url)!.path.hasSuffix("/token") }.count }
    private func session(expiresIn ms: Int, access: String = "old") -> TrackerSession { TrackerSession(access: access, refresh: "ref-1", expiresAt: nowMs() + ms, username: "me") }

    @Test(arguments: [Tracker.trakt, .simkl]) func whatWasWatchedReachesATrackerOnceThePhoneIsOpen(_ t: Tracker) async {
        let items = PhoneItems(), (tr, http) = trackers(items.store())
        await tr.save("me", t, session(expiresIn: -1000))
        items.locked = true
        let film = ScrobbleTarget(imdb: "tt0080684", tmdb: nil, movie: true)
        #expect(await tr.scrobble("me", t, action: "stop", target: film, progress: 95) == .failed)
        // Ticked by hand just before.
        await tr.addWatched("me", ScrobbleTarget(imdb: "tt0076759", tmdb: nil, movie: true))
        await tr.sendWaiting("me", t)
        #expect(renewals(http) == 0)
        #expect(await tr.session("me", t)?.access == "old")
        #expect(await tr.live("me", t)?.access == "old")
        #expect(await tr.anyWaiting("me"))
        items.locked = false
        let before = http.sent.count
        await tr.sendWaiting("me", t)
        #expect(renewals(http) == 1)
        #expect(await tr.session("me", t)?.access == "new")
        #expect(await !tr.anyWaiting("me"))
        let told = http.sent[before...].filter { $0.headers["Authorization"] == "Bearer new" }.map(\.bodyText).joined()
        #expect(told.contains("tt0080684") && told.contains("tt0076759"))
        #expect(items["signins.v2"]?.contains("ref-2") == true)
    }

    @Test(arguments: [Tracker.trakt, .simkl, .mal]) func aTokenThatStillHoldsIsUsedWhileThePhoneIsLocked(_ t: Tracker) async throws {
        let items = PhoneItems(), (tr, http) = trackers(items.store())
        await tr.save("me", t, session(expiresIn: 60_000, access: "new"))
        items.locked = true
        #expect(try await tr.ask("me", t, "GET", "/anything") != nil)
        #expect(renewals(http) == 0)
        items.locked = false
        _ = try await tr.ask("me", t, "GET", "/anything")
        #expect(renewals(http) == 1)
    }

    @Test func anEpisodeReachesMyAnimeListOnceThePhoneIsOpen() async {
        let items = PhoneItems(), (tr, http) = trackers(items.store()), store = store
        func keeper() -> AnimeListKeeper { AnimeListKeeper(tr, store: store, sleep: { _ in }) { _, _ in } }
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        let first = keeper(), at = AnimeAt(ids: AnimeEntryIds(mal: 5), episode: 3)
        await first.watching("me", .mal, at.ids, title: "S")
        await first.watched("me", .mal, at, title: "S", countRewatches: true)
        #expect(await !first.sendWaiting("me"))
        #expect(await first.sendWaiting("kid"))
        #expect(renewals(http) == 0 && !http.sent.contains { $0.method == "PATCH" })
        #expect(await tr.session("me", .mal) != nil)
        items.locked = false
        // The app may have been ended meanwhile.
        let next = keeper()
        #expect(await next.sendWaiting("me"))
        #expect(renewals(http) == 1 && http.sent.filter { $0.method == "PATCH" }.map(\.bodyText) == ["num_watched_episodes=3&status=watching"])
        #expect(!store.keys.contains("animeLists.waiting.v1"))
    }

    // MARK: What waited, against what happened meanwhile

    /// MyAnimeList as it stands, and what it was told; `down` leaves it unreachable.
    private func mal(_ status: String, _ seen: Int, _ items: PhoneItems) -> (Trackers, list: Locked<(status: String, seen: Int, down: Bool)>, http: StubHTTP) {
        let list = Locked((status: status, seen: seen, down: false))
        let http = StubHTTP { r in
            let path = URL(string: r.url)!.path, l = list.withLock { $0 }
            if l.down { throw Unreachable() }
            if path.hasSuffix("/token") { return HTTPResponse(200, #"{"access_token":"new","refresh_token":"ref-2","expires_in":604800}"#) }
            guard r.headers["Authorization"] == "Bearer new" else { return HTTPResponse(401, "{}") }
            if r.method == "PATCH" {
                let f = URLComponents(string: "?" + r.bodyText)!.queryItems!
                list.withLock { x in for i in f { if i.name == "status" { x.status = i.value! }; if i.name == "num_watched_episodes" { x.seen = Int(i.value!)! } } }
                return HTTPResponse(200, #"{"num_episodes_watched":\#(list.withLock { $0.seen })}"#)
            }
            return HTTPResponse(200, l.status.isEmpty ? #"{"num_episodes":12}"# : #"{"num_episodes":12,"my_list_status":{"status":"\#(l.status)","num_episodes_watched":\#(l.seen)}}"#)
        }
        return (Trackers(store: store, secrets: items.store(), version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in }), list, http)
    }
    private func keeper(_ tr: Trackers) -> AnimeListKeeper { AnimeListKeeper(tr, store: store, sleep: { _ in }) { _, _ in } }
    private func told(_ http: StubHTTP) -> [String] { http.sent.filter { $0.method == "PATCH" }.map(\.bodyText) }
    private var waits: Bool { store.keys.contains("animeLists.waiting.v1") }
    private let third = AnimeAt(ids: AnimeEntryIds(mal: 5), episode: 3)

    /// Finished, or gone further, on the TV before the phone was opened.
    @Test(arguments: [("completed", 12), ("watching", 7), ("completed", 0)]) func whatWaitedNeverTakesAListBack(_ status: String, _ seen: Int) async {
        let items = PhoneItems(), (tr, list, http) = mal("watching", 2, items)
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        await keeper(tr).watched("me", .mal, third, title: "S", countRewatches: true)
        #expect(waits)
        list.withLock { $0.status = status; $0.seen = seen }
        items.locked = false
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(told(http).isEmpty && !waits && list.withLock { $0.status == status && $0.seen == seen })
    }

    /// The app sleeps in the middle of trying again, for a day perhaps, and goes on when it is opened.
    @Test func norDoesATryThatWentOnAfterTheLock() async {
        let items = PhoneItems(), (tr, list, http) = mal("watching", 2, items)
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        let k = AnimeListKeeper(tr, store: store, sleep: { _ in list.withLock { $0.status = "completed"; $0.seen = 12 }; items.locked = false }) { _, _ in }
        await k.watched("me", .mal, third, title: "S", countRewatches: true)
        #expect(told(http).isEmpty && !waits)
    }

    /// Watched again with the phone in hand it is a rewatch, as ever.
    @Test func aRewatchThatDidNotWaitCounts() async {
        let (tr, _, http) = mal("completed", 12, PhoneItems())
        await tr.save("me", .mal, session(expiresIn: 60_000_000, access: "new"))
        await keeper(tr).watched("me", .mal, third, title: "S", countRewatches: true)
        #expect(told(http) == ["num_watched_episodes=3&status=watching&is_rewatching=true"])
    }

    @Test(arguments: [0, 3]) func whatWaitedForOneAccountIsNotToldToAnother(_ episode: Int) async {
        let items = PhoneItems(), (tr, _, http) = mal("", 0, items), at = AnimeAt(ids: third.ids, episode: episode)
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        if episode == 0 { await keeper(tr).watching("me", .mal, at.ids, title: "S") } else { await keeper(tr).watched("me", .mal, at, title: "S", countRewatches: true) }
        #expect(waits)
        items.locked = false
        await tr.save("me", .mal, TrackerSession(access: "new", refresh: "x", expiresAt: nowMs() + 60_000_000, username: "someone else"))
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(told(http).isEmpty && !waits)
    }

    @Test(arguments: [0, 3]) func whatWaitsGoesOnlyOnceItWasTaken(_ episode: Int) async {
        let items = PhoneItems(), (tr, list, http) = mal("", 0, items), at = AnimeAt(ids: third.ids, episode: episode)
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        let k = keeper(tr)
        if episode == 0 { await k.watching("me", .mal, at.ids, title: "S") } else { await k.watched("me", .mal, at, title: "S", countRewatches: true) }
        // Opened, without a connection.
        items.locked = false
        list.withLock { $0.down = true }
        #expect(await !k.sendWaiting("me"))
        #expect(waits)
        list.withLock { $0.down = false }
        #expect(await k.sendWaiting("me"))
        #expect(told(http) == [episode == 0 ? "status=watching" : "num_watched_episodes=3&status=watching"] && !waits)
    }

    // MARK: A token another device has spent

    private func entry(_ t: Tracker, _ access: String?, _ at: Int) -> [String: SigninEntry] {
        [t.key: SigninEntry(t: at, v: access.map { MacSession.encode(t, session(expiresIn: 30 * 86_400_000, access: $0), malApp: "ours") })]
    }

    /// Refused, the episode waits for the newer token, also over a restart. Signed out of on any device, it goes.
    @Test(arguments: [0, 3], [true, false]) func aRefusedTokenKeepsTheEpisodeAndASignOutDoesNot(_ episode: Int, _ comes: Bool) async {
        let items = PhoneItems(), at = AnimeAt(ids: third.ids, episode: episode), first = nowMs()
        let http = StubHTTP { r in
            if r.url.hasSuffix("/token") { return HTTPResponse(400, #"{"error":"invalid_grant"}"#) }
            guard r.headers["Authorization"] == "Bearer new" else { return HTTPResponse(401, "{}") }
            return HTTPResponse(200, r.method == "PATCH" ? #"{"num_episodes_watched":3}"# : #"{"num_episodes":12}"#)
        }
        let tr = Trackers(store: store, secrets: items.store(), version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in })
        await tr.save("me", .mal, session(expiresIn: -1000))
        items.locked = true
        if episode == 0 { await keeper(tr).watching("me", .mal, at.ids, title: "S") } else { await keeper(tr).watched("me", .mal, at, title: "S", countRewatches: true) }
        items.locked = false
        for _ in 0..<2 {
            // Nothing another try could bring there.
            #expect(await keeper(tr).sendWaiting("me"))
            #expect(await tr.session("me", .mal) == nil)
            #expect(await tr.isLost("me", .mal))
            #expect(waits && told(http).isEmpty)
        }
        _ = await tr.merge("me", incoming: entry(.mal, comes ? "new" : nil, first + 5000), incomingChoices: [:])
        #expect(await !tr.isLost("me", .mal))
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(!waits && told(http) == (comes ? [episode == 0 ? "status=watching" : "num_watched_episodes=3&status=watching"] : []))
    }

    /// Dropped on the site while the episode waited: it stays dropped. Watched just now, it is being watched again.
    @Test(arguments: [true, false]) func aWaitingEpisodeDoesNotTakeUpWhatWasDropped(_ waited: Bool) async {
        let items = PhoneItems()
        let http = StubHTTP { r in
            if r.url.hasSuffix("/token") { return HTTPResponse(200, #"{"access_token":"new","refresh_token":"r2","expires_in":3600}"#) }
            guard r.headers["Authorization"] == "Bearer new" else { return HTTPResponse(401, "{}") }
            return HTTPResponse(200, r.method == "PATCH" ? #"{"num_episodes_watched":3}"# : #"{"num_episodes":12,"my_list_status":{"status":"dropped","num_episodes_watched":2}}"#)
        }
        let tr = Trackers(store: store, secrets: items.store(), version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in })
        await tr.save("me", .mal, waited ? session(expiresIn: -1000) : session(expiresIn: 60_000_000, access: "new"))
        items.locked = waited
        await keeper(tr).watched("me", .mal, third, title: "S", countRewatches: true)
        items.locked = false
        #expect(waits == waited)
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(!waits && told(http) == ["num_watched_episodes=3&status=\(waited ? "dropped" : "watching")"])
    }

    /// Watched with the phone in hand, and only then the token turns out to be spent.
    @Test func anEpisodeWhoseTokenIsRefusedWaits() async {
        let http = StubHTTP { _ in HTTPResponse(401, "{}") }
        let tr = Trackers(store: store, secrets: PhoneItems().store(), version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in })
        await tr.save("me", .mal, session(expiresIn: 60_000_000))
        await keeper(tr).watched("me", .mal, third, title: "S", countRewatches: true)
        #expect(waits)
        await tr.disconnect("me", .mal)
        #expect(await keeper(tr).sendWaiting("me"))
        #expect(!waits)
    }

    @Test(arguments: [Tracker.trakt, .simkl], [true, false]) func aRefusedTokenKeepsTheFilmAndASignOutDoesNot(_ t: Tracker, _ comes: Bool) async {
        let first = nowMs(), http = StubHTTP { r in
            if r.url.hasSuffix("/token") { return HTTPResponse(400, #"{"error":"invalid_grant"}"#) }
            return HTTPResponse(r.headers["Authorization"] == "Bearer new" ? 201 : 401, "{}")
        }
        let tr = Trackers(store: store, secrets: PhoneItems().store(), version: "test", primary: { "me" }, http: http, malApp: "ours", sleep: { _ in })
        await tr.save("me", t, session(expiresIn: 60_000_000))
        #expect(await tr.scrobble("me", t, action: "stop", target: ScrobbleTarget(imdb: "tt0080684", tmdb: nil, movie: true), progress: 95) == .failed)
        #expect(await tr.isLost("me", t))
        // Until there is a sign-in there is nothing to try.
        #expect(await !tr.anyWaiting("me"))
        await tr.sendWaiting("me", t)
        _ = await tr.merge("me", incoming: entry(t, comes ? "new" : nil, first + 5000), incomingChoices: [:])
        #expect(await tr.anyWaiting("me"))
        let before = http.sent.count
        await tr.sendWaiting("me", t)
        #expect(await !tr.anyWaiting("me"))
        #expect(http.sent[before...].map { $0.headers["Authorization"] } == (comes ? ["Bearer new"] : []))
    }

    @Test func whoWatchedLastIsNotTakenBackByWhatWaited() {
        var doc: JSON.Object = ["tt1": ["p": "mum", "t": 50]]
        #expect(!WatchedBy.note(&doc, title: "tt1", profile: "dad", at: 40, waited: true) && WatchedBy.read(doc) == ["tt1": "mum"])
        // She watches on.
        #expect(WatchedBy.note(&doc, title: "tt1", profile: "mum", at: 70))
        #expect(!WatchedBy.note(&doc, title: "tt1", profile: "dad", at: 60, waited: true) && WatchedBy.read(doc) == ["tt1": "mum"])
        #expect(WatchedBy.note(&doc, title: "tt1", profile: "dad", at: 80, waited: true) && WatchedBy.read(doc) == ["tt1": "dad"])
        // Playing now, though the clock of the device it was last played on is ahead.
        #expect(WatchedBy.note(&doc, title: "tt1", profile: "mum", at: 75) && WatchedBy.read(doc) == ["tt1": "mum"] && doc["tt1"]?["t"] == 81)
    }
}
