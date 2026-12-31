import CryptoKit
import Foundation
import Testing
@testable import HarborKit

/// The keys, the ask and the sealed answer that service, android-tv and this app are all held to.
private struct Vector {
    static let id = "ABCDEFGH23", code = "K7QX4MD2"
    let json: JSON

    init() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../../service/test/tv-setup-vector.json")
        json = try JSON(parsing: Data(contentsOf: file))
    }

    func text(_ k: String) -> String { json[k]!.text! }
    var tv: TvCode { TvCode(id: text("id"), code: text("code")) }

    /// Keys are JWK parts, in base64url.
    func key(_ name: String) throws -> P256.KeyAgreement.PrivateKey {
        var d = json[name]!["d"]!.text!.replacing("-", with: "+").replacing("_", with: "/")
        d += String(repeating: "=", count: (4 - d.count % 4) % 4)
        return try P256.KeyAgreement.PrivateKey(rawRepresentation: #require(Data(base64Encoded: d)))
    }
}

/// The service, with one TV asking and one account signed in on this phone.
private final class FakeTv: Sendable {
    struct State {
        var gone = false, down = false, busy = false, old = false
        /// The next answer arrives, and its receipt is lost.
        var losesReceipt = false
        /// The TV has taken the answer and put its request away.
        var takes = false
        var answers: [JSON] = [], made = 0, ended: [String] = [], account = "acct-1", expires = 2_000_000
        var ask: String?, sent: [String] = []
    }

    let state = Locked(State())
    let vector: Vector
    let store = MemoryStore(), secrets = MemoryStore(), clock = TestClock(1_000_000)
    let harbor: HarborAccount, vault: Vault, setup: TvSetup

    init(holdsKey: Bool = true) throws {
        let vector = try Vector(), state = state
        self.vector = vector
        store.set("acct-1", for: "harborUserId"); store.set("Sam", for: "harborUser")
        secrets.set("t1", for: "harborToken"); secrets.set("s1.r1", for: "harborRefresh")
        if holdsKey { secrets.set(testVaultKey.base64EncodedString(), for: "vaultKey.acct-1") }
        let pub = vector.text("tvPub")
        let http = StubHTTP { r in
            let path = String(r.url.dropFirst("https://harbor.test".count)), body = r.body.flatMap { try? JSON(parsing: $0) }
            state.withLock { $0.sent.append("\(r.method) \(path)") }
            if state.withLock({ $0.down }) { throw Unreachable() }
            func said(_ status: Int, _ o: JSON) -> HTTPResponse { HTTPResponse(status, o.serialized) }
            switch (r.method, path) {
            case ("GET", "/tv/handover/\(Vector.id)"):
                return state.withLock { s in
                    if s.gone { return said(404, ["error": "not_found"]) }
                    let ask = s.ask ?? vector.text("ask")
                    let mac = s.ask == nil ? vector.text("mac") : Self.mac(ask, pub: pub, code: Vector.code)
                    return said(200, ["pub": .string(pub), "ask": .string(ask), "mac": .string(mac), "expires": JSON(s.expires), "answer": s.answers.last ?? .null])
                }
            case ("POST", "/tv/handover/\(Vector.id)/answer"):
                let lost = state.withLock { s -> Bool in
                    if s.gone { return false }
                    s.answers.append(body ?? .null)
                    if s.takes { s.gone = true }
                    return s.losesReceipt
                }
                if lost { state.withLock { $0.losesReceipt = false }; throw Unreachable() }
                return state.withLock { $0.gone && !$0.takes } ? said(404, ["error": "not_found"]) : said(200, ["ok": true])
            case ("POST", "/identity/api/session"):
                return state.withLock { s in
                    if s.old { return said(404, ["error": "not_found"]) }
                    if s.busy { return said(429, ["error": "rate_limited"]) }
                    guard r.headers["Authorization"] == "Bearer t1", body?["refresh"]?.text == "s1.r1" else { return said(401, ["error": "auth_required"]) }
                    s.made += 1
                    return said(201, ["token": .string("tv\(s.made)"), "refresh": .string("tv\(s.made).secret"), "user": ["id": .string(s.account), "username": "Sam"]])
                }
            case ("POST", "/auth/logout"):
                state.withLock { $0.ended.append(r.headers["Authorization"] ?? "") }
                return said(200, ["ok": true])
            default: return said(404, ["error": "not_found"])
            }
        }
        harbor = HarborAccount(store: store, secrets: secrets, http: http, api: "https://harbor.test")
        vault = Vault(store: store, secrets: secrets, harbor: harbor, sync: FakeService())
        setup = TvSetup(harbor: harbor, vault: vault, http: http, now: clock.read)
    }

