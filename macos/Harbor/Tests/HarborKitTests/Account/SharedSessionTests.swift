import Foundation
import Security
import Testing
@testable import HarborKit

/// The Keychain as far as it is asked here; it can refuse.
private final class FakeItems: KeychainItems {
    private let state = Locked((item: Data?.none, shut: false, takes: true, writes: 0))
    var text: String? {
        get { state.withLock { $0.item.map { String(decoding: $0, as: UTF8.self) } } }
        set { state.withLock { $0.item = newValue.map { Data($0.utf8) } } }
    }
    var item: JSON.Object { text.flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object() }
    var shut: Bool { get { state.withLock { $0.shut } } set { state.withLock { $0.shut = newValue } } }
    var takes: Bool { get { state.withLock { $0.takes } } set { state.withLock { $0.takes = newValue } } }
    var writes: Int { state.withLock { $0.writes } }

    func read(_ service: String, _ key: String) -> (status: OSStatus, data: Data?) {
        #expect(service == "app.harbor.test" && key == "secrets")
        return state.withLock { $0.shut ? (errSecAuthFailed, nil) : $0.item.map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil) }
    }
    func write(_ service: String, _ key: String, _ data: Data) -> OSStatus {
        state.withLock { s in
            s.writes += 1
            guard s.takes, !s.shut else { return errSecAuthFailed }
            s.item = data
            return errSecSuccess
        }
    }
    func all(_ service: String) -> (status: OSStatus, items: [String: Data]) { (errSecUnimplemented, [:]) }
    func delete(_ service: String, _ key: String) -> OSStatus { Issue.record("deleted"); return errSecUnimplemented }
    func keys(_ service: String) -> (status: OSStatus, keys: [String]) { (errSecUnimplemented, []) }
}

/// This edition's stores and the other's item side by side.
struct SharedSessionTests {
    private let store = MemoryStore(), secrets = MemoryStore(), items = FakeItems(), clock = TestClock()
    /// Whose things the React edition holds; nil: nobody's.
    private let reacts = Locked(String?.some("ann"))
    private var owner: DeviceOwner { DeviceOwner(store: store, secrets: secrets) }
    private var shared: SharedSession {
        SharedSession(service: "app.harbor.test", store: store, secrets: secrets, items: items, now: clock.read) { [reacts] id in reacts.withLock { $0 == nil || $0 == id } }
    }
    private let others = #""harbor.auth.p1":"st\"rémio 🎬","harbor.settings-secrets.v1":"{\"tmdb\":\"k\\n\"}","odd":[1.50,1e400,null,true]"#

    /// The React edition has signed in or renewed.
    private func react(_ id: String, _ token: String, _ refresh: String, at: Int?, more: String = "") {
        let session = #"{"token":"\#(token)","refresh":"\#(refresh)","user":{"id":"\#(id)","username":"\#(id.capitalized)","avatar":"https://a/b.png","badges":[{"id":"x"}]}\#(at.map { ",\"refreshedAt\":\($0)" } ?? "")}"#
        items.text = "{\(others),\"harbor.account.erased.swift\":\"[]\",\"harbor.theme-session.shared\":\(JSON.string(session).serialized)\(more)}"
    }

    /// Signed in here.
    private func here(_ id: String, _ token: String, _ refresh: String) {
        owner.claim(id)
        HarborAccount.put(SignedSession(token: token, refresh: refresh, id: id, username: id.capitalized), store, secrets)
    }

    private var theirs: JSON.Object? { items.item["harbor.theme-session.shared"]?.string.flatMap { try? JSON(parsing: $0) }?.object }
    private var mine: [String?] { [store.string("harborUserId"), secrets.string("harborToken"), secrets.string("harborRefresh")] }

    private func otherFieldsStand() {
        let was = JSON.parse("{\(others)}").object!, now = items.item
        for (k, v) in was { #expect(now[k] == v) }
        #expect(items.text?.contains("[1.50,1e400,null,true]") == true)
    }

    // MARK: Written through

    @Test func aRenewedSessionIsLeftForTheOther() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        shared.take()
        shared.write()
        #expect(items.writes == 0, "nothing to say")
        secrets.set("t2", for: "harborToken"); secrets.set("s.2", for: "harborRefresh")
        shared.write()
        #expect(theirs?["token"] == "t2" && theirs?["refresh"] == "s.2")
        #expect(theirs?["refreshedAt"]?.int == clock.now)
        #expect(theirs?["user"]?["avatar"] == "https://a/b.png" && theirs?["user"]?["badges"]?[0]?["id"] == "x")
        #expect(theirs?["user"]?["id"] == "ann" && theirs?["user"]?["username"] == "Ann")
        otherFieldsStand()
        shared.write()
        #expect(items.writes == 1)
    }

