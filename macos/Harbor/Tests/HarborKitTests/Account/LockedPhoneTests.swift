import Foundation
import Security
import Testing
@testable import HarborKit

/// A phone's keychain: locked, it gives nothing and takes nothing.
private final class PhoneItems: KeychainItems {
    private let state: Locked<(locked: Bool, items: [String: Data])>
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
            if !service.hasSuffix(".open") { s.items[key] = data }
            return errSecSuccess
        }
    }
    func delete(_ service: String, _ key: String) -> OSStatus { state.withLock { s in if s.locked { return errSecInteractionNotAllowed }; s.items[key] = nil; return errSecSuccess } }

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
}
