import Foundation

/// What a device kept its choices under before Harbor needed an account; the main profile takes them.
public let deviceProfile = "device"

/// A sign-in as the service answered it, and what its password unlocks the vault with. For an account other
/// than the one this Mac's things belong to it waits until those are out of its way.
public struct SignedSession: Codable, Hashable, Sendable {
    public var token: String
    public var refresh: String?
    public var id: String?
    public var username: String
    public var wrapKey: String?

    public init(token: String, refresh: String?, id: String?, username: String, wrapKey: String? = nil) {
        self.token = token; self.refresh = refresh; self.id = id; self.username = username; self.wrapKey = wrapKey
    }
}

/// Whose things this Mac holds (device-owner.ts). Signing out hides them and leaves them where they are, so the
/// next sign-in has to say whether it is their owner coming back or somebody else, whose account must never meet
/// them. Moving them aside is `ParkedAccounts`.
public struct DeviceOwner: Sendable {
    public struct Change: Codable, Hashable, Sendable {
        /// How far it got, so a quit in the middle is carried on and not started over: what was here is put
        /// away (or is not to be kept), then it is gone from its place.
        public enum Stage: String, Codable, Sendable { case parked, cleared }

        /// Whose things are here now; empty for things no account claimed.
        public var from: String
        /// Who takes the Mac over; nil when `from` was deleted and nobody has signed in yet.
        public var to: String?
        public var stage: Stage?
        /// `from` was deleted, and what it kept here goes with it.
        public var erases = false
    }

    static let owner = "accountOwner", change = "accountChange", away = "accountsAway"
    static let arriving = "accountArriving", gone = "accountsGone"

    private let store: Store
    private let secrets: Store

    public init(store: Store, secrets: Store) { self.store = store; self.secrets = secrets }

    /// Nil for things no account has ever claimed: the first one to sign in takes them up.
    public var current: String? { store.string(Self.owner)?.nilIfBlank }

    /// A sign-in made before owners were written down says whose things these are. Signed out by then, the
    /// account whose session was last seen here is the evidence there is.
    public func settle(_ account: String?) {
        guard current == nil, pending == nil, away.isEmpty, let whose = account?.nilIfBlank ?? lastSeen else { return }
        store.set(whose, for: Self.owner)
    }

    private var lastSeen: String? {
        store.keys.filter { $0.hasPrefix("session.") }.compactMap { k -> (String, Int)? in
            guard let o = store.string(k).flatMap({ try? JSON(parsing: $0) })?.object else { return nil }
            return (String(k.dropFirst("session.".count)), o.int("lastActive") ?? 0)
        }
        .max { $0.1 < $1.1 }?.0
    }

    /// The accounts whose things are put away here.
    public var away: [String] { store.string(Self.away).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string) ?? [] }

    func note(_ account: String, away on: Bool) {
        let ids = away.filter { $0 != account } + (on ? [account] : [])
        if ids.isEmpty { store.remove(Self.away) } else { store.set(JSON.array(ids.map(JSON.string)).serialized, for: Self.away) }
    }

    /// Whether `account` has to wait: its own things are not the ones in place here.
    public func belongsToAnother(_ account: String?) -> Bool {
        guard let account = account?.nilIfBlank else { return false }
        // Half way through a change, not even the owner's things are all in their place.
        if pending != nil { return true }
        return current.map { $0 != account } ?? away.contains(account)
    }

    public var pending: Change? { store.string(Self.change).flatMap { try? JSONDecoder().decode(Change.self, from: Data($0.utf8)) } }

    func write(_ c: Change?) {
        if let c, let d = try? JSONEncoder().encode(c) { store.set(String(decoding: d, as: UTF8.self), for: Self.change) } else { store.remove(Self.change) }
    }

    /// Signed in, and nothing in its way.
    public func claim(_ account: String?) { if let account = account?.nilIfBlank { store.set(account, for: Self.owner) } }

    /// Another account signed in: its session is held back until the Mac has changed hands.
    public func hold(_ session: SignedSession) {
        guard let id = session.id?.nilIfBlank, let d = try? JSONEncoder().encode(session) else { return }
        secrets.set(String(decoding: d, as: UTF8.self), for: Self.arriving)
        var next = pending ?? Change(from: current ?? "")
        next.to = id
        write(next)
    }

    var held: SignedSession? { secrets.string(Self.arriving).flatMap { try? JSONDecoder().decode(SignedSession.self, from: Data($0.utf8)) } }
    func dropHeld() { secrets.remove(Self.arriving) }

    /// The account was deleted: what it kept here goes with it.
    public func erase(_ account: String) { write(Change(from: account, stage: .parked, erases: true)) }

    /// The account was deleted in the other edition, whoever is signed in here: its things go wherever they are.
    func eraseLeft(_ account: String) {
        if var c = pending, c.from == account {
            c.erases = true
            c.stage = c.stage ?? .parked
            write(c)
        } else if pending == nil, current == account { erase(account) } else if away.contains(account) {
            store.set(JSON.array((goneAway + [account]).map(JSON.string)).serialized, for: Self.gone)
        }
    }

    /// Deleted accounts whose things are still put away here.
    var goneAway: [String] { store.string(Self.gone).flatMap { try? JSON(parsing: $0) }?.array?.compactMap(\.string) ?? [] }

    /// What a finished change leaves behind: the new owner, and their sign-in in its usual place.
    func finish(_ c: Change) {
        HarborAccount.forgetSession(store, secrets)
        if let to = c.to {
            note(to, away: false)
            if let s = held, s.id == to { HarborAccount.put(s, store, secrets) }
            store.set(to, for: Self.owner)
        } else { store.remove(Self.owner) }
        write(nil)
        dropHeld()
    }

    /// Choices made while the device had no profiles go to the account's main profile, where it has
    /// none of its own: tracks, speeds, sources, recent searches.
    public func giveChoicesTo(_ main: String) {
        let all = Set(store.keys)
        for key in all {
            guard let to = Self.choiceKeyFor(key, main: main) else { continue }
            let value = store.string(key)
            store.remove(key)
            if all.contains(to) { continue }
            if let value { store.set(value, for: to) }
        }
    }

    private static let choices: Set<String> = ["autoplay", "even", "fit", "sound", "sources", "speed", "tracks"]

    /// Where a key kept for no profile goes for `main`; nil for every other key.
    static func choiceKeyFor(_ key: String, main: String) -> String? {
        if key == "recentSearches/-" { return "recentSearches/\(main)" }
        let parts = key.split(on: ".")
        if parts.count < 2 || !choices.contains(parts[0]) || parts[1] != deviceProfile { return nil }
        return ([parts[0], main] + parts.dropFirst(2)).joined(separator: ".")
    }
}
