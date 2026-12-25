import Foundation

// Trakt and Simkl, connected here with a code shown on screen (as the Mac's Settings do) and told
// what's playing (the Mac's scrobble-hook.ts); MyAnimeList and AniList arrive from another device
// or a browser sign-in, and are told an anime's episode progress (AnimeLists). Each profile uses
// its own or the primary's (see Trackers). Tokens never go in a log. (Trackers.kt)

/// `anime`: signed in to through a browser, and given list progress rather than scrobbles.
public enum Tracker: String, CaseIterable, Sendable {
    case trakt, simkl, mal, aniList

    public var label: String {
        switch self {
        case .trakt: "Trakt"
        case .simkl: "Simkl"
        case .mal: "MyAnimeList"
        case .aniList: "AniList"
        }
    }

    public var site: String {
        switch self {
        case .trakt: "auth.trakt.tv/activate"
        case .simkl: "simkl.com/pin"
        case .mal: "myanimelist.net"
        case .aniList: "anilist.co"
        }
    }

    /// The Mac's storage key for the sign-in, which the vault carries under the same name.
    public var key: String { "harbor.\(name).session.v1" }

    public var anime: Bool { self == .mal || self == .aniList }

    /// `name.lowercase()` in the TV app: "trakt", "simkl", "mal", "anilist".
    public var name: String { rawValue.lowercased() }
}

public struct TrackerSession: Hashable, Sendable {
    public var access: String
    public var refresh: String?
    public var expiresAt: Int
    public var username: String?
    /// AniList's account id, which its stored shape carries.
    public var userId: Int?

    public init(access: String, refresh: String? = nil, expiresAt: Int = 0, username: String? = nil, userId: Int? = nil) {
        self.access = access; self.refresh = refresh; self.expiresAt = expiresAt; self.username = username; self.userId = userId
    }
}

/// This fork's own Trakt app (src/lib/trakt/config.ts has the same). It has no secret.
public let traktClientId = "CQlkYr2ZizfUEaa4MAnW_dGxMbtwG_Vhwbr8UwN66FQ"

/// This fork's own Simkl app (src/lib/simkl/config.ts has the same). It has no secret.
public let simklClientId = "ab7b56df643be93916033e3d14b8a18ef4a1615fbce7d6fa114382536e46215c"

/// The Mac's stored shapes (trakt/, simkl/, mal/ and anilist/session.ts); Trakt's times in
/// seconds, MyAnimeList's and AniList's in ms.
public enum MacSession {
    public static func encode(_ t: Tracker, _ s: TrackerSession, nowMs: Int = HarborKit.nowMs(), malApp: String) -> String {
        let o: JSON.Object
        switch t {
        case .trakt:
            o = [
                "app": .string(traktClientId), "accessToken": .string(s.access), "refreshToken": .string(s.refresh ?? ""),
                "createdAt": JSON(nowMs / 1000), "expiresIn": JSON(max((s.expiresAt - nowMs) / 1000, 0)), "username": JSON(s.username),
            ]
        case .simkl:
            o = [
                "app": .string(simklClientId), "accessToken": .string(s.access), "refreshToken": .string(s.refresh ?? ""),
                "expiresAt": JSON(s.expiresAt), "username": JSON(s.username),
            ]
        case .mal:
            o = [
                "app": .string(malApp), "accessToken": .string(s.access), "refreshToken": .string(s.refresh ?? ""),
                "createdAt": JSON(nowMs), "expiresAt": JSON(s.expiresAt), "userName": .string(s.username ?? "unknown"),
            ]
        case .aniList:
            o = [
                "accessToken": .string(s.access), "createdAt": JSON(nowMs), "expiresAt": JSON(s.expiresAt),
                "userId": JSON(s.userId ?? 0), "userName": .string(s.username ?? "unknown"),
            ]
        }
        return JSON.object(o).serialized
    }

    public static func decode(_ t: Tracker, _ value: String, malApp: String) -> TrackerSession? {
        guard let o = (try? JSON(parsing: value))?.object else { return nil }
        func str(_ k: String) -> String? { o[k]?.content }
        func num(_ k: String) -> Int? { o[k]?.looseInt }
        guard let access = str("accessToken") else { return nil }
        switch t {
        case .trakt:
            // Tokens issued to another Trakt app don't work with ours (session.ts).
            guard str("app") == traktClientId else { return nil }
            return TrackerSession(access: access, refresh: str("refreshToken"), expiresAt: ((num("createdAt") ?? 0) + (num("expiresIn") ?? 0)) * 1000, username: str("username"))
        case .simkl:
            // Tokens issued to another Simkl app don't work with ours (session.ts).
            guard str("app") == simklClientId, let refresh = str("refreshToken"), let expires = num("expiresAt") else { return nil }
            return TrackerSession(access: access, refresh: refresh, expiresAt: expires, username: str("username"))
        case .mal:
            // The Mac drops a session missing any of these, and one from another MyAnimeList app,
            // whose tokens this app's id can't renew (mal/session.ts).
            guard !malApp.isEmpty, str("app") == malApp, let refresh = str("refreshToken"), let expires = num("expiresAt") else { return nil }
            return TrackerSession(access: access, refresh: refresh, expiresAt: expires, username: str("userName"))
        case .aniList:
            guard let expires = num("expiresAt"), let user = num("userId") else { return nil }
            return TrackerSession(access: access, expiresAt: expires, username: str("userName"), userId: user)
        }
    }
}

/// A code to type on another device, and how to keep asking whether it was.
public struct DeviceCode: Hashable, Sendable {
    public let tracker: Tracker
    public let userCode: String
    public let url: String
    public let deviceCode: String
    public let intervalSec: Int
    public let expiresAt: Int

    public init(tracker: Tracker, userCode: String, url: String, deviceCode: String, intervalSec: Int, expiresAt: Int) {
        self.tracker = tracker; self.userCode = userCode; self.url = url; self.deviceCode = deviceCode
        self.intervalSec = intervalSec; self.expiresAt = expiresAt
    }
}