    static func mac(_ ask: String, pub: String, code: String) -> String {
        let salt = Data(pub.utf8), key = VaultCrypto.hkdf(VaultCrypto.pbkdf2(Array(code.utf8), salt: Array(salt), rounds: 100_000), salt: salt, info: "harbor-handover-mac")
        return VaultCrypto.hmac(key, Data("ask|\(pub)|\(ask)".utf8)).base64EncodedString()
    }

    func asked() async throws -> TvAsk {
        guard case .setup(let ask) = try await setup.look(vector.tv) else { throw Unreachable() }
        return ask
    }

    /// What the TV reads of the last answer.
    func opened() throws -> JSON {
        let a = try #require(state.withLock { $0.answers.last }), pub = a["pub"]!.text!
        let key = try #require(TvSetup.key(vector.key("tvKey"), peer: pub, vector.tv))
        let plain = try #require(VaultCrypto.aesOpen(key, iv: a["iv"]!.text!, ct: a["ct"]!.text!, aad: TvSetup.aad(vector.tv, tv: vector.text("tvPub"), phone: pub)))
        return try JSON(parsing: plain)
    }

    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }
    var ended: [String] { state.withLock { $0.ended } }
    var made: Int { state.withLock { $0.made } }
}

struct TvSetupTests {
    // MARK: The code

    @Test func aTvsCodeIsReadFromItsAddressAndFromTheLink() throws {
        let v = try Vector(), service = "https://harbor.example"
        #expect(TvCode(v.text("url"), service: service) == v.tv)
        #expect(TvCode(v.text("link"), service: service) == v.tv)
        #expect(TvCode("loaf://tv/ABCDEFGH23.K7QX4MD2", service: service) == v.tv)
        #expect(TvCode("HARBOR://TV/ABCDEFGH23.k7qx-4md2\n", service: service) == v.tv)
        #expect(v.tv.shown == "K7QX-4MD2")
        #expect(v.tv.page(service)?.absoluteString == v.text("url"))
    }