    @Test func aClockSetBackStillMakesItNewer() {
        react("ann", "t1", "s.1", at: clock.now + 5_000_000)
        here("ann", "t1", "s.1")
        shared.take()
        secrets.set("t2", for: "harborToken")
        shared.write()
        #expect(theirs?["refreshedAt"]?.int == clock.now + 5_000_001)
    }

    @Test func theAccountsKeysGoWithIt() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        secrets.set("dmF1bHQ=", for: "vaultKey.ann"); secrets.set("cGFzcw==", for: "passwordKey.ann"); secrets.set("other", for: "vaultKey.bob")
        shared.write()
        #expect(items.item["harbor.vault-key.v2.ann"] == "dmF1bHQ=" && items.item["harbor.vault-password.v1.ann"] == "cGFzcw==")
        #expect(items.item["harbor.vault-key.v2.bob"] == nil)
        shared.forgetKeys(of: Vault.forget(store, secrets))
        #expect(items.item["harbor.vault-key.v2.ann"] == nil && items.item["harbor.vault-password.v1.ann"] == nil)
        otherFieldsStand()
    }

    @Test(arguments: ["", "{ torn", "[1]", "\"text\"", #"{"harbor.auth.p1":"half \ud83d"}"#])
    func anItemThatIsNotWhatItShouldBeIsLeftAlone(_ text: String) {
        items.text = text
        here("ann", "t1", "s.1")
        store.set("ann", for: SharedSession.left)
        shared.take(); shared.write(); shared.forgetKeys(of: ["ann"])
        #expect(items.writes == 0 && items.text == text)
        #expect(mine == ["ann", "t1", "s.1"])
    }

    @Test func oneThatCannotBeReadIsNotWrittenAndSaysNothing() {
        react("ann", "t9", "s.9", at: clock.now)
        here("ann", "t1", "s.1")
        store.set("ann", for: SharedSession.left)
        items.shut = true
        shared.take(); shared.write(); shared.forgetKeys(of: ["ann"])
        #expect(items.writes == 0 && mine == ["ann", "t1", "s.1"])
    }

    @Test func noneIsMadeWhereThereIsNone() {
        here("ann", "t1", "s.1")
        store.set("ann", for: SharedSession.left)
        shared.take(); shared.write()
        #expect(items.writes == 0 && items.text == nil && mine == ["ann", "t1", "s.1"])
    }

    @Test func onlyTheAppInItsPlaceSharesIt() {
        func shares(_ id: String, _ environment: [String: String] = [:]) -> Bool { SharedSession(bundleId: id, environment: environment, store: store, secrets: secrets) != nil }
        #expect(shares("app.harbor.mac"))
        #expect(!shares("app.harbor.mac.native") && !shares("app.harbor.test") && !shares(""))
        #expect(shares("app.harbor.test", ["HARBOR_CARRY_FROM": "app.harbor.test"]))
        #expect(!shares("app.harbor.test", ["HARBOR_CARRY_FROM": "app.harbor.mac"]))
    }

    // MARK: Taken at the start

    @Test func aNewerOneOfTheSameAccountIsTaken() {
        here("ann", "t1", "s.1")
        store.set("1000", for: SharedSession.refreshedAt); store.set("true", for: "harborEnded"); store.set("true", for: "harborLeaving")
        secrets.set("old", for: "vaultKey.ann")
        react("ann", "t2", "s.2", at: 2000, more: #","harbor.vault-key.v2.ann":"new""#)
        shared.take()
        #expect(mine == ["ann", "t2", "s.2"] && secrets.string("vaultKey.ann") == "new")
        #expect(store.string("harborEnded") == nil && store.string("harborLeaving") == nil && owner.pending == nil)
        shared.write()
        #expect(items.writes == 0)
    }

    @Test func anOlderOneIsWrittenOver() {
        here("ann", "t3", "s.3")
        store.set("3000", for: SharedSession.refreshedAt)
        react("ann", "t2", "s.2", at: 2000)
        shared.take()
        #expect(mine == ["ann", "t3", "s.3"])
        shared.write()
        #expect(theirs?["token"] == "t3")
    }

    @Test func aSignInMadeThereSignsInHereToo() {
        owner.claim("ann")
        store.set("1000", for: SharedSession.refreshedAt)
        react("ann", "t2", "s.2", at: 2000, more: #","harbor.vault-password.v1.ann":"pw""#)
        shared.take()
        #expect(mine == ["ann", "t2", "s.2"] && secrets.string("passwordKey.ann") == "pw")
    }

    @Test func signedOutThereIsSignedOutHere() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        secrets.set("key", for: "vaultKey.ann")
        store.set("film", for: "collections.v1")
        shared.take(); shared.write()
        items.text = "{\(others)}"
        shared.take()
        #expect(mine == [nil, nil, nil] && secrets.string("vaultKey.ann") == nil)
        #expect(owner.current == "ann" && store.string("collections.v1") == "film" && store.string("harborKnown") == "true")
        shared.write()
        #expect(theirs == nil)
    }

    /// Its key is still there: it was refused, and this one finds that out and says so itself.
    @Test func refusedThereIsNotASignOut() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        secrets.set("key", for: "vaultKey.ann")
        shared.take(); shared.write()
        items.text = #"{"harbor.vault-key.v2.ann":"key"}"#
        shared.take()
        #expect(mine == ["ann", "t1", "s.1"])
    }

    /// The session never got there, so its absence says nothing.
    @Test func bothAreOneDeviceInTheList() {
        let key = "harbor.device-session.v1.ann"
        react("ann", "t1", "s.1", at: 1000, more: #","\#(key)":"{\"id\":\"d1\",\"signedInAt\":5}""#)
        here("ann", "t1", "s.1")
        store.set(#"{"id":"mine","signedInAt":9,"lastActive":9}"#, for: "session.ann")
        shared.take()
        let taken = store.string("session.ann").map { JSON.parse($0) }
        #expect(taken?["id"] == "d1" && taken?["signedInAt"]?.int == 5 && taken?["lastActive"]?.int == clock.now)
        shared.write()
        #expect(items.writes == 0, "nothing to say")
        // One begun here is left for the other.
        store.set(#"{"id":"d2","signedInAt":7,"lastActive":8}"#, for: "session.ann")
        shared.write()
        #expect(items.item[key]?.string.map { JSON.parse($0) } == JSON.parse(#"{"id":"d2","signedInAt":7}"#))
        otherFieldsStand()
        // And goes with the sign-in.
        store.remove("session.ann")
        HarborAccount.forgetSession(store, secrets)
        shared.write()
        #expect(items.item[key] == nil && theirs == nil)
    }

    @Test func whatNeverArrivedIsNotTakenForASignOut() {
        react("ann", "t1", "s.1", at: 1000)
        items.takes = false
        here("ann", "t2", "s.2")
        shared.write()
        #expect(store.string(SharedSession.left) == nil)
        items.takes = true
        items.text = "{\(others)}"
        shared.take()
        #expect(mine == ["ann", "t2", "s.2"])
        shared.write()
        #expect(theirs?["token"] == "t2")
    }

    // MARK: Signing out here

    @Test func signingOutTakesItAwayThere() async {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        let account = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in HTTPResponse(200, "{}") }, api: "https://harbor.test", shared: shared)
        await account.signOut()
        #expect(theirs == nil)
        otherFieldsStand()
        shared.take()
        #expect(!account.signedIn && mine == [nil, nil, nil])
    }

    @Test func aSignOutThatNeverGotThereIsDoneAtTheNextStart() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        shared.take()
        HarborAccount.forgetSession(store, secrets)
        shared.take()
        #expect(mine == [nil, nil, nil], "the same session does not come back")
        shared.write()
        #expect(theirs == nil)
    }

    // MARK: Another account

    /// Signed in to another account here: what the React edition holds is still Ann's.
    @Test func anotherAccountHereTakesTheirSessionAway() {
        react("ann", "t1", "s.1", at: 1000)
        here("bob", "t2", "s.2")
        store.set("2000", for: SharedSession.refreshedAt)
        shared.write()
        #expect(theirs == nil)
        otherFieldsStand()
        clock.advance(1000)
        secrets.set("t3", for: "harborToken"); secrets.set("key", for: "vaultKey.bob")
        shared.write()
        #expect(theirs == nil && items.item["harbor.vault-key.v2.bob"] == nil, "not over Ann's things")
        shared.take()
        #expect(mine == ["bob", "t3", "s.2"], "its absence is no sign-out")
        reacts.withLock { $0 = nil }
        shared.write()
        #expect(theirs?["user"]?["id"] == "bob")
    }

    @Test func anotherAccountThereComesByTheUsualRoad() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "shared-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        here("ann", "t1", "s.1")
        store.set("1000", for: SharedSession.refreshedAt); store.set("ann", for: SharedSession.left); store.set("[dune]", for: "collections.v1")
        reacts.withLock { $0 = "bob" }
        react("bob", "t2", "s.2", at: 2000, more: #","harbor.vault-key.v2.bob":"key""#)
        shared.take()
        #expect(mine == ["ann", "t1", "s.1"] && owner.pending?.to == "bob")
        #expect(ParkedAccounts(store: store, secrets: secrets, folder: folder).settle() == .changed(arrived: true))
        shared.write()
        #expect(mine == ["bob", "t2", "s.2"] && owner.current == "bob" && owner.away == ["ann"])
        #expect(store.string("collections.v1") == nil && secrets.string("vaultKey.bob") == "key")
        #expect(theirs?["token"] == "t2" && theirs?["refreshedAt"]?.int == 2000 && items.writes == 0)
        #expect(store.string(SharedSession.left) == "bob")
    }

    // MARK: Deleting an account

    private func inAFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "shared-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try work(folder)
    }

    private func left(_ folder: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? ["unread"] }

    @Test func deletedHereTheOtherIsTold() {
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        HarborAccount.forgetSession(store, secrets)
        owner.erase("ann")
        items.takes = false
        shared.erased("ann")
        #expect(items.item["harbor.account.erased.react"] == nil && store.string("harborErased") != nil)
        items.takes = true
        shared.write()
        #expect(items.item["harbor.account.erased.react"] == #"["ann"]"# && theirs == nil && store.string("harborErased") == nil)
        otherFieldsStand()
        shared.erased("bob")
        #expect(items.item["harbor.account.erased.react"] == #"["ann","bob"]"#)
    }

    @Test func withNoOtherEditionNothingIsKeptOfIt() {
        shared.erased("ann")
        #expect(items.writes == 0 && store.keys.isEmpty)
        items.text = "{\(others)}"; items.shut = true
        shared.erased("ann")
        #expect(store.string("harborErased") == #"["ann"]"#, "it can be there: said later")
    }

    @Test func theOtherKnowsThisOneHasBeenHere() {
        items.text = "{\(others)}"
        shared.write()
        #expect(items.writes == 0, "nobody's")
        here("ann", "t1", "s.1")
        shared.write()
        #expect(items.item["harbor.account.erased.swift"] == "[]")
    }

    @Test func deletedThereItIsClearedHere() throws {
        try inAFolder { folder in
            here("ann", "t1", "s.1")
            store.set("[dune]", for: "collections.v1"); store.set("ann", for: SharedSession.left)
            secrets.set("key", for: "vaultKey.ann"); secrets.set("st", for: "stremio.p1")
            try Data("film".utf8).write(to: folder.appending(path: "local-library.json"))
            items.text = "{\(others),\"harbor.account.erased.swift\":\"[\\\"ann\\\"]\"}"
            shared.take()
            #expect(mine == [nil, nil, nil])
            #expect(ParkedAccounts(store: store, secrets: secrets, folder: folder).settle() == .changed(arrived: false))
            #expect(owner.current == nil && owner.away.isEmpty && store.string("collections.v1") == nil && store.string("harborKnown") != "true")
            #expect(secrets.keys.isEmpty)
            #expect(left(folder).isEmpty)
            #expect(items.item["harbor.account.erased.swift"] == "[]")
            otherFieldsStand()
        }
    }

    /// Deleted there, and Bob signed in there since.
    @Test func theNextAccountThereComesInCleanly() throws {
        try inAFolder { folder in
            here("ann", "t1", "s.1")
            store.set("[dune]", for: "collections.v1"); store.set("1000", for: SharedSession.refreshedAt)
            react("bob", "t2", "s.2", at: 2000)
            items.text = items.text?.replacingOccurrences(of: #""harbor.account.erased.swift":"[]""#, with: #""harbor.account.erased.swift":"[\"ann\"]""#)
            shared.take()
            #expect(ParkedAccounts(store: store, secrets: secrets, folder: folder).settle() == .changed(arrived: true))
            #expect(mine == ["bob", "t2", "s.2"] && owner.current == "bob" && owner.away.isEmpty && store.string("collections.v1") == nil)
            #expect(secrets.string("parked.ann") == nil)
            #expect(left(folder).isEmpty)
        }
    }

    @Test func whatWasPutAwayOfItGoesToo() throws {
        try inAFolder { folder in
            here("ann", "t1", "s.1")
            store.set("[dune]", for: "collections.v1"); secrets.set("st", for: "stremio.p1")
            owner.hold(SignedSession(token: "t2", refresh: "s.2", id: "bob", username: "Bob"))
            let work = ParkedAccounts(store: store, secrets: secrets, folder: folder)
            #expect(work.settle() == .changed(arrived: true) && owner.away == ["ann"] && secrets.string("parked.ann") != nil)
            store.set("[heat]", for: "collections.v1")
            items.text = "{\(others),\"harbor.account.erased.swift\":\"[\\\"ann\\\"]\"}"
            shared.take()
            #expect(work.settle() == .nothing)
            #expect(mine == ["bob", "t2", "s.2"] && store.string("collections.v1") == "[heat]")
            #expect(owner.away.isEmpty && secrets.string("parked.ann") == nil && !FileManager.default.fileExists(atPath: work.place("ann").path(percentEncoded: false)))
        }
    }

    // MARK: Renewing, by the service's rules

    /// service/src/auth.ts `refresh`: the secret before stays good until the one that replaced it is used; an older one ends the session.
    private final class Service: Sendable {
        private let s = Locked((now: 1, before: Int?.none, made: 1, over: false, lost: false))
        var over: Bool { s.withLock { $0.over } }
        func loseNextAnswer() { s.withLock { $0.lost = true } }
        func renew(_ secret: String) -> (token: String, refresh: String)? {
            s.withLock { s in
                guard !s.over, let n = Int(secret.dropFirst(2)), n == s.now || n == s.before else { s.over = true; return nil }
                if n == s.now { s.before = s.now }
                s.made += 1
                s.now = s.made
                return ("t\(s.now)", "s.\(s.now)")
            }
        }
        var http: StubHTTP {
            StubHTTP { r in
                guard r.url.hasSuffix("/token/refresh") else {
                    let live = self.s.withLock { r.headers["Authorization"] == "Bearer t\($0.now)" && !$0.over }
                    return live ? HTTPResponse(200, #"{"docs":[]}"#) : HTTPResponse(401, #"{"error":"auth_required"}"#)
                }
                guard let new = self.renew(r.body.flatMap { try? JSON(parsing: $0) }?["refresh"]?.string ?? "") else { return HTTPResponse(401, #"{"error":"refresh_invalid"}"#) }
                if self.s.withLock({ s in defer { s.lost = false }; return s.lost }) { throw Unreachable() }
                return HTTPResponse(200, JSON.object(["token": .string(new.token), "refresh": .string(new.refresh)]).serialized)
            }
        }
    }

    private func account(_ service: Service) -> HarborAccount { HarborAccount(store: store, secrets: secrets, http: service.http, api: "https://harbor.test", shared: shared) }

    /// The React edition starts and renews with what it finds.
    private func reactRenews(_ service: Service) throws {
        clock.advance(1000)
        let secret = try #require(theirs?["refresh"]?.string)
        let new = try #require(service.renew(secret))
        react("ann", new.token, new.refresh, at: clock.now)
    }

    @Test func bothRenewInTurnAndStaySignedIn() async throws {
        let service = Service()
        react("ann", "t1", "s.1", at: 1000)
        here("ann", "t1", "s.1")
        for _ in 0..<3 {
            shared.take(); shared.write()
            _ = service.renew(try #require(secrets.string("harborRefresh")))
            // Its token no longer holds: asked for anything, it renews.
            _ = try await account(service).state()
            #expect(theirs?["refresh"]?.string == secrets.string("harborRefresh"))
            try reactRenews(service)
            try reactRenews(service)
        }
        shared.take()
        _ = try await account(service).state()
        #expect(!service.over)
    }

    @Test func aLostAnswerCostsNeitherItsSession() async throws {
        let service = Service()
        react("ann", "t0", "s.1", at: 1000)
        here("ann", "t0", "s.1")
        shared.take()
        service.loseNextAnswer()
        await #expect(throws: (any Error).self) { _ = try await account(service).state() }
        #expect(secrets.string("harborRefresh") == "s.1" && theirs?["refresh"] == "s.1")
        try reactRenews(service)
        shared.take()
        _ = try await account(service).state()
        #expect(!service.over)
    }

    /// Kept here, and the app gone before the other was told: the next start does it, and doesn't take the older one back.
    @Test func aCrashBetweenTheTwoWritesIsMadeGood() async throws {
        let service = Service()
        react("ann", "t0", "s.1", at: 1000)
        here("ann", "t0", "s.1")
        shared.take()
        items.takes = false
        _ = try await account(service).state()
        #expect(theirs?["refresh"] == "s.1" && secrets.string("harborRefresh") == "s.2")
        items.takes = true
        shared.take()
        #expect(secrets.string("harborRefresh") == "s.2")
        shared.write()
        #expect(theirs?["refresh"] == "s.2")
        try reactRenews(service)
        #expect(!service.over)
    }
}
