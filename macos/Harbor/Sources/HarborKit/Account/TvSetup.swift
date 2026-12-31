import CryptoKit
import Foundation

/// The code a TV shows: where its request waits, and what seals the answer to it (service/src/handover.ts).
public struct TvCode: Hashable, Sendable {
    public let id, code: String

    init(id: String, code: String) { self.id = id; self.code = code }

    /// `harbor://tv/<id>.<code>`, or the address in the TV's code, which is `service`'s own and nobody else's.
    public init?(_ text: String, service: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = [Self.link, "loaf://tv/", "\(service)/tv#"].first(where: { text.lowercased().hasPrefix($0.lowercased()) }) else { return nil }
        let parts = text.dropFirst(start.count).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].wholeMatch(of: /[A-HJ-NP-Z2-9]{10}/) != nil,
              let code = VaultCrypto.normalizeCode(String(parts[1]), length: 8) else { return nil }
        self.init(id: String(parts[0]), code: code)
    }

    /// What the service's page opens the app with.
    public static let link = "harbor://tv/"

    /// The page the phone's own camera would have opened.
    public func page(_ service: String) -> URL? { URL(string: "\(service)/tv#\(id).\(code)") }

    /// As the TV shows it.
    public var shown: String { VaultCrypto.formatCode(code) }
}

/// A TV that asks to be set up, known to be the one that shows this code.
public struct TvAsk: Hashable, Sendable {
    public let code: TvCode
    /// The TV's name.
    public let device: String
    let pub: String
    /// When the service forgets it, in ms.
    let expires: Int
}

