import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// The account client against a service in memory, answering as service/src/auth.ts and sync.ts do.
final class FakeHarbor: Sendable {
    let docs = FakeService()
    let http: StubHTTP
    private let session: Locked<(token: String, refresh: String, expired: Bool, renewals: Int, refuseRenewal: Bool)>

    var renewals: Int { session.withLock { $0.renewals } }
    func expire() { session.withLock { $0.expired = true } }
    func refuseRenewal() { session.withLock { $0.refuseRenewal = true } }

    init(password: String = "correct horse") {
        let docs = docs
        let session = Locked<(token: String, refresh: String, expired: Bool, renewals: Int, refuseRenewal: Bool)>(("t1", "s1.r1", false, 0, false))
        self.session = session
        let expected = PasswordKeys(username: "sam", password: password).authKey
        @Sendable func signedIn() -> HTTPResponse {
            let (t, f) = session.withLock { ($0.token, $0.refresh) }
            return HTTPResponse(200, JSON.object(["token": .string(t), "refresh": .string(f), "user": ["id": "acct-1", "username": "Sam"]]).serialized)
        }
        http = StubHTTP { r in
            let body = r.body.flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()
            let path = String(r.url.dropFirst("https://harbor.test".count))
            switch path {
            case "/identity/api/login":
                if body["password"] != nil { return HTTPResponse(400, #"{"error":"password sent"}"#) }
                return body["authKey"]?.string == expected ? signedIn() : HTTPResponse(401, #"{"error":"bad_credentials"}"#)
            case "/identity/api/register":
                if body["password"] != nil { return HTTPResponse(400, #"{"error":"password sent"}"#) }
                var o = signedIn().json!.object!
                o["recoveryCode"] = "RC"
                return HTTPResponse(201, JSON.object(o).serialized)
            case "/identity/api/token/refresh":
                return session.withLock { st in
                    st.renewals += 1
                    if st.refuseRenewal || body["refresh"]?.string != st.refresh { return HTTPResponse(401, #"{"error":"refresh_invalid"}"#) }
                    st.token = "t\(st.renewals + 1)"
                    st.refresh = "s1.r\(st.renewals + 1)"
                    st.expired = false
                    return HTTPResponse(200, JSON.object(["token": .string(st.token), "refresh": .string(st.refresh)]).serialized)
                }
            default:
                guard session.withLock({ !$0.expired && r.headers["Authorization"] == "Bearer \($0.token)" }) else {
                    return HTTPResponse(401, #"{"error":"auth_required"}"#)
                }
                switch path {
                case "/sync/v1/state":
                    return HTTPResponse(200, JSON.object(["rev": 1, "docs": .array(try await docs.state())]).serialized)
                case "/sync/v1/push":
                    let w = body["writes"]![0]!.object!
                    let value: JSON? = w["clear"]?.bool == true ? nil : w["value"]
                    let current = try await docs.push(w["key"]!.string!, baseRev: w["baseRev"]!.int!, value: value)
                    let result: JSON = current.map { ["key": w["key"]!, "ok": false, "current": .object($0)] } ?? ["key": w["key"]!, "ok": true, "rev": 1]
                    return HTTPResponse(200, JSON.object(["results": [result]]).serialized)
                case "/auth/delete-account":
                    let proved = body["authKey"]?.string == expected && body["password"] == nil
                    return proved ? HTTPResponse(200, #"{"ok":true}"#) : HTTPResponse(403, #"{"error":"bad_credentials"}"#)
                default:
                    return HTTPResponse(404, "")
                }
            }
        }
    }

    func account(store: MemoryStore = MemoryStore(), secrets: MemoryStore = MemoryStore()) -> HarborAccount {
        HarborAccount(store: store, secrets: secrets, http: http, api: "https://harbor.test")
    }
}

struct HarborAccountTests {
    @Test func signingInSendsWhatThePasswordProvesNeverThePassword() async throws {
        let harbor = FakeHarbor()
        let store = MemoryStore(), secrets = MemoryStore()
        let account = harbor.account(store: store, secrets: secrets)
        let wrapKey = try await account.signIn(username: "sam", password: "correct horse")
        #expect(wrapKey == PasswordKeys(username: "sam", password: "correct horse").wrapKey)
        #expect(account.signedIn)
        #expect(account.accountId == "acct-1")
        #expect(account.username == "Sam")
        for r in harbor.http.sent { #expect(!r.bodyText.contains("correct horse")) }
        // The session is a secret: the keychain holds it, the plain store does not.
        #expect(secrets.string("harborToken") == "t1")
        #expect(secrets.string("harborRefresh") == "s1.r1")
        #expect(store.string("harborToken") == nil)

        await #expect(throws: HarborError.self) { try await harbor.account().signIn(username: "sam", password: "wrong") }
        do {
            _ = try await harbor.account().signIn(username: "sam", password: "wrong")
        } catch let e as HarborError {
            #expect(e.message == "That username and password don't match. Check both and try again.")
        }
    }

    @Test func anAccountFromBeforeIsMovedOverOnce() async throws {
        let sent = Locked<[String]>([])
        let http = StubHTTP { r in
            sent.withLock { $0.append(r.bodyText) }
            let body = try JSON(parsing: r.body!).object!
            if body["password"] == nil { return HTTPResponse(409, #"{"error":"password_upgrade"}"#) }
            return HTTPResponse(200, #"{"token":"t","refresh":"r","user":{"id":"old","username":"old"}}"#)
        }
        let account = HarborAccount(store: MemoryStore(), secrets: MemoryStore(), http: http, api: "https://harbor.test")
        _ = try await account.signIn(username: "old", password: "pw-old-1")
        #expect(sent.withLock { $0.count } == 2)
        #expect(!sent.withLock { $0[0] }.contains("pw-old-1"))
        #expect(account.accountId == "old")
    }

    @Test func registeringKeepsTheSessionAndTheRecoveryCode() async throws {
        let harbor = FakeHarbor()
        let account = harbor.account()
        let made = try await account.register(username: "sam", password: "correct horse")
        #expect(made.recoveryCode == "RC")
        #expect(made.wrapKey == PasswordKeys(username: "sam", password: "correct horse").wrapKey)
        #expect(account.signedIn)
        let doc = vaultKeysDoc(raw: VaultCrypto.newVaultKey(), wrapKey: made.wrapKey, accountId: "acct-1", recoveryCode: "X")
        #expect(try await account.createVaultKeys(doc))
        #expect(try await !account.createVaultKeys(doc))
    }

    @Test func anExpiredTokenIsRenewedOnceAndTheRequestMadeAgain() async throws {
        let harbor = FakeHarbor()
        let secrets = MemoryStore()
        let account = harbor.account(secrets: secrets)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        harbor.expire()
        #expect(try await account.state().isEmpty)
        #expect(harbor.renewals == 1)
        #expect(secrets.string("harborToken") == "t2")
        #expect(secrets.string("harborRefresh") == "s1.r2")
        #expect(!account.ended)
    }

    @Test func aRefusedRenewalEndsTheSessionUntilTheNextSignIn() async throws {
        let harbor = FakeHarbor()
        let account = harbor.account()
        let seen = Locked<[Bool]>([])
        await account.observeEnded { v in seen.withLock { $0.append(v) } }
        _ = try await account.signIn(username: "sam", password: "correct horse")
        harbor.expire()
        harbor.refuseRenewal()
        await #expect(throws: HarborError.self) { try await account.state() }
        #expect(account.ended)
        // A run of saves against the dead session doesn't ask again each time.
        await #expect(throws: HarborError.self) { try await account.push("account:profiles", baseRev: 0, value: [:]) }
        #expect(harbor.renewals == 1)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        #expect(!account.ended)
        #expect(seen.withLock { $0 } == [true, false])
    }

    @Test func theRosterIsEditedAgainOnAConflictAndKeptForOfflineLaunches() async throws {
        let harbor = FakeHarbor()
        let store = MemoryStore()
        let account = harbor.account(store: store)
        _ = try await account.signIn(username: "sam", password: "correct horse")
        #expect(try await account.editRoster { addProfile($0, syncId: "main", name: "Sam", colour: "#7dd3fc", avatar: nil, now: 1) }?.map(\.syncId) == ["main"])
        // Another device adds one meanwhile; the next edit lands on top of it.
        var theirs = harbor.docs.value("account:profiles")!.object!
        theirs = addProfile(theirs, syncId: "kid", name: "Nora", colour: "#60a5fa", avatar: nil, now: 2)!
        theirs["fromANewerMac"] = "kept"
        harbor.docs.put("account:profiles", rev: 5, .object(theirs))
        let calls = Locked(0)
        let list = try await account.editRoster { v in
            calls.withLock { $0 += 1 }
            return renameProfile(v, syncId: "main", name: "Samuel", now: 3)
        }
        #expect(list?.map(\.name) == ["Samuel", "Nora"])
        #expect(calls.withLock { $0 } == 1)
        #expect(harbor.docs.value("account:profiles")?["fromANewerMac"] == "kept")
        #expect(account.cachedRoster().map(\.name) == ["Samuel", "Nora"])
        // A refused edit sends nothing.
        #expect(try await account.editRoster { _ in nil } == nil)

        let shared = try await account.setShareWith("kid", nil)
        #expect(shared.first { $0.syncId == "kid" }?.shareWith == nil)
        await #expect(throws: HarborAccount.RosterRefused.self) { try await account.setShareWith("gone", nil) }
        #expect(account.removed(try await account.state()).isEmpty)
    }

    @Test func deletingAskedForThePasswordAndSentWhatItProves() async throws {
        let harbor = FakeHarbor()
        let account = harbor.account()
        _ = try await account.signIn(username: "sam", password: "correct horse")
        do {
            try await account.deleteAccount(password: "wrong")
            Issue.record("deleted with a wrong password")
        } catch let e as HarborError {
            #expect(passwordMessage(e) == "That password isn't right. Try again.")
        }
        try await account.deleteAccount(password: "correct horse")
        for r in harbor.http.sent { #expect(!r.bodyText.contains("correct horse")) }
    }

    @Test func aSignOutCutShortIsCompletedAtTheNextStart() async throws {
        let store = MemoryStore(["harborUserId": "ann", "harborUser": "ann", "roster": "[]"])
        let secrets = MemoryStore(["harborToken": "t", "harborRefresh": "r"])
        await HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() }).beginSignOut()
        let next = HarborAccount(store: store, secrets: secrets, http: StubHTTP { _ in throw Unreachable() })
        #expect(next.signedIn)
        await next.finishSignOut()
        #expect(!next.signedIn)
        #expect(Array(store.keys) == ["harborKnown"])
        #expect(secrets.keys.isEmpty)
    }

    @Test func signingOutEndsTheSessionOnTheServiceToo() async throws {
        let http = StubHTTP { _ in HTTPResponse(200, #"{"ok":true}"#) }
        let account = HarborAccount(store: MemoryStore(), secrets: MemoryStore(["harborToken": "t"]), http: http, api: "https://harbor.test")
        await account.signOut()
        #expect(!account.signedIn)
        for _ in 0..<200 where http.sent.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(http.sent.map(\.url) == ["https://harbor.test/auth/logout"])
        #expect(http.sent.first?.headers["Authorization"] == "Bearer t")
        await account.signOut()
        #expect(http.sent.count == 1)
    }

    @Test func noConnectionIsSaidInWords() async {
        let account = HarborAccount(store: MemoryStore(), secrets: MemoryStore(["harborToken": "t"]), http: StubHTTP { _ in throw Unreachable() })
        do {
            _ = try await account.state()
            Issue.record("reached")
        } catch let e as HarborError {
            #expect(e == networkFailure())
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test func theVaultsSectionsGoToTheOwnServiceAndTheRosterToHarbor() async throws {
        let asked = Locked<[String]>([])
        let http = StubHTTP { r in
            asked.withLock { $0.append(r.url) }
            if r.url.hasSuffix("/state") {
                return HTTPResponse(200, #"{"docs":[{"key":"account:profiles","rev":1,"value":{"profiles":[]}},{"key":"p:vault","rev":1,"value":{}}]}"#)
            }
            return HTTPResponse(200, #"{"results":[{"key":"x","ok":true,"rev":1}]}"#)
        }
        let account = HarborAccount(store: MemoryStore(), secrets: MemoryStore(["harborToken": "t"]), http: http, api: "https://a.test", ownSync: "https://b.test")
        #expect(try await account.state().count == 2)
        #expect(try await account.push("p:sealed.watching", baseRev: 1, value: [:]) == nil)
        #expect(try await account.push("account:profiles", baseRev: 1, value: nil) == nil)
        let urls = asked.withLock { $0 }
        #expect(Set(urls.prefix(2)) == ["https://a.test/sync/v1/state", "https://b.test/sync/v1/state"])
        #expect(Array(urls.suffix(2)) == ["https://b.test/sync/v1/push", "https://a.test/sync/v1/push"])
    }
}

/// A token that says when it runs out is renewed before it is sent, whatever this device's clock says.
struct TokenExpiryTests {
    private let store = MemoryStore(), clock = TestClock()
    private let hour = 60 * 60_000

    /// As service/src/auth.ts `accessToken` makes one.
    private static func token(_ until: Int, _ n: Int = 0) -> String {
        let payload = Data(#"{"a":"acct","s":"s\#(n)","e":\#(until)}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "v1.\(payload).sig"
    }

    /// Takes the token it gave last, or `held`; `skew` is how far this device's clock is ahead of the service's.
    private final class Service: Sendable {
        let state: Locked<(token: String, renewals: Int, renewalStatus: Int, offline: Bool)>
        let http: StubHTTP
        init(_ held: String, clock: TestClock, skew: Int = 0) {
            let state = Locked((token: held, renewals: 0, renewalStatus: 200, offline: false))
            self.state = state
            http = StubHTTP { r in
                if state.withLock({ $0.offline }) { throw Unreachable() }
                if r.url.hasSuffix("/token/refresh") {
                    return state.withLock { s in
                        s.renewals += 1
                        if s.renewalStatus != 200 { return HTTPResponse(s.renewalStatus, "{}") }
                        s.token = TokenExpiryTests.token(clock.now - skew + 60 * 60_000, s.renewals)
                        return HTTPResponse(200, JSON.object(["token": .string(s.token), "refresh": "r2"]).serialized)
                    }
                }
                return state.withLock { r.headers["Authorization"] == "Bearer \($0.token)" } ? HTTPResponse(200, #"{"docs":[]}"#) : HTTPResponse(401, #"{"error":"auth_required"}"#)
            }
        }
        var renewals: Int { state.withLock { $0.renewals } }
    }

    private func account(_ service: Service, _ token: String) -> HarborAccount {
        HarborAccount(store: store, secrets: MemoryStore(["harborToken": token, "harborRefresh": "r1"]), http: service.http, api: "https://harbor.test", now: clock.read)
    }

    @Test func theEndIsReadFromTheToken() {
        #expect(HarborAccount.expiry(of: Self.token(1_700_000_123_456)) == 1_700_000_123_456)
        for other in ["t1", "a.b.c", "v1.!!.sig", ""] { #expect(HarborAccount.expiry(of: other) == nil) }
    }

    @Test func aTokenThatHasRunOutIsRenewedBeforeItIsSent() async throws {
        let old = Self.token(clock.now - 1), service = Service("other", clock: clock)
        let account = account(service, old)
        async let one = account.state(), two = account.state()
        _ = try await (one, two)
        #expect(service.renewals == 1)
        #expect(service.http.sent.map { URL(string: $0.url)!.lastPathComponent } == ["refresh", "state", "state"])
        #expect(!account.ended)
    }

    @Test func aTokenThatStillHoldsIsSentAsItIs() async throws {
        let token = Self.token(clock.now + hour), service = Service(token, clock: clock)
        _ = try await account(service, token).state()
        #expect(service.renewals == 0 && service.http.sent.count == 1)
    }

    @Test func aClockThatIsAheadRenewsNoMoreThanOnceInATokensLife() async throws {
        // Every new token reads as run out already.
        let old = Self.token(clock.now - 2 * hour), service = Service(old, clock: clock, skew: 2 * hour)
        let account = account(service, old)
        for _ in 0..<4 { _ = try await account.state(); clock.advance(10 * 60_000) }
        #expect(service.renewals == 1)
        clock.advance(20 * 60_000)
        _ = try await account.state()
        #expect(service.renewals == 2 && !account.ended)
    }

    @Test func aClockThatIsBehindLeavesItToTheRefusal() async throws {
        let old = Self.token(clock.now + hour), service = Service("other", clock: clock, skew: -2 * hour)
        _ = try await account(service, old).state()
        #expect(service.renewals == 1)
        #expect(service.http.sent.map { URL(string: $0.url)!.lastPathComponent } == ["state", "refresh", "state"])
    }

    @Test func withoutAConnectionTheEarlyRenewalFailsAsTheRequestWould() async {
        let old = Self.token(clock.now - 1), service = Service(old, clock: clock)
        service.state.withLock { $0.offline = true }
        let account = account(service, old)
        await #expect(throws: networkFailure()) { try await account.state() }
        #expect(service.http.sent.count == 1 && account.signedIn && !account.ended)
    }

    @Test func aBusyServiceIsAskedOnceAndCountsOnlyWhereTheTokenIsRefused() async throws {
        let old = Self.token(clock.now - 1), good = Service(old, clock: clock), refusing = Service("other", clock: clock)
        for s in [good, refusing] { s.state.withLock { $0.renewalStatus = 503 } }
        _ = try await account(good, old).state()
        let account = account(refusing, old)
        await #expect(throws: HarborError.self) { try await account.state() }
        #expect(good.renewals == 1 && refusing.renewals == 1 && !account.ended)
    }
}