/// A tracker said no to giving a code; `message` is fit to show.
public struct TrackerRefused: Error, Sendable {
    public let message: String
}

/// Each profile's Trakt, Simkl, MyAnimeList and AniList, and where each profile takes them from:
/// its own, or the primary profile's (account-signins.ts on the Mac). A profile using its own gets
/// its own history and recommendations. Both travel in each profile's vault, newest change
/// winning; `changed` is told which profile changed here, so its vault hears of it. The sign-ins
/// (tokens) are kept in `secrets`; the choices in `store`.
public actor Trackers {
    private let store: Store
    private let secrets: Store
    private let version: String
    private let primary: @Sendable () -> String?
    private let http: HTTPClient
    private let changed: @Sendable (String) -> Void
    private let malApp: String
    private let now: @Sendable () -> Int
    private let sleep: @Sendable (Int) async throws -> Void
    private let waiting: ScrobblesWaiting
    /// Bumped on every change, so what shows the connections redraws.
    public private(set) var revision = 0
    private var simklRenewal: Task<TrackerSession?, any Error>?
    private var malRenewal: Task<TrackerSession?, any Error>?
    /// How many tokens came with the account or with somebody signing in: what waited for one may go now.
    public private(set) var arrived = 0
    /// Whose a token is, where the sign-in was kept without a name and the tracker had to be asked.
    private var names: [String: String] = [:]
    /// On its way from one place, so that another doesn't send it too.
    private var underWay: Set<ScrobblesWaiting.Item> = []

    private static let signinsKey = "signins.v2"
    private static let sourcesKey = "signinSources"
    private static let traktApi = "https://api.trakt.tv"
    /// Sign-in calls only; everything else stays on the API host.
    private static let traktAuth = "https://auth.trakt.tv"
    private static let simklApi = "https://api.simkl.com"
    static let malApi = "https://api.myanimelist.net/v2"
    private static let aniListApi = "https://graphql.anilist.co"
    /// Simkl's and Trakt's tokens last 7 days and are renewed in their last one: each renewal ends what
    /// the profile's other devices hold.
    private static let renewMs = 24 * 3600 * 1000

    /// `malApp`: this build's MyAnimeList client id; empty when it has none, and then no MyAnimeList
    /// connection is used. `sleep` waits that many milliseconds (a test hands in one that doesn't).
    public init(
        store: Store, secrets: Store, version: String, primary: @escaping @Sendable () -> String? = { nil }, http: HTTPClient = URLSessionHTTP(),
        malApp: String = "", changed: @escaping @Sendable (String) -> Void = { _ in }, now: @escaping @Sendable () -> Int = nowMs,
        sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }
    ) {
        self.store = store; self.secrets = secrets; self.version = version; self.primary = primary; self.http = http
        self.malApp = malApp; self.changed = changed; self.now = now; self.sleep = sleep
        waiting = ScrobblesWaiting(store)
    }

    // MARK: Stored

    private typealias Entries = [String: [String: SigninEntry]]

    private func readMap(_ from: Store, _ key: String) -> Entries {
        guard let o = from.string(key).flatMap({ try? JSON(parsing: $0) })?.object else { return [:] }
        var out: Entries = [:]
        for (p, m) in o {
            guard let inner = m.object else { continue }
            var entries: [String: SigninEntry] = [:]
            for (k, e) in inner {
                guard let eo = e.object, let t = eo["t"]?.looseInt else { continue }
                var entry = SigninEntry(t: t, v: eo["v"]?.text)
                entry.lost = eo["lost"]?.bool == true
                entry.name = eo["n"]?.text
                entries[k] = entry
            }
            out[p] = entries
        }
        return out
    }

    private func writeMap(_ to: Store, _ key: String, _ all: Entries) {
        var doc = JSON.Object()
        for (p, m) in all.sorted(by: { $0.key < $1.key }) {
            var inner = JSON.Object()
            for (k, e) in m.sorted(by: { $0.key < $1.key }) { inner[k] = e.lost ? ["t": JSON(e.t), "v": JSON(e.v), "lost": true, "n": JSON(e.name)] : ["t": JSON(e.t), "v": JSON(e.v)] }
            doc[p] = .object(inner)
        }
        to.set(JSON.object(doc).serialized, for: key)
        revision += 1
    }

    /// The phone is locked. A renewal spends the token it is asked with, so none is made until what comes back can be kept.
    public var shut: Bool { !secrets.keeps }

    private func mayRenew() throws { if shut { throw phoneLocked() } }

    private func signins() -> Entries { readMap(secrets, Self.signinsKey) }
    private func choices() -> Entries { readMap(store, Self.sourcesKey) }

    // MARK: Choices

    var primaryProfile: String? { primary() }

    /// "own" or "primary": where `profile` takes `item` (a sign-in or a key's settings field) from.
    public func source(_ profile: String, _ item: String) -> String {
        guard let main = primary() else { return "own" }
        if profile == main { return "own" }
        // Without a choice: the primary's, as for every profile from before choices existed.
        let v = choices()[profile]?[item]?.v
        return v == "own" || v == "primary" ? v! : "primary"
    }

    public func setSource(_ profile: String, _ item: String, _ v: String) {
        if source(profile, item) == v { return }
        var all = choices()
        all[profile, default: [:]][item] = SigninEntry(t: now(), v: v)
        writeMap(store, Self.sourcesKey, all)
        changed(profile)
    }

    /// Whose copy `profile` uses.
    func serving(_ profile: String, _ t: Tracker) -> String {
        source(profile, t.key) == "primary" ? primary() ?? profile : profile
    }

    public func primaryHas(_ t: Tracker) -> Bool {
        guard let p = primary() else { return false }
        return signins()[p]?[t.key]?.v != nil
    }

    // MARK: Sync

    /// What the profile itself holds, and its choices, with when each changed.
    public func entries(_ profile: String) -> [String: SigninEntry] { signins()[profile] ?? [:] }
    public func choicesOf(_ profile: String) -> [String: SigninEntry] { choices()[profile] ?? [:] }

    /// Takes every sign-in and choice of the profile that changed later elsewhere. Returns whether
    /// this Mac holds any that changed later here, which the vault should then hear of.
    public func merge(_ profile: String, incoming: [String: SigninEntry], incomingChoices: [String: SigninEntry]) -> Bool {
        func one(_ from: Store, _ key: String, _ theirs: [String: SigninEntry], only: Set<String>?) -> Bool {
            var all = readMap(from, key)
            var mine = all[profile] ?? [:]
            var took = false
            for (k, e) in theirs {
                if let only, !only.contains(k) { continue }
                if (mine[k]?.t ?? -1) < e.t { mine[k] = e; took = true; if only != nil, e.v != nil { arrived += 1 } }
            }
            if took {
                all[profile] = mine
                writeMap(from, key, all)
            }
            return mine.contains { k, e in (only == nil || only!.contains(k)) && e.t > (theirs[k]?.t ?? -1) }
        }
        let signinsNewer = one(secrets, Self.signinsKey, incoming, only: Set(Tracker.allCases.map(\.key) + [LivePlaylists.key, SportsKey.key, PublicMetaDb.key, Letterboxd.key]))
        let choicesNewer = one(store, Self.sourcesKey, incomingChoices, only: nil)
        return signinsNewer || choicesNewer
    }

    // MARK: The connections

    /// The connection the profile uses: its own, or the primary's.
    public func session(_ profile: String, _ t: Tracker) -> TrackerSession? {
        signins()[serving(profile, t)]?[t.key]?.v.flatMap { MacSession.decode(t, $0, malApp: malApp) }
    }

    /// The connection is out only because its token was refused, most often spent by another device: the newer one comes
    /// with the account, and what waits for it waits on.
    public func isLost(_ profile: String, _ t: Tracker) -> Bool { signins()[serving(profile, t)]?[t.key].map { $0.v == nil && $0.lost } ?? false }

    /// Whose connection the profile uses and that account's name, also while it is out because its token was refused: what is
    /// watched then is still that account's. Nil where nobody is signed in.
    func account(_ profile: String, _ t: Tracker) -> (owner: String, name: String?)? {
        let owner = serving(profile, t)
        if let s = session(profile, t) { return (owner, Self.known(s.username)) }
        return isLost(profile, t) ? (owner, Self.known(signins()[owner]?[t.key]?.name)) : nil
    }

    /// MyAnimeList's and AniList's stored shapes have a word where there is no name.
    private static func known(_ name: String?) -> String? { name == "unknown" ? nil : name }

    enum Standing {
        /// The account it was meant for is the one that is connected.
        case stands
        /// That one's token was refused: the account brings the next.
        case lost
        /// It is another one, or somebody signed out.
        case gone
        /// Whose the connection is can't be said now.
        case unsure
    }

    /// How what was meant for `owner`'s account `name` stands with the connection the profile uses.
    func standing(_ profile: String, _ t: Tracker, owner: String, name: String?) async -> Standing {
        guard let now = account(profile, t), now.owner == owner else { return .gone }
        guard let s = session(profile, t) else { return .lost }
        let name = Self.known(name)
        if now.name == name { return .stands }
        guard now.name == nil else { return .gone }
        guard let asked = await askName(profile, t, s) else { return isLost(profile, t) ? .lost : .unsure }
        // Another may have come while it was asked.
        guard session(profile, t)?.access == s.access, serving(profile, t) == owner else { return .unsure }
        return asked == name ? .stands : .gone
    }

    private func askName(_ profile: String, _ t: Tracker, _ s: TrackerSession) async -> String? {
        if let n = names[s.access] { return n }
        let n: String? = switch t {
        case .trakt: try? await ask(profile, t, "GET", "/users/me")?.object.flatMap { str($0, "username") }
        case .simkl: try? await ask(profile, t, "POST", "/users/settings", json: .object(JSON.Object()))?["user"]?.object.flatMap { str($0, "name") }
        case .mal: try? await ask(profile, t, "GET", "/users/@me")?.object.flatMap { str($0, "name") }
        case .aniList: try? await ask(profile, t, "POST", "", json: ["query": "query { Viewer { id name } }"])?["data"]?["Viewer"]?.object.flatMap { str($0, "name") }
        }
        names[s.access] = n
        return n
    }

    /// `quiet`: the tracker refused this Mac's copy, often because another device refreshed first and
    /// holds the live token. Cleared here only, keeping its old time, so the newer one from the vault
    /// replaces it (account-signins.ts expireQuietly).
    func save(_ owner: String, _ t: Tracker, _ s: TrackerSession?, quiet: Bool = false) {
        var all = signins()
        var mine = all[owner] ?? [:]
        let at = quiet ? mine[t.key]?.t ?? 0 : now()
        var entry = SigninEntry(t: at, v: s.map { MacSession.encode(t, $0, nowMs: now(), malApp: malApp) })
        entry.lost = quiet && s == nil
        if entry.lost { entry.name = kept(owner, t)?.username }
        mine[t.key] = entry
        all[owner] = mine
        writeMap(secrets, Self.signinsKey, all)
        if !quiet { changed(owner) }
    }

    private func kept(_ owner: String, _ t: Tracker) -> TrackerSession? { signins()[owner]?[t.key]?.v.flatMap { MacSession.decode(t, $0, malApp: malApp) } }

    /// What was made of `s` meanwhile, by another call or another device. Nil where there is nothing newer, or it is somebody else's.
    private func newer(_ owner: String, _ t: Tracker, than s: TrackerSession) -> TrackerSession? {
        kept(owner, t).flatMap { $0.access != s.access && $0.username == s.username ? $0 : nil }
    }

    /// The answer to a renewal of `s`: `next`, nil where it was refused. Whoever signed out or in while it was asked for is left alone.
    private func renewed(_ owner: String, _ t: Tracker, _ s: TrackerSession, _ next: TrackerSession?) -> TrackerSession? {
        let held = kept(owner, t)
        guard let next else {
            if held?.access == s.access { save(owner, t, nil, quiet: true) }
            return newer(owner, t, than: s)
        }
        guard held.map({ $0.username == s.username }) ?? (signins()[owner]?[t.key]?.lost == true) else { return nil }
        save(owner, t, next)
        return next
    }

    /// Another sign-in kept beside the trackers' (the Live TV playlists, PublicMetaDB, Letterboxd), as text. `quiet`: as for `save`.
    func kept(_ owner: String, _ key: String) -> String? { signins()[owner]?[key]?.v }

    func keep(_ owner: String, _ key: String, _ value: String?, quiet: Bool = false) {
        var all = signins()
        all[owner, default: [:]][key] = SigninEntry(t: quiet ? all[owner]?[key]?.t ?? 0 : now(), v: value)
        writeMap(secrets, Self.signinsKey, all)
        if !quiet { changed(owner) }
    }

    /// The answer for a profile that never chose; any choice made anywhere is later than it.
    func startOnOwn(_ profile: String, _ item: String) {
        var all = choices()
        guard profile != primary(), all[profile]?[item] == nil else { return }
        all[profile, default: [:]][item] = SigninEntry(t: 2, v: "own")
        writeMap(store, Self.sourcesKey, all)
        changed(profile)
    }

    /// The writing half of `handOver` (Primary.swift).
    func take(_ old: String, _ next: String, _ moved: [String: String?], _ choice: [String: String]) {
        var all = signins(), chosen = choices()
        let t = now()
        for (item, v) in moved {
            if v != nil || all[next]?[item]?.v != nil { all[next, default: [:]][item] = SigninEntry(t: t, v: v) }
            if v != nil { all[old, default: [:]][item] = SigninEntry(t: t, v: nil) }
            if let tracker = Tracker.allCases.first(where: { $0.key == item }) { waiting.move(old, next, tracker) }
        }
        for (item, v) in choice { chosen[old, default: [:]][item] = SigninEntry(t: t, v: v) }
        writeMap(secrets, Self.signinsKey, all)
        writeMap(store, Self.sourcesKey, chosen)
        changed(old)
        changed(next)
    }

    /// Disconnects the profile's own connection; one it takes from the primary isn't its to end.
    public func disconnect(_ profile: String, _ t: Tracker) {
        if source(profile, t.key) == "own" { save(profile, t, nil); waiting.clear(profile, t) }
    }

    /// Connections made before this device had an account: the main profile's, unless the account has its own.
    public func giveDeviceSigninsTo(_ main: String) {
        var all = signins()
        guard let here = all.removeValue(forKey: deviceProfile) else { return }
        var given: [String: SigninEntry] = [:]
        for (k, e) in here where e.v != nil { given[k] = SigninEntry(t: 1, v: e.v) }
        all[main] = given.merging(all[main] ?? [:]) { _, theirs in theirs }
        writeMap(secrets, Self.signinsKey, all)
    }

    /// Profiles that are gone: their connections and choices leave this device.
    public func forget(_ profiles: Set<String>) {
        for p in profiles { for t in [Tracker.trakt, .simkl] { waiting.clear(p, t) } }
        for (from, key) in [(secrets, Self.signinsKey), (store, Self.sourcesKey)] {
            let all = readMap(from, key)
            if all.keys.contains(where: profiles.contains) { writeMap(from, key, all.filter { !profiles.contains($0.key) }) }
        }
    }

    /// The code to show, from the tracker.
    public func deviceCode(_ t: Tracker) async throws -> DeviceCode {
        let now = now()
        switch t {
        case .trakt:
            let (code, body) = try await call("POST", "\(Self.traktAuth)/oauth/device/code", ["client_id": .string(traktClientId)], [:])
            guard code == 200, let o = (try? JSON(parsing: body))?.object, let user = str(o, "user_code"), let device = str(o, "device_code") else {
                throw TrackerRefused(message: "Trakt didn't give a code.")
            }
            return DeviceCode(
                tracker: t, userCode: user, url: str(o, "verification_url")?.removePrefix("https://") ?? t.site, deviceCode: device,
                intervalSec: num(o, "interval") ?? 5, expiresAt: now + (num(o, "expires_in") ?? 600) * 1000)
        case .simkl:
            let (code, o) = try await simklOauth("/oauth2/device", [("scope", "media:read media:write")])
            guard code == 200, let user = str(o, "user_code"), let device = str(o, "device_code") else {
                throw TrackerRefused(message: "Simkl didn't give a code.")
            }
            return DeviceCode(
                tracker: t, userCode: user, url: str(o, "verification_uri")?.removePrefix("https://") ?? t.site, deviceCode: device,
                intervalSec: num(o, "interval") ?? 5, expiresAt: now + (num(o, "expires_in") ?? 900) * 1000)
        case .mal, .aniList:
            throw TrackerRefused(message: "\(t.label) is connected by signing in to it, from its page in Settings.")
        }
    }

    private enum Poll {
        case connected(TrackerSession)
        case stop(String)
        case notYet
    }

    /// The two ways a code ends without a sign-in.
    public static let ranOut = "The code ran out. Try again.", toldNo = "Trakt was told no."

    /// Asks until the code is typed in, runs out or is refused; on success the session is saved as
    /// the profile's own (connecting here is choosing its own). Returns why not, or nil when connected.
    public func await(_ profile: String, _ d: DeviceCode) async -> String? {
        var interval = max(d.intervalSec, 1)
        while now() < d.expiresAt {
            do { try await sleep(interval * 1000) } catch { return Self.ranOut }
            // The code is good for one sign-in, too.
            if shut { continue }
            let poll: Poll
            do {
                switch d.tracker {
                case .trakt:
                    let (code, body) = try await call("POST", "\(Self.traktAuth)/oauth/device/token", ["code": .string(d.deviceCode), "client_id": .string(traktClientId)], [:])
                    switch code {
                    case 200: poll = traktSession(body).map(Poll.connected) ?? .notYet
                    case 429: interval += 5; poll = .notYet
                    case 410: poll = .stop(Self.ranOut)
                    case 418: poll = .stop(Self.toldNo)
                    default: poll = .notYet
                    }
                case .simkl:
                    let (code, o) = try await simklOauth("/oauth2/token", [
                        ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"), ("device_code", d.deviceCode),
                    ])
                    if code == 200 {
                        if !(str(o, "scope") ?? "").contains("media:write") { return "Simkl didn't allow recording what you watch." }
                        poll = simklSession(o).map(Poll.connected) ?? .notYet
                    } else if str(o, "error") == "expired_token" {
                        poll = .stop(Self.ranOut)
                    } else if str(o, "error") == "invalid_client" {
                        poll = .stop("Simkl doesn't recognise this app.")
                    } else {
                        if str(o, "error") == "slow_down" { interval += 5 }
                        poll = .notYet
                    }
                case .mal, .aniList:
                    return "\(d.tracker.label) is connected by signing in to it, from its page in Settings."
                }
            } catch {
                poll = .notYet
            }
            switch poll {
            case .notYet: continue
            case .stop(let why): return why
            case .connected(var got):
                if source(profile, d.tracker.key) != "own" { setSource(profile, d.tracker.key, "own") }
                got.username = try? await username(d.tracker, got)
                save(profile, d.tracker, got)
                arrived += 1
                return nil
            }
        }
        return Self.ranOut
    }

    /// Keeps a MyAnimeList or AniList sign-in done in a browser as the profile's own, in the shape
    /// the Mac stores, so the vault carries it to the profile's other devices. The answer has
    /// `access_token`, `refresh_token`, `expires_at` and `username`; AniList's account id, which its
    /// shape needs, is asked for. Returns why not, or nil when connected.
    public func signedIn(_ profile: String, _ t: Tracker, answer: [String: String]) async -> String? {
        if !t.anime { return nil }
        func field(_ k: String) -> String? { answer[k]?.trimmed.nilIfBlank }
        guard let access = field("access_token") else { return "\(t.label) didn't finish signing in. Try again." }
        // Seconds or milliseconds, whichever was sent: the Mac keeps milliseconds. Without one, an
        // AniList token lasts a year and can't be renewed; MyAnimeList's is renewed when it's due.
        let expires = field("expires_at")?.toLong.map { $0 < 100_000_000_000 ? $0 * 1000 : $0 }
            ?? now() + (t == .aniList ? 365 * 86_400_000 : 3_600_000)
        var session = TrackerSession(access: access, refresh: field("refresh_token"), expiresAt: expires, username: field("username"), userId: field("user_id")?.toLong)
        if t == .mal && session.refresh == nil { return "\(t.label) didn't finish signing in. Try again." }
        if t == .aniList && session.userId == nil {
            let query: JSON = ["query": "query { Viewer { id name } }"]
            let viewer = try? await { () async throws -> JSON.Object? in
                let (code, body) = try await call("POST", "https://graphql.anilist.co", query, ["Authorization": "Bearer \(access)", "Accept": "application/json"])
                return code == 200 ? (try? JSON(parsing: body))?["data"]?["Viewer"]?.object : nil
            }()
            guard let viewer = viewer ?? nil, let id = num(viewer, "id") else { return "Couldn't reach AniList. Try again in a moment." }
            session.userId = id
            session.username = session.username ?? str(viewer, "name")
        }
        if t == .mal && session.username == nil {
            session.username = try? await { () async throws -> String? in
                let (code, body) = try await call("GET", "https://api.myanimelist.net/v2/users/@me", nil, ["Authorization": "Bearer \(access)"])
                return code == 200 ? (try? JSON(parsing: body))?.object.flatMap { str($0, "name") } : nil
            }()
        }
        if source(profile, t.key) != "own" { setSource(profile, t.key, "own") }
        save(profile, t, session)
        arrived += 1
        return nil
    }

    private func username(_ t: Tracker, _ s: TrackerSession) async throws -> String? {
        switch t {
        case .trakt:
            let (code, body) = try await call("GET", "\(Self.traktApi)/users/me", nil, traktHeaders(s))
            return code == 200 ? (try? JSON(parsing: body))?.object.flatMap { str($0, "username") } : nil
        case .simkl:
            let (code, body) = try await call("POST", simkl("/users/settings"), .object(JSON.Object()), simklHeaders(s))
            return code == 200 ? (try? JSON(parsing: body))?["user"]?.object.flatMap { str($0, "name") } : nil
        case .mal, .aniList:
            return s.username
        }
    }

    /// Tells the tracker a playback started, paused or stopped at `progress` percent. Never throws:
    /// a tracker that's down must not touch playback. A stop is kept until the tracker has it, also where the token was
    /// refused before it.
    @discardableResult
    public func scrobble(_ profile: String, _ t: Tracker, action: String, target: ScrobbleTarget, progress: Double) async -> Told {
        guard let body = target.body(t), let (owner, name) = account(profile, t) else { return .notSent }
        let p = (min(max(progress, 0), 100) * 100 + 0.5).rounded(.down) / 100
        let stops = action == "stop" && p >= ScrobblesWaiting.from
        let item = ScrobblesWaiting.Item(profile: profile, tracker: t, owner: owner, name: name, target: target, t: now())
        if stops { waiting.note(item) }
        guard let s = session(profile, t) else { return stops ? .failed : .notSent }
        if stops { underWay.insert(item) }
        defer { underWay.remove(item) }
        var told = await tell(owner, t, s, "/scrobble/\(action)", body.merging(["progress": JSON(p)]), action)
        if stops, told == .failed {
            // Once more after a moment, then as history, which is enough for the watch.
            try? await sleep(800)
            if let again = session(profile, t), serving(profile, t) == owner, again.username == s.username {
                told = await tell(owner, t, again, "/scrobble/stop", body.merging(["progress": JSON(p)]), action)
            }
        }
        if stops, told != .failed { waiting.settle(profile, t, target) }
        return told
    }

    /// Sends what a tracker didn't get while it couldn't be reached. Whatever is left is kept; only what is for an account
    /// that isn't the one connected any more goes.
    public func sendWaiting(_ profile: String, _ t: Tracker) async {
        for w in waiting.of(profile, t) {
            guard !underWay.contains(w) else { continue }
            switch await standing(profile, t, owner: w.owner, name: w.name) {
            case .gone: waiting.settle(profile, t, w.target); continue
            case .lost: continue
            case .unsure: return
            case .stands: break
            }
            // Somebody else may have sent it while the name was asked for.
            guard let s = session(profile, t), waiting.of(profile, t).contains(w), underWay.insert(w).inserted else { continue }
            defer { underWay.remove(w) }
            // Trakt knows a stop it already has; Simkl's history takes one twice without counting it again.
            let told: Told
            if t == .trakt, let body = w.target.body(t) {
                told = await tell(w.owner, t, s, "/scrobble/stop", body.merging(["progress": 100]), "stop")
            } else if let body = ScrobbleTarget.history([w.target], t, at: w.t) {
                told = await tell(w.owner, t, s, "/sync/history", body, "history")
            } else { told = .refused }
            if told == .failed { return }
            waiting.settle(profile, t, w.target)
        }
    }

    /// Not what waits for a new sign-in: that is another device's to bring, or the viewer's to make.
    public func anyWaiting(_ profile: String) -> Bool { [Tracker.trakt, .simkl].contains { !waiting.of(profile, $0).isEmpty && !isLost(profile, $0) } }

    private func tell(_ owner: String, _ t: Tracker, _ s: TrackerSession, _ path: String, _ body: JSON.Object, _ action: String) async -> Told {
        do {
            let code = t == .trakt ? try await traktPost(owner, s, path, body) : try await simklPost(owner, s, path, body)
            log(t, action, code)
            return Told(code)
        } catch {
            Log.trackers.warning("\(t.label, privacy: .public) \(action, privacy: .public) failed: \(Log.kind(error), privacy: .public)")
            return .failed
        }
    }

    /// Adds films and episodes ticked by hand to the profile's Trakt and Simkl history. As in the
    /// Mac and TV apps, taking a tick back leaves the history alone. They wait where the phone is locked or the token was refused.
    public func addWatched(_ profile: String, _ all: [ScrobbleTarget]) async {
        for t in [Tracker.trakt, .simkl] {
            guard let (owner, name) = account(profile, t), let body = ScrobbleTarget.history(all, t, at: t == .simkl ? now() : nil) else { continue }
            if let s = session(profile, t) {
                guard await tell(owner, t, s, "/sync/history", body, "history") == .failed, shut || isLost(profile, t) else { continue }
            }
            for x in all { waiting.note(.init(profile: profile, tracker: t, owner: owner, name: name, target: x, t: now())) }
        }
    }

    public func addWatched(_ profile: String, _ target: ScrobbleTarget, episodes: [SeasonEpisode]? = nil) async {
        await addWatched(profile, episodes?.map { e in var x = target; x.season = e.season; x.episode = e.episode; return x } ?? [target])
    }

    /// A public list, or one the profile may see.
    func traktList(_ profile: String, _ path: String) async throws -> [JSON] {
        if session(profile, .trakt) != nil { return try await ask(profile, .trakt, "GET", path)?.array ?? [] }
        let r = try await http.send(HTTPRequest("GET", Self.traktApi + path, headers: ["trakt-api-version": "2", "trakt-api-key": traktClientId]))
        guard r.ok, let a = r.json?.array else { throw HTTPStatus(status: r.status) }
        return a
    }

    /// One of Simkl's pages open to all; nil when it couldn't be had.
    func simklOpen(_ path: String) async -> JSON? {
        let r = try? await http.send(HTTPRequest("GET", "https://data.simkl.in\(path)?client_id=\(simklClientId)&app-name=harbor&app-version=\(version)", headers: ["User-Agent": "harbor/\(version)"]))
        return r?.ok == true ? r?.json : nil
    }

    /// What a tracker answers to a call as the profile, its token renewed when due or refused. AniList
    /// has one address, so its path is empty. An answer without a body is nil.
    func ask(_ profile: String, _ t: Tracker, _ method: String, _ path: String, json: JSON? = nil, form: [(String, String)]? = nil) async throws -> JSON? {
        let r = try await reply(profile, t, method, path, json: json, form: form)
        guard r.ok else { throw BrowseFailure.refused(r.status) }
        return r.json
    }

    /// Trakt's answer to a question that takes no sign-in, asked with the profile's where there is one.
    func traktReading(_ profile: String, _ path: String) async throws -> HTTPResponse {
        if session(profile, .trakt) != nil { return try await reply(profile, .trakt, "GET", path) }
        return try await http.send(HTTPRequest("GET", Self.traktApi + path, headers: ["Accept": "application/json", "trakt-api-version": "2", "trakt-api-key": traktClientId]))
    }

    /// As `ask`, with a refusal handed over as it came, for whoever shows the reason in it.
    func reply(_ profile: String, _ t: Tracker, _ method: String, _ path: String, json: JSON? = nil, form: [(String, String)]? = nil) async throws -> HTTPResponse {
        guard var s = session(profile, t) else { throw BrowseFailure.refused(401) }
        let owner = serving(profile, t)
        func send(_ s: TrackerSession) async throws -> HTTPResponse {
            var url: String, headers = ["Accept": "application/json", "Authorization": "Bearer \(s.access)"]
            switch t {
            case .trakt: url = Self.traktApi + path; headers.merge(traktHeaders(s)) { $1 }
            case .simkl:
                url = Self.simklApi + path + (path.contains("?") ? "&" : "?") + "client_id=\(simklClientId)&app-name=harbor&app-version=\(version)"
                headers.merge(simklHeaders(s)) { $1 }
            case .mal: url = Self.malApi + path
            case .aniList: url = Self.aniListApi
            }
            if let form {
                headers["Content-Type"] = "application/x-www-form-urlencoded"
                return try await http.send(HTTPRequest(method, url, headers: headers, body: Data(formEncoded(form).utf8)))
            }
            let r = try await http.send(json.map { .json(method, url, $0, headers: headers) } ?? HTTPRequest(method, url, headers: headers))
            // AniList says it with another number, in a few words.
            return t == .aniList && r.body.count < 4096 && ListPlan.anilistAuthError(code: r.status, body: r.text) ? HTTPResponse(401, r.text) : r
        }
        do {
            if due(t, s) { s = try await renew(owner, t, s) ?? s }
            let first = try await send(s)
            if first.status == 401, let next = try await renew(owner, t, s) { return try await send(next) }
            return first
        } catch is CancellationError { throw CancellationError() } catch { throw BrowseFailure.unreachable }
    }

    /// MyAnimeList's may last only an hour, so it is renewed when it is as good as over. On a locked phone the old one
    /// is used for as long as it is taken.
    private func due(_ t: Tracker, _ s: TrackerSession) -> Bool { s.refresh != nil && s.expiresAt - now() < (t == .mal ? 5 * 60_000 : Self.renewMs) && !shut }

    /// The connection with a token that works now, for whoever makes the calls themselves.
    public func live(_ profile: String, _ t: Tracker) async -> TrackerSession? {
        guard let s = session(profile, t) else { return nil }
        return due(t, s) ? (try? await renew(serving(profile, t), t, s)) ?? s : s
    }

    private func renew(_ owner: String, _ t: Tracker, _ s: TrackerSession) async throws -> TrackerSession? {
        switch t {
        case .trakt: try await refreshTrakt(owner, s)
        case .simkl: try await renewSimkl(owner, s)
        case .mal: try await renewMal(owner, s)
        // AniList's lasts a year and can't be renewed.
        case .aniList: nil
        }
    }

    /// As `renewSimkl`: one at a time, and one already made by another call is used.
    private func renewMal(_ owner: String, _ s: TrackerSession) async throws -> TrackerSession? {
        while let r = malRenewal { _ = try? await r.value }
        let task = Task { () throws -> TrackerSession? in
            defer { malRenewal = nil }
            guard let held = kept(owner, .mal) else { return nil }
            if held.access != s.access { return newer(owner, .mal, than: s) }
            try mayRenew()
            guard let refresh = held.refresh, let r = try? await http.send(HTTPRequest(
                "POST", "https://myanimelist.net/v1/oauth2/token", headers: ["Content-Type": "application/x-www-form-urlencoded"],
                body: Data(malRefreshForm(clientId: malApp, refresh: refresh).utf8))) else { return nil }
            if r.status == 400 || r.status == 401 { return renewed(owner, .mal, held, nil) }
            guard r.ok, let o = r.json?.object, let access = str(o, "access_token") else { return nil }
            return renewed(owner, .mal, held, TrackerSession(access: access, refresh: str(o, "refresh_token") ?? refresh, expiresAt: now() + (num(o, "expires_in") ?? 0) * 1000, username: held.username))
        }
        malRenewal = task
        return try await task.value
    }

    /// A call as the profile's Trakt, renewing its token when due or refused.
    private func traktPost(_ owner: String, _ s: TrackerSession, _ path: String, _ body: JSON.Object) async throws -> Int {
        func post(_ with: TrackerSession) async throws -> Int { try await call("POST", Self.traktApi + path, .object(body), traktHeaders(with)).0 }
        let live = due(.trakt, s) ? try await refreshTrakt(owner, s) ?? s : s
        let code = try await post(live)
        guard code == 401, let renewed = try await refreshTrakt(owner, live) else { return code }
        return try await post(renewed)
    }

    private func log(_ t: Tracker, _ action: String, _ code: Int) {
        // 409 on a stop: already recorded, which is what was wanted.
        if !(200...299).contains(code) && !(action == "stop" && code == 409) {
            Log.trackers.warning("\(t.label, privacy: .public) \(action, privacy: .public): HTTP \(code)")
        } else {
            Log.trackers.info("\(t.label, privacy: .public) \(action, privacy: .public) recorded")
        }
    }

    /// A new Trakt token for the old (it rotates), or the one another call or device made of it; a refused one is cleared here only.
    private func refreshTrakt(_ owner: String, _ s: TrackerSession) async throws -> TrackerSession? {
        guard let held = kept(owner, .trakt) else { return nil }
        if held.access != s.access { return newer(owner, .trakt, than: s) }
        guard let refresh = held.refresh else { return nil }
        try mayRenew()
        let request: JSON = [
            "refresh_token": .string(refresh), "client_id": .string(traktClientId),
            "redirect_uri": "urn:ietf:wg:oauth:2.0:oob", "grant_type": "refresh_token",
        ]
        let (code, body) = try await call("POST", "\(Self.traktAuth)/oauth/token", request, [:])
        if code == 400 || code == 401 { return renewed(owner, .trakt, held, nil) }
        guard code == 200, var next = traktSession(body) else { return nil }
        next.username = held.username
        return renewed(owner, .trakt, held, next)
    }

    /// A call as the profile's Simkl, renewing its week-long token when due or refused.
    func simklPost(_ owner: String, _ s: TrackerSession, _ path: String, _ body: JSON.Object) async throws -> Int {
        func post(_ with: TrackerSession) async throws -> Int { try await call("POST", simkl(path), .object(body), simklHeaders(with)).0 }
        let live = due(.simkl, s) ? try await renewSimkl(owner, s) ?? s : s
        let code = try await post(live)
        if code != 401 { return code }
        guard let renewed = try await renewSimkl(owner, live) else { return code }
        return try await post(renewed)
    }

    /// A new access token on the same grant, which ends the one other devices hold. If the stored
    /// token already differs from `s` (another device or call renewed it), that one is used. One
    /// renewal at a time.
    private func renewSimkl(_ owner: String, _ s: TrackerSession) async throws -> TrackerSession? {
        while let r = simklRenewal { _ = try? await r.value }
        let task = Task { () throws -> TrackerSession? in
            defer { simklRenewal = nil }
            do { return try await renewSimklNow(owner, s) } catch { if isPhoneLocked(error) { throw error } else { return nil } }
        }
        simklRenewal = task
        return try await task.value
    }

    private func renewSimklNow(_ owner: String, _ s: TrackerSession) async throws -> TrackerSession? {
        guard let held = kept(owner, .simkl) else { return nil }
        if held.access != s.access { return newer(owner, .simkl, than: s) }
        guard let refresh = held.refresh else { return nil }
        try mayRenew()
        let (code, o) = try await simklOauth("/oauth2/token", [("grant_type", "refresh_token"), ("refresh_token", refresh)])
        if str(o, "error") == "invalid_grant" { return renewed(owner, .simkl, held, nil) }
        guard code == 200, let next = simklSession(o, held: held) else { return nil }
        return renewed(owner, .simkl, held, next)
    }

    private func simklSession(_ o: JSON.Object, held: TrackerSession? = nil) -> TrackerSession? {
        guard let access = str(o, "access_token") else { return nil }
        return TrackerSession(access: access, refresh: str(o, "refresh_token") ?? held?.refresh, expiresAt: now() + (num(o, "expires_in") ?? 0) * 1000, username: held?.username)
    }

    /// Simkl's sign-in calls: form-encoded, never with a token.
    private func simklOauth(_ path: String, _ fields: [(String, String)]) async throws -> (Int, JSON.Object) {
        let r = try await http.send(.form("\(Self.simklApi)\(path)", [("client_id", simklClientId)] + fields, headers: ["User-Agent": "Harbor/\(version)"]))
        return (r.status, r.json?.object ?? JSON.Object())
    }

    private func traktSession(_ body: String) -> TrackerSession? {
        guard let o = (try? JSON(parsing: body))?.object, let access = str(o, "access_token") else { return nil }
        let created = num(o, "created_at") ?? now() / 1000
        return TrackerSession(access: access, refresh: str(o, "refresh_token"), expiresAt: (created + (num(o, "expires_in") ?? 0)) * 1000)
    }

    private func traktHeaders(_ s: TrackerSession) -> [String: String] {
        ["trakt-api-version": "2", "trakt-api-key": traktClientId, "Authorization": "Bearer \(s.access)"]
    }

    private func simklHeaders(_ s: TrackerSession? = nil) -> [String: String] {
        var h = ["simkl-api-key": simklClientId, "User-Agent": "Harbor/\(version)"]
        if let s { h["Authorization"] = "Bearer \(s.access)" }
        return h
    }

    private func simkl(_ path: String) -> String {
        "\(Self.simklApi)\(path)?client_id=\(simklClientId)&app-name=harbor&app-version=\(version)"
    }

    /// The status and body of a request; a JSON body when `json` is given.
    private func call(_ method: String, _ url: String, _ json: JSON?, _ headers: [String: String]) async throws -> (Int, String) {
        let r = try await http.send(json.map { .json(method, url, $0, headers: headers) } ?? HTTPRequest(method, url, headers: headers))
        return (r.status, r.text)
    }

    private func str(_ o: JSON.Object, _ k: String) -> String? { o[k]?.content }
    private func num(_ o: JSON.Object, _ k: String) -> Int? { o[k]?.looseInt }
}