/// Setting up a TV from this phone (the page's part in service/src/handover-page.ts): reads what the TV asks, and
/// sends it a session of its own and the vault's key, sealed so that only the TV with that code can open it. The
/// password isn't part of it.
public actor TvSetup {
    public enum Found: Hashable, Sendable {
        case setup(TvAsk)
        /// A TV that asks for something to be typed, or a tracker's sign-in: the service's page does that.
        case page(URL)
    }

    public enum Failure: Error, Hashable, Sendable {
        /// Not from a Loaf TV, or not with this code.
        case foreign
        /// The TV shows another by now.
        case ended
        case unreachable
        /// The service refused, or can't do this.
        case unavailable
    }

    private let harbor: HarborAccount
    private let vault: Vault
    private let http: HTTPClient
    private let now: @Sendable () -> Int
    /// The TV's session. Used again where only the sending failed.
    private var made: SignedSession?
    /// An answer went out and nothing came back: the TV may have it.
    private var unsure = false

    public init(harbor: HarborAccount, vault: Vault, http: HTTPClient = URLSessionHTTP(), now: @escaping @Sendable () -> Int = nowMs) {
        self.harbor = harbor; self.vault = vault; self.http = http; self.now = now
    }

    /// This phone can open the account's saved sign-ins, and so will the TV.
    public static func bringsSignins(_ vault: Vault) async -> Bool { await vault.usableKey() != nil }

    // MARK: What the TV asks

    public func look(_ code: TvCode) async throws(Failure) -> Found {
        let s = try await waiting(code)
        guard let pub = s["pub"]?.text, let said = s["ask"]?.text, let mac = s["mac"]?.text else { throw .unavailable }
        guard await Task.detached(operation: { Self.matches(pub: pub, ask: said, mac: mac, code: code.code) }).value,
              let ask = (try? JSON(parsing: said))?.object else { throw .foreign }
        switch ask["kind"]?.text {
        case "setup":
            let name = (ask["device"]?.text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !name.isEmpty else { throw .unavailable }
            return .setup(TvAsk(code: code, device: String(name.prefix(80)), pub: pub, expires: s["expires"]?.looseInt ?? 0))
        case "text", "signin":
            guard let page = code.page(harbor.api) else { throw .foreign }
            return .page(page)
        default: throw .unavailable
        }
    }

    private func waiting(_ code: TvCode) async throws(Failure) -> JSON.Object {
        let r = try await send(HTTPRequest("GET", address(code)))
        guard let s = r.json?.object else { throw .unavailable }
        return s
    }

    private func address(_ code: TvCode) -> String { "\(harbor.api)/tv/handover/\(code.id)" }

    private func send(_ request: HTTPRequest) async throws(Failure) -> HTTPResponse {
        let r: HTTPResponse
        do { r = try await http.send(request) } catch { throw .unreachable }
        if r.status == 404 { throw .ended }
        guard r.ok else { throw .unavailable }
        return r
    }

    // MARK: The answer

    /// Signs the TV in to `account`, which is the one its owner was shown. Asked for again after a failure it goes on
    /// with what there is, and never leaves a second session behind.
    public func send(_ ask: TvAsk, to account: String) async throws(Failure) {
        if await arrived(ask) { return done() }
        let s = try await session(account)
        let key = await vault.usableKey()
        // Someone else signed in here meanwhile: neither this session nor that key is what was agreed to.
        guard harbor.accountId == account else { await end(); throw .unavailable }
        let answer: JSON.Object = [
            "kind": "session", "token": .string(s.token), "refresh": .string(s.refresh ?? ""), "id": .string(account),
            "username": .string(s.username), "vault": .string(key?.base64EncodedString() ?? ""),
        ]
        guard let sealed = Self.seal(JSON.object(answer).serialized, for: ask.pub, ask.code) else { await end(); throw .unavailable }
        do {
            _ = try await send(.json("POST", "\(address(ask.code))/answer", .object(sealed)))
        } catch {
            if error == .ended { await end() }
            if error == .unreachable { unsure = true }
            throw error
        }
        done()
    }

    /// The person let it be. The TV's session goes, unless the TV has it.
    public func giveUp(_ ask: TvAsk? = nil) async {
        if let ask, await arrived(ask) { return done() }
        await end()
    }

    private func session(_ account: String) async throws(Failure) -> SignedSession {
        if let made {
            if made.id == account { return made }
            await end()
        }
        let s: SignedSession
        do { s = try await harbor.sessionForDevice() } catch {
            // A service from before this has no such address.
            let e = error as? HarborError
            throw e?.status == 0 && e?.code != "unexpected" ? .unreachable : .unavailable
        }
        made = s
        guard s.id == account else { await end(); throw .unavailable }
        return s
    }

    /// Whether an answer that nothing was heard of got there. The TV takes its request back once it has one.
    private func arrived(_ ask: TvAsk) async -> Bool {
        guard unsure, made != nil else { return false }
        do { return try await waiting(ask.code)["answer"]?.object != nil } catch { return error == .ended && now() < ask.expires }
    }

    private func done() { made = nil; unsure = false }

    private func end() async {
        guard let s = made else { return }
        done()
        _ = try? await http.send(.json("POST", "\(harbor.api)/auth/logout", [:], headers: ["Authorization": "Bearer \(s.token)"]))
    }

    // MARK: Sealing

    /// The labels are the page's (PHONE_CRYPTO), and the TV's.
    static func matches(pub: String, ask: String, mac: String, code: String) -> Bool {
        guard let tag = Data(base64Encoded: mac) else { return false }
        let salt = Data(pub.utf8), stretched = VaultCrypto.pbkdf2(Array(code.utf8), salt: Array(salt), rounds: 100_000)
        let key = VaultCrypto.hkdf(stretched, salt: salt, info: "harbor-handover-mac")
        return HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: Data("ask|\(pub)|\(ask)".utf8), using: SymmetricKey(data: key))
    }

    static func key(_ mine: P256.KeyAgreement.PrivateKey, peer: String, _ c: TvCode) -> Data? {
        guard let raw = Data(base64Encoded: peer), let pub = try? P256.KeyAgreement.PublicKey(x963Representation: raw),
              let shared = try? mine.sharedSecretFromKeyAgreement(with: pub) else { return nil }
        return VaultCrypto.hkdf(shared.withUnsafeBytes { Data($0) }, salt: Data((c.id + c.code).utf8), info: "harbor-handover-key")
    }

    /// Nil where the TV's key is none.
    static func seal(_ answer: String, for pub: String, _ c: TvCode, mine: P256.KeyAgreement.PrivateKey = .init(), iv: AES.GCM.Nonce = .init()) -> JSON.Object? {
        guard let key = key(mine, peer: pub, c) else { return nil }
        let own = mine.publicKey.x963Representation.base64EncodedString()
        let s = VaultCrypto.aesSeal(key, Data(answer.utf8), aad: aad(c, tv: pub, phone: own), iv: iv)
        return ["pub": .string(own), "iv": .string(s.iv), "ct": .string(s.ct)]
    }

    static func aad(_ c: TvCode, tv: String, phone: String) -> String { "harbor-handover|\(c.id)|\(tv)|\(phone)" }
}
