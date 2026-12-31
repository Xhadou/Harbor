import Foundation
import Synchronization

/// The fork's service: Harbor accounts, the vault's sync sections, and the phone handover.
public let harborService = "https://harbor-service.foreverwillin1.workers.dev"
/// The same service's films and shows, kept near whoever asks (service/pages).
public let harborTitles = "https://harbor-titles.pages.dev"

/// The session a renewal answered with.
public struct Renewed: Sendable, Equatable {
    public let token: String
    public let refresh: String
}

/// Asks `send` (the HTTP call: status and body for a request body, throwing `Unreachable` when the
/// server can't be reached) to trade `refresh` for a new session. Nil when the server refused it
/// for good; a network failure or a busy server throws a retryable `HarborError`, and neither is a
/// refusal. The server may rotate the secret; when it does not send a new one the old stays.
public func requestRenewal(_ refresh: String, send: (String) async throws -> (Int, String)) async throws -> Renewed? {
    let body = JSON.object(["refresh": .string(refresh)]).serialized
    let code: Int, text: String
    do {
        (code, text) = try await send(body)
    } catch is Unreachable {
        throw networkFailure()
    }
    if !(200...299).contains(code) {
        let failure = apiFailure(code, text)
        if failure.retryable { throw failure }
        return nil
    }
    guard let d = (try? JSON(parsing: text))?.object, let t = d["token"]?.text else { throw unexpectedAnswer() }
    return Renewed(token: t, refresh: d["refresh"]?.text ?? refresh)
}

/// Runs `post` without the password, and again with it only for an account made before passwords
/// stayed on the device, which the server can check in no other way.
public func withPasswordUpgrade<T>(_ post: (Bool) async throws -> T) async throws -> T {
    do {
        return try await post(false)
    } catch let e as HarborError where e.code == "password_upgrade" {
        return try await post(true)
    }
}

private func keyOf(_ d: JSON) -> String { d["key"]?.text ?? "" }

/// Every document on the account from `fetch` (a base URL's `/sync/v1/state` docs): the roster
/// from `api`, the sections `isOwn` names from `ownSync`. One request when both are one server.
public func fetchState(
    api: String, ownSync: String, isOwn: @escaping @Sendable (String) -> Bool, fetch: @escaping @Sendable (String) async throws -> [JSON]
) async throws -> [JSON] {
    func bare(_ s: String) -> String { String(s.reversed().drop { $0 == "/" }.reversed()) }
    if bare(api) == bare(ownSync) { return try await fetch(api) }
    async let harbor = fetch(api)
    async let own = fetch(ownSync)
    return try await harbor.filter { !isOwn(keyOf($0)) } + own.filter { isOwn(keyOf($0)) }
}

/// The service's documents as the vault and the device list read and write them; a test hands in its own.
public protocol SyncDocs: Sendable {
    func state() async throws -> [JSON]
    /// Nil when taken; otherwise the server's current document, written on a stale revision.
    func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object?
}