/// One playback's scrobbles (scrobble-hook.ts): start when it plays, pause when it stops, and at the
/// end a stop (watched) from 90% on, or the watched `point` the profile chose, else a pause that
/// other devices can resume from. Clips under 150 s aren't sent.
public struct Scrobbler {
    public static let watchedRatio = 0.9
    private static let stubMs = 150_000

    private var last: String?
    private var seen: (pos: Int, at: Int)?
    /// The furthest point reached: going back over a scene doesn't take back what was seen.
    private var furthest = 0
    private var resyncedAt = 0
    private let resyncs: Bool
    private let watchedAt: Double
    private let send: (String, Double) -> Void
    /// PublicMetaDB is told places rather than starts and stops.
    private var places: PlaceKeeper?

    public init(places: PlaceKeeper) { self.init { _, _ in }; self.places = places }

    /// AniList and MyAnimeList are told of an anime's episode once it counts as watched.
    private var lists: AnimeWatch?

    public init(lists: AnimeWatch) { self.init { _, _ in }; self.lists = lists }

    /// `resyncs`: a jump is told by another start, at most every half minute (Trakt shows the place).
    public init(point: Double? = nil, resyncs: Bool = false, send: @escaping (_ action: String, _ progress: Double) -> Void) {
        self.resyncs = resyncs
        watchedAt = point ?? Self.watchedRatio
        self.send = send
    }