    @Test(arguments: [
        "", "https://example.com/tv#ABCDEFGH23.K7QX4MD2", "https://harbor.example.evil.com/tv#ABCDEFGH23.K7QX4MD2", "https://harbor.example/tv",
        "https://harbor.example/tv#ABCDEFGH23", "https://harbor.example/tv#ABCDEFGH23.K7QX4MD", "https://harbor.example/tv#ABCDEFGH23.K7QX4MD0",
        "https://harbor.example/tv#ABCDEFGH2.K7QX4MD2", "https://harbor.example/tv#abcdefgh23.K7QX4MD2", "https://harbor.example/tv#ABCDEFGH23.K7QX4MD2.x",
        "harbor://tv/../x.K7QX4MD2", "harbor://detail/movie/tt1", "WIFI:S:home;P:secret;;",
    ])
    func anythingElseIsNoTvsCode(_ text: String) { #expect(TvCode(text, service: "https://harbor.example") == nil) }

    // MARK: The fixture

    @Test func theAskIsTheOneTheTvSigned() throws {
        let v = try Vector()
        #expect(TvSetup.matches(pub: v.text("tvPub"), ask: v.text("ask"), mac: v.text("mac"), code: v.text("code")))
        #expect(!TvSetup.matches(pub: v.text("tvPub"), ask: v.text("ask"), mac: v.text("mac"), code: "K7QX4MD3"))
        #expect(!TvSetup.matches(pub: v.text("tvPub"), ask: v.text("ask") + " ", mac: v.text("mac"), code: v.text("code")))
        #expect(!TvSetup.matches(pub: v.text("phonePub"), ask: v.text("ask"), mac: v.text("mac"), code: v.text("code")))
    }

    @Test func anAnswerIsSealedAsEveryOtherPhoneSealsIt() throws {
        let v = try Vector(), tv = try v.key("tvKey"), phone = try v.key("phoneKey"), sealed = v.json["sealed"]!
        #expect(tv.publicKey.x963Representation.base64EncodedString() == v.text("tvPub"))
        #expect(phone.publicKey.x963Representation.base64EncodedString() == v.text("phonePub"))
        let key = try #require(TvSetup.key(tv, peer: v.text("phonePub"), v.tv))
        let open = VaultCrypto.aesOpen(key, iv: sealed["iv"]!.text!, ct: sealed["ct"]!.text!, aad: TvSetup.aad(v.tv, tv: v.text("tvPub"), phone: v.text("phonePub")))
        #expect(open.map { String(decoding: $0, as: UTF8.self) } == v.text("answer"))
        let iv = try AES.GCM.Nonce(data: #require(Data(base64Encoded: sealed["iv"]!.text!)))
        #expect(TvSetup.seal(v.text("answer"), for: v.text("tvPub"), v.tv, mine: phone, iv: iv).map(JSON.object) == sealed)
        #expect(TvSetup.seal("{}", for: "AAAA", v.tv) == nil)
    }

    // MARK: What the TV asks

    @Test func aTvIsShownByItsName() async throws {
        let tv = try FakeTv()
        #expect(try await tv.asked().device == "Living room TV")
        tv.set { $0.ask = #"{"kind":"setup","title":"","hint":"","device":"  Den\n\n TV "}"# }
        #expect(try await tv.asked().device == "Den TV")
        #expect(tv.made == 0, "nothing goes out before somebody said yes")
    }

    @Test func aTvThatAsksForSomethingElseGetsThePage() async throws {
        let tv = try FakeTv()
        for ask in [#"{"kind":"text","title":"Key","hint":"","fields":[{"key":"k","label":"Key"}]}"#, #"{"kind":"signin","title":"MAL","hint":"","service":"mal"}"#] {
            tv.set { $0.ask = ask }
            #expect(try await tv.setup.look(tv.vector.tv) == .page(URL(string: "https://harbor.test/tv#ABCDEFGH23.K7QX4MD2")!))
        }
        for ask in [#"{"kind":"next","title":"","hint":""}"#, #"{"kind":"setup","title":"","hint":""}"#, "[]"] {
            tv.set { $0.ask = ask }
            await #expect(throws: ask == "[]" ? TvSetup.Failure.foreign : .unavailable) { try await tv.setup.look(tv.vector.tv) }
        }
    }

    @Test func whyATvCantBeReadIsTold() async throws {
        let tv = try FakeTv()
        await #expect(throws: TvSetup.Failure.foreign) { try await tv.setup.look(TvCode(id: Vector.id, code: "K7QX4MD3")) }
        tv.set { $0.gone = true }
        await #expect(throws: TvSetup.Failure.ended) { try await tv.setup.look(tv.vector.tv) }
        tv.set { $0.down = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.look(tv.vector.tv) }
    }

    // MARK: The answer

    @Test func theTvGetsASessionOfItsOwnAndTheKey() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        #expect(await TvSetup.bringsSignins(tv.vault))
        try await tv.setup.send(ask, to: "acct-1")
        #expect(try tv.opened() == ["kind": "session", "token": "tv1", "refresh": "tv1.secret", "id": "acct-1", "username": "Sam", "vault": .string(testVaultKey.base64EncodedString())])
        // This phone's stays as it was, and the TV's isn't taken back when the page is closed.
        #expect(tv.secrets.string("harborToken") == "t1" && tv.secrets.string("harborRefresh") == "s1.r1")
        await tv.setup.giveUp(ask)
        #expect(tv.ended.isEmpty)
    }

    @Test func withoutTheKeyTheTvIsSignedInAllTheSame() async throws {
        let tv = try FakeTv(holdsKey: false)
        #expect(await !TvSetup.bringsSignins(tv.vault))
        try await tv.setup.send(tv.asked(), to: "acct-1")
        #expect(try tv.opened()["vault"] == "" && tv.opened()["token"] == "tv1")
    }

    @Test func theSameSessionGoesOutAgainWhereOnlyTheSendingFailed() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        // Made, and then the connection goes.
        tv.set { $0.losesReceipt = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.send(ask, to: "acct-1") }
        // It never got there after all.
        tv.set { $0.answers = [] }
        try await tv.setup.send(ask, to: "acct-1")
        #expect(tv.made == 1 && tv.ended.isEmpty)
        #expect(try tv.opened()["token"] == "tv1")
    }

    @Test func anAnswerThatArrivedIsntSentTwice() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        tv.set { $0.losesReceipt = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.send(ask, to: "acct-1") }
        try await tv.setup.send(ask, to: "acct-1")
        #expect(tv.state.withLock { $0.answers.count } == 1)
    }