/// Harbor's account server: the same sign-in and `profiles` roster the Mac app uses (Profiles.kt
/// `HarborAccount`). The password never leaves this Mac; the server is sent what it proves.
/// The session's token and refresh secret are kept in `secrets` (the keychain); the rest in `store`.
public actor HarborAccount: SyncDocs {
    private let store: Store
    private let secrets: Store
    private let http: HTTPClient
    public nonisolated let api: String
    /// The fork's own sync service (service/): the sections upstream's server won't store, the same
    /// protocol and the same Harbor sign-in. Mirrors own-backend.ts on the Mac.
    private let ownSync: String
    private let renewals: Renewals
    private let now: @Sendable () -> Int
    /// Where the React edition finds this session; nil wherever there is none beside this app.
    public nonisolated let shared: SharedSession?
    /// Read by every request, written by sign-in and by a renewal that `Renewals.commitIf` lets store.
    private let session = Locked<(token: String?, refresh: String?)>((nil, nil))
    private var onEndedChange: (@Sendable (Bool) -> Void)?

    static let ownSections: Set<String> = [
        "library", "vault", "sealed.library", "sealed.watching", "sealed.watched", "vaultkeys", "vaultlink", "devices", "sealed.watchedby",
    ]
    static func isOwn(_ key: String) -> Bool { ownSections.contains(key.substringAfterLast(":")) }
    private static let roster = "account:profiles"
    private static let vaultKeys = "account:vaultkeys"
    private static let leaving = "harborLeaving"
    static let knownKey = "harborKnown"
    private static let endedUser = "harborEndedUser"
    /// When the token that is held arrived, by this device's clock; absent where nobody knows.
    static let tokenAt = "harborTokenAt"
    /// How long a token is good for (service/src/auth.ts ACCESS_MS), and how long before its end it counts as over.
    private static let tokenLifetime = 60 * 60_000, tokenMargin = 10_000
    private static let userAgent = "Mozilla/5.0 (Macintosh) Harbor"

    public init(store: Store, secrets: Store, http: HTTPClient = URLSessionHTTP(), api: String = harborService, ownSync: String? = nil,
                shared: SharedSession? = nil, now: @escaping @Sendable () -> Int = nowMs) {
        self.shared = shared
        self.store = store
        self.secrets = secrets
        self.http = http
        self.api = api
        self.ownSync = ownSync ?? api
        session.withLock { $0 = (secrets.string("harborToken"), secrets.string("harborRefresh")) }
        renewals = Renewals(now: now)
        self.now = now
    }

    private var renewalsWired = false

    private func renewalsReady() async {
        if renewalsWired { return }
        renewalsWired = true
        await renewals.setRenew { [weak self] started in
            guard let self else { return false }
            return try await self.renew(started)
        }
    }

    public nonisolated var signedIn: Bool { session.withLock { $0.token } != nil }

    /// Harbor refused this session and renewing it failed: what the app shows is its last copy, and
    /// nothing new comes in until someone signs in again. Kept across launches; a sign-in or
    /// sign-out clears it.
    public nonisolated var ended: Bool { store.string("harborEnded") == "true" }

    /// Whether an account has been signed in on this Mac; nil before the first.
    /// False once that account was deleted here.
    public nonisolated var known: Bool? { accountId != nil ? true : store.string(Self.knownKey).map { $0 == "true" } }

    /// Whose sign-in was ended by something other than a sign-out here; nobody has signed in or out since.
    public nonisolated var endedUsername: String? { ended ? username : store.string(Self.endedUser) }

    /// Told of every change to `ended`.
    public func observeEnded(_ f: @escaping @Sendable (Bool) -> Void) { onEndedChange = f }

    private func setEnded(_ value: Bool) {
        if ended == value { return }
        if value { store.set("true", for: "harborEnded") } else { store.remove("harborEnded") }
        onEndedChange?(value)
    }

    public nonisolated var username: String? { store.string("harborUser") }
    /// The account's id: the vault binds everything it seals to it.
    public nonisolated var accountId: String? { store.string("harborUserId") }

    private func post(_ path: String, _ body: JSON) async throws -> HTTPResponse {
        do {
            return try await http.send(.json("POST", "\(api)\(path)", body, headers: ["User-Agent": Self.userAgent]))
        } catch is Unreachable {
            throw networkFailure()
        }
    }

    private static func derive(_ username: String, _ password: String) async -> PasswordKeys {
        await Task.detached { PasswordKeys(username: username, password: password) }.value
    }

    /// Sends what `password` proves, and what it unlocks the vault with stays here (password-keys.ts
    /// `sendPassword`). The password itself goes only for an account made before passwords stayed on
    /// the device: once, to move it over.
    private func prove(_ path: String, _ username: String, _ password: String, _ more: JSON.Object = [:]) async throws -> (answer: JSON.Object, wrapKey: Data) {
        let keys = await Self.derive(username, password)
        var body = more
        body["username"] = .string(username)
        body["authKey"] = .string(keys.authKey)
        var r = try await post(path, .object(body))
        if r.json?["token"]?.text == nil, apiFailure(r.status, r.text).code == "password_upgrade" {
            body["password"] = .string(password)
            r = try await post(path, .object(body))
        }
        return (try await keepSession(r, username: username), keys.wrapKey)
    }

    /// Returns what the password unlocks the vault with; the password itself stays here.
    public func signIn(username: String, password: String) async throws -> Data {
        try await prove("/identity/api/login", username, password).wrapKey
    }

    /// The session a sign-in or sign-up answered with; returns the answer, or throws its failure.
    private func keepSession(_ r: HTTPResponse, username: String) async throws -> JSON.Object {
        guard let d = r.json?.object, let t = d["token"]?.text else { throw apiFailure(r.status, r.text) }
        await adopt(SignedSession(token: t, refresh: d["refresh"]?.text, id: d["user"]?.object?["id"]?.text, username: d["user"]?.object?["username"]?.text ?? username))
        return d
    }

    /// A sign-in made elsewhere (`Arrival`) becomes this one's.
    public func adopt(_ s: SignedSession) async {
        // Reset first: a renewal still on its way for the earlier session must not store over this one.
        await renewals.reset()
        answered = [:]
        session.withLock { $0 = (s.token, s.refresh) }
        setEnded(false)
        Self.put(s, store, secrets)
        store.set(String(now()), for: Self.tokenAt)
        shared?.write()
    }

    /// The session that is on, to be handed to another `HarborAccount`.
    public nonisolated var signed: SignedSession? {
        let (token, refresh) = session.withLock { ($0.token, $0.refresh) }
        return token.map { SignedSession(token: $0, refresh: refresh, id: accountId, username: username ?? "") }
    }

    static func put(_ s: SignedSession, _ store: Store, _ secrets: Store) {
        store.remove(endedUser)
        store.remove(tokenAt)
        store.set("true", for: knownKey)
        secrets.set(s.token, for: "harborToken")
        if let refresh = s.refresh { secrets.set(refresh, for: "harborRefresh") } else { secrets.remove("harborRefresh") }
        store.set(s.username, for: "harborUser")
        if let id = s.id { store.set(id, for: "harborUserId") } else { store.remove("harborUserId") }
        if let key = s.wrapKey, let id = s.id { secrets.set(key, for: Vault.passwordKeyName(id)) }
    }

    /// One the React edition had renewed or made since: whatever had happened to the one before is over.
    static func take(_ s: SignedSession, _ store: Store, _ secrets: Store) {
        for k in [leaving, "harborEnded"] { store.remove(k) }
        put(s, store, secrets)
    }

    /// Nothing of a session stays; what the account keeps here isn't touched.
    static func forgetSession(_ store: Store, _ secrets: Store) {
        for k in [leaving, "harborUser", "harborUserId", "harborEnded", endedUser, tokenAt, "roster"] { store.remove(k) }
        for k in ["harborToken", "harborRefresh"] { secrets.remove(k) }
    }

    /// A new account, and what its password locks the vault key with.
    public struct Registered: Sendable {
        public let wrapKey: Data
        public let recoveryCode: String?
    }

    /// Makes an account and signs in to it, as identity.ts `registerIdentity` does: the server is
    /// sent what the password proves, never the password.
    public func register(username: String, password: String) async throws -> Registered {
        let (d, wrapKey) = try await prove("/identity/api/register", username, password)
        return Registered(wrapKey: wrapKey, recoveryCode: d["recoveryCode"]?.text)
    }

    /// A new password for an account whose old one is forgotten, proved by the recovery key given at
    /// sign-up. Signs in here and out everywhere else; the key is used up and a new one comes back.
    public func recover(username: String, recoveryKey: String, password: String) async throws -> Registered {
        let (d, wrapKey) = try await prove("/identity/api/recover", username, password, ["recoveryCode": .string(recoveryKey)])
        return Registered(wrapKey: wrapKey, recoveryCode: d["recoveryCode"]?.text)
    }

    /// Sends the account's first `vaultkeys` document; false when the account already has one.
    public func createVaultKeys(_ doc: JSON.Object) async throws -> Bool {
        try await push(Self.vaultKeys, baseRev: 0, value: .object(doc)) == nil
    }

    /// Applies `edit` to the roster (an empty one when the account has none yet) and sends it, again
    /// on a conflict. Nil when `edit` refused it (the profile has gone meanwhile); otherwise the
    /// roster as sent.
    public func editRoster(_ edit: @Sendable (JSON.Object) -> JSON.Object?) async throws -> [Profile]? {
        var current = try await state().first { keyOf($0) == Self.roster }?.object
        for _ in 0..<4 {
            let rev = current?["rev"]?.text?.toLong ?? 0
            guard let doc = edit(current?["value"]?.object ?? JSON.Object()) else { return nil }
            current = try await push(Self.roster, baseRev: rev, value: .object(doc))
            if current == nil {
                let list = parseRoster(.object(doc))
                store.set(encodeRoster(list), for: "roster")
                return list
            }
        }
        throw keptRefusing()
    }

    /// Deletes the account and everything the service keeps for it. The password is asked for again
    /// and, as at sign-in, stays here; the caller signs this Mac out.
    public func deleteAccount(password: String) async throws {
        guard let name = username else { throw unexpectedAnswer() }
        let keys = await Self.derive(name, password)
        // withPasswordUpgrade, kept on this actor.
        func send(_ sendPassword: Bool) async throws {
            var body: JSON.Object = ["authKey": .string(keys.authKey)]
            if sendPassword { body["password"] = .string(password) }
            _ = try await authed("\(api)/auth/delete-account", .object(body))
        }
        do {
            try await send(false)
        } catch let e as HarborError where e.code == "password_upgrade" {
            try await send(true)
        }
    }

    /// A sign-out has begun that still tells the account's other devices; `signOut` completes it.
    public func beginSignOut() { store.set("true", for: Self.leaving) }

    /// The app was closed before a sign-out was through: it is completed now.
    public func finishSignOut() async { if store.string(Self.leaving) == "true" { await signOut() } }

    /// Forgets the session here at once; the service is told to end it too, without holding anyone up.
    /// `asked`: by whoever sits here, rather than by Harbor or another device. `deleted`: the account is gone.
    public func signOut(asked: Bool = true, deleted: Bool = false) async {
        if let name = username, !asked, !deleted { store.set(name, for: Self.endedUser) } else { store.remove(Self.endedUser) }
        store.set(deleted ? "false" : "true", for: Self.knownKey)
        await renewals.reset()
        answered = [:]
        let token = session.withLock { s in defer { s = (nil, nil) }; return s.token }
        setEnded(false)
        for k in [Self.leaving, "harborUser", "harborUserId", Self.tokenAt, "roster"] { store.remove(k) }
        for k in ["harborToken", "harborRefresh"] { secrets.remove(k) }
        shared?.write()
        guard let token else { return }
        let request = HTTPRequest.json("POST", "\(api)/auth/logout", [:], headers: ["User-Agent": Self.userAgent, "Authorization": "Bearer \(token)"])
        Task.detached { [http] in _ = try? await http.send(request) }
    }

    /// Trades the refresh secret for a new token. False when the server refused it for good (the
    /// session is over) or when the session changed meanwhile; a failure to reach the server, or a
    /// busy one, throws a retryable `HarborError` and leaves the session as it was. So does a locked
    /// phone: the secret is good for one trade, and what comes back for it couldn't be kept.
    private func renew(_ started: Int) async throws -> Bool {
        guard let r = session.withLock({ $0.refresh }) else { return false }
        guard secrets.keeps else { throw phoneLocked() }
        let http = self.http, url = "\(api)/identity/api/token/refresh"
        guard let renewed = try await requestRenewal(r, send: { body in
            let a = try await http.send(HTTPRequest("POST", url, headers: ["Content-Type": "application/json; charset=utf-8"], body: Data(body.utf8)))
            return (a.status, a.text)
        }) else { return false }
        let session = self.session, secrets = self.secrets, shared = self.shared, store = self.store, at = now()
        return await renewals.commitIf(started) {
            store.set(String(at), for: Self.tokenAt)
            session.withLock { $0 = (renewed.token, renewed.refresh) }
            secrets.set(renewed.token, for: "harborToken")
            secrets.set(renewed.refresh, for: "harborRefresh")
            shared?.write()
        }
    }

    func authed(_ url: String, _ json: JSON? = nil, method: String = "POST", form: (type: String, body: Data)? = nil) async throws -> String {
        let r = try await signed { bearer in
            if let form { return HTTPRequest("POST", url, headers: ["Authorization": bearer, "Content-Type": form.type], body: form.body) }
            return json.map { .json(method, url, $0, headers: ["Authorization": bearer]) } ?? HTTPRequest("GET", url, headers: ["Authorization": bearer])
        }
        guard r.ok else { throw apiFailure(r.status, r.text) }
        return r.text
    }

    /// Profiles, friends and what they send each other; the answer whatever its status is.
    func social(_ method: String, _ path: String, body: Data? = nil, type: String = "application/json") async throws -> HTTPResponse {
        let url = "\(api)/themes/api/social\(path)"
        return try await signed { bearer in
            var headers = ["Authorization": bearer, "Accept": "application/json"]
            if body != nil { headers["Content-Type"] = type }
            return HTTPRequest(method, url, headers: headers, body: body)
        }
    }

    /// When the token says it runs out, in milliseconds; nil for one that doesn't say (service/src/auth.ts `accessToken`).
    static func expiry(of token: String) -> Int? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "v1" else { return nil }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        return Data(base64Encoded: payload).flatMap { try? JSON(parsing: $0) }?["e"]?.millis
    }

    /// Renews a token that has run out before it is sent only to be refused. This device's clock may be wrong: one
    /// that is behind leaves it to the refusal, and one that is ahead renews no sooner than a token's lifetime after
    /// the last one arrived.
    private func renewAhead() async throws {
        // Read before the token: a renewal that ends in between then counts, and isn't made twice.
        let began = await renewals.generation
        guard let token = session.withLock({ $0.token }), let until = Self.expiry(of: token), until <= now() + Self.tokenMargin else { return }
        if let at = store.string(Self.tokenAt).flatMap(Int.init), now() - at < Self.tokenLifetime - Self.tokenMargin { return }
        _ = try await renewals.after401(began)
    }

    /// A call with the account's own token, renewed first where it has run out, and made again once where it was refused.
    private func signed(_ request: (_ bearer: String) -> HTTPRequest) async throws -> HTTPResponse {
        await renewalsReady()
        func once() async throws -> HTTPResponse { try await http.send(request("Bearer \(session.withLock { $0.token } ?? "null")")) }
        do {
            let epoch = await renewals.epoch
            // Without a connection nothing else would get through either. Any other failure counts only if the
            // token is then refused: by this device's clock alone it is not known to be over.
            var held: Error?
            do { try await renewAhead() } catch let e as HarborError where e.code == "network" { throw e } catch { held = error }
            let began = await renewals.generation
            var r = try await once()
            if r.status == 401, let held, await renewals.generation == began { throw held }
            if r.status == 401, try await renewals.after401(began) { r = try await once() }
            // Still refused, and no sign-in or sign-out came meanwhile: this session is over.
            if r.status == 401, await renewals.epoch == epoch { setEnded(true) } else if r.ok { setEnded(false) }
            return r
        } catch is Unreachable {
            throw networkFailure()
        }
    }

    /// A new session on this account, for a device its owner signs in from here (service/src/auth.ts `sessionForDevice`).
    /// The token alone isn't enough: this device's refresh secret goes along. Its own session stays as it is.
    public func sessionForDevice() async throws -> SignedSession {
        guard let name = username, session.withLock({ $0.refresh }) != nil else { throw apiFailure(401, "") }
        // Read anew for a second try: a renewal in between replaced it.
        let r = try await signed { bearer in
            let refresh = session.withLock { $0.refresh } ?? ""
            return .json("POST", "\(api)/identity/api/session", ["refresh": .string(refresh)], headers: ["User-Agent": Self.userAgent, "Authorization": bearer])
        }
        guard r.ok else { throw apiFailure(r.status, r.text) }
        guard let d = r.json?.object, let token = d["token"]?.text, let refresh = d["refresh"]?.text, let id = d["user"]?["id"]?.text else { throw unexpectedAnswer() }
        return SignedSession(token: token, refresh: refresh, id: id, username: d["user"]?["username"]?.text ?? name)
    }

    /// Every document on the account: the roster from Harbor, the vault's from the own service.
    /// Both or neither: half a state would read as "the account has no vault".
    public func state() async throws -> [JSON] {
        try await fetchState(api: api, ownSync: ownSync, isOwn: Self.isOwn) { [self] base in try await documents(base) }
    }

    /// All of an account's documents, and the service's count of its changes they go with.
    private struct Answered { let account: String, changes: Int, docs: [JSON] }

    /// The last whole answer of each server, in memory only: the next pull asks whether anything changed since.
    private var answered: [String: Answered] = [:]

    private func documents(_ base: String) async throws -> [JSON] {
        func ask(_ since: Int?) async throws -> JSON? {
            let text = try await authed("\(base)/sync/v1/state\(since.map { "?since=\($0)" } ?? "")")
            return try? JSON(parsing: text)
        }
        let account = accountId, had = answered[base].flatMap { $0.account == account ? $0 : nil }
        var answer = try await ask(had?.changes)
        if let had, answer?["unchanged"]?.text == "true" {
            if accountId == account, answer?["changes"]?.looseInt == had.changes { return had.docs }
            answer = try await ask(nil)
        }
        guard let docs = answer?["docs"]?.array else { throw unexpectedAnswer() }
        // Someone else may have signed in meanwhile. A service that doesn't count is asked for everything each time.
        if let account, accountId == account, let changes = answer?["changes"]?.looseInt { answered[base] = Answered(account: account, changes: changes, docs: docs) } else { answered[base] = nil }
        return docs
    }

    /// One write. Nil when it was taken; otherwise the server's current document, which the caller
    /// merges with and writes again (the server refuses a write on a stale revision).
    public func push(_ key: String, baseRev: Int, value: JSON?) async throws -> JSON.Object? {
        var write: JSON.Object = ["key": .string(key), "baseRev": JSON(baseRev)]
        if let value { write["value"] = value } else { write["clear"] = true }
        let base = Self.isOwn(key) ? ownSync : api
        let text = try await authed("\(base)/sync/v1/push", ["writes": [.object(write)]])
        guard let result = (try? JSON(parsing: text))?["results"]?[0]?.object else { throw unexpectedAnswer() }
        if result["ok"]?.text == "true" { return nil }
        guard let current = result["current"]?.object else { throw unexpectedAnswer() }
        return current
    }

    public nonisolated func removed(_ docs: [JSON]) -> Set<String> {
        removedProfiles(docs.first { keyOf($0) == Self.roster }?["value"])
    }

    /// The household's profiles from a fresh `state`; the last good copy is kept for offline launches.
    public nonisolated func roster(_ docs: [JSON]) -> [Profile] {
        let list = parseRoster(docs.first { keyOf($0) == Self.roster }?["value"])
        store.set(encodeRoster(list), for: "roster")
        return list
    }

    /// Why a change to the roster couldn't be made.
    public struct RosterRefused: Error, Sendable { public let reason: String }

    /// Points profile `syncId` at the Stremio login of `shareWith` (a syncId), or its own when nil,
    /// as the Mac's profile editor does. Only that profile changes, stamped now, so every device
    /// adopts it. Returns the roster as sent.
    public func setShareWith(_ syncId: String, _ shareWith: String?, now: @Sendable () -> Int = nowMs) async throws -> [Profile] {
        guard var current = try await state().first(where: { keyOf($0) == Self.roster })?.object else {
            throw RosterRefused(reason: "The account has no profiles yet")
        }
        for _ in 0..<4 {
            let rev = current["rev"]?.text?.toLong ?? 0
            guard let value = current["value"]?.object else { throw unexpectedAnswer() }
            guard let doc = withShare(value, syncId: syncId, shareWith: shareWith, now: now()) else {
                throw RosterRefused(reason: "This profile is no longer on the account")
            }
            guard let next = try await push(Self.roster, baseRev: rev, value: .object(doc)) else {
                let list = parseRoster(.object(doc))
                store.set(encodeRoster(list), for: "roster")
                return list
            }
            current = next
        }
        throw keptRefusing()
    }

    public nonisolated func cachedRoster() -> [Profile] {
        parseRoster(store.string("roster").flatMap { try? JSON(parsing: $0) })
    }
}