    private func pct(_ pos: Int, _ dur: Int) -> Double { Double(pos) * 100 / Double(dur) }

    public mutating func playing(_ pos: Int, _ dur: Int, now: Int = nowMs()) {
        if places != nil { places?.playing(pos, dur, now: now); return }
        if lists != nil { lists?.at(pos, dur); return }
        if dur < Self.stubMs { return }
        let before = seen
        seen = (pos, now)
        furthest = max(furthest, pos)
        if last == "start" {
            guard resyncs, let before, now - resyncedAt >= 30_000 else { return }
            let moved = abs(pos - before.pos), took = now - before.at
            guard moved > 8000, took < 1500 || moved > 4 * took else { return }
            resyncedAt = now
        }
        last = "start"
        send("start", pct(pos, dur))
    }

    public mutating func paused(_ pos: Int, _ dur: Int) {
        if places != nil { places?.paused(pos, dur, now: nowMs()); return }
        if lists != nil { lists?.at(pos, dur); return }
        seen = nil
        if dur < Self.stubMs || last != "start" { return }
        furthest = max(furthest, pos)
        last = "pause"
        send("pause", pct(pos, dur))
    }

    /// The end of this playback: the video ended, or the player was left.
    public mutating func finished(_ pos: Int, _ dur: Int) {
        if places != nil { places?.finished(pos, dur, now: nowMs()); return }
        if lists != nil { lists?.at(pos, dur); return }
        if dur < Self.stubMs || last == nil || last == "stop" { return }
        let to = min(max(pos, furthest), dur)
        if Double(to) / Double(dur) >= watchedAt {
            last = "stop"
            send("stop", 100)
        } else {
            // Told again though it was paused already: it may have got further before that.
            guard last == "start" || to > pos else { return }
            last = "pause"
            send("pause", pct(to, dur))
        }
    }
}