    /// The TV signed in with what it was sent, though this phone never heard so: that is not taken from it again.
    @Test func aTvThatHasItsSessionKeepsIt() async throws {
        for again in [true, false] {
            let tv = try FakeTv(), ask = try await tv.asked()
            tv.set { $0.losesReceipt = true; $0.takes = true }
            await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.send(ask, to: "acct-1") }
            if again { try await tv.setup.send(ask, to: "acct-1") } else { await tv.setup.giveUp(ask) }
            #expect(tv.made == 1 && tv.ended.isEmpty)
        }
    }

    @Test func aSessionNobodyGotIsEnded() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        tv.set { $0.losesReceipt = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.send(ask, to: "acct-1") }
        tv.set { $0.answers = [] }
        await tv.setup.giveUp(ask)
        #expect(tv.ended == ["Bearer tv1"])
        await tv.setup.giveUp(ask)
        #expect(tv.ended.count == 1)
    }

    @Test func aCodeThatEndsInBetweenLeavesNoSession() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        tv.set { $0.gone = true }
        await #expect(throws: TvSetup.Failure.ended) { try await tv.setup.send(ask, to: "acct-1") }
        #expect(tv.made == 1 && tv.ended == ["Bearer tv1"])
        // Lost on the way, and by the time it is tried again the code is over: the TV never had it.
        let late = try FakeTv(), other = try await late.asked()
        late.set { $0.losesReceipt = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await late.setup.send(other, to: "acct-1") }
        late.set { $0.gone = true }
        late.clock.advance(2_000_000)
        await #expect(throws: TvSetup.Failure.ended) { try await late.setup.send(other, to: "acct-1") }
        #expect(late.ended == ["Bearer tv1"])
    }

    @Test func whyATvCantBeSetUpIsTold() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        tv.set { $0.busy = true }
        await #expect(throws: TvSetup.Failure.unavailable) { try await tv.setup.send(ask, to: "acct-1") }
        tv.set { $0.busy = false; $0.old = true }
        await #expect(throws: TvSetup.Failure.unavailable) { try await tv.setup.send(ask, to: "acct-1") }
        tv.set { $0.old = false; $0.down = true }
        await #expect(throws: TvSetup.Failure.unreachable) { try await tv.setup.send(ask, to: "acct-1") }
        #expect(tv.made == 0 && tv.ended.isEmpty && tv.state.withLock { $0.answers.isEmpty })
    }

    @Test func nobodyElsesAccountGoesToTheTv() async throws {
        let tv = try FakeTv(), ask = try await tv.asked()
        await #expect(throws: TvSetup.Failure.unavailable) { try await tv.setup.send(ask, to: "acct-2") }
        #expect(tv.ended == ["Bearer tv1"] && tv.state.withLock { $0.answers.isEmpty })
    }

    // MARK: The session

    /// An hour old, the token is renewed first, and what proves this device is the new secret.
    @Test func aRenewedSecretIsTheOneThatGoesAlong() async throws {
        let refreshes = Locked<[String]>([])
        let http = StubHTTP { r in
            let sent = r.body.flatMap { try? JSON(parsing: $0) }?["refresh"]?.text ?? ""
            if r.url.hasSuffix("/token/refresh") { return HTTPResponse(200, #"{"token":"t2","refresh":"s1.r2"}"#) }
            refreshes.withLock { $0.append(sent) }
            guard r.headers["Authorization"] == "Bearer t2" else { return HTTPResponse(401, #"{"error":"auth_required"}"#) }
            return HTTPResponse(201, #"{"token":"n","refresh":"s2.r1","user":{"id":"acct-1","username":"Sam"}}"#)
        }
        let store = MemoryStore(), secrets = MemoryStore()
        store.set("acct-1", for: "harborUserId"); store.set("Sam", for: "harborUser")
        secrets.set("t1", for: "harborToken"); secrets.set("s1.r1", for: "harborRefresh")
        let account = HarborAccount(store: store, secrets: secrets, http: http, api: "https://harbor.test")
        #expect(try await account.sessionForDevice() == SignedSession(token: "n", refresh: "s2.r1", id: "acct-1", username: "Sam"))
        #expect(refreshes.withLock { $0 } == ["s1.r1", "s1.r2"])
        #expect(secrets.string("harborToken") == "t2" && !account.ended)
    }
}
