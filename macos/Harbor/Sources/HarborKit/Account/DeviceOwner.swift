import Foundation

/// What a device kept its choices under before Harbor needed an account; the main profile takes them.
public let deviceProfile = "device"

/// What this Mac keeps outside the profiles, and whose Harbor account that is (DeviceOwner.kt).
/// Nearly everything is kept under a profile's id, which no other account has; the rest is put
/// away when its account leaves and comes back when that one signs in again (parked-data.ts on
/// the Mac). The Stremio login typed without a profile is a secret: it and its parked copies live
/// in `secrets`; the rest in `store`.
public struct DeviceOwner: Sendable {
    public static let stremio = "authKey"
    public static let posters = "introPosters"
    public static let lastProfile = "lastProfile"
    private static let owner = "accountOwner"
    private static let owned = [stremio]
    private static func away(_ account: String, _ key: String) -> String { "away.\(account).\(key)" }

    private let store: Store
    private let secrets: Store

    public init(store: Store, secrets: Store) { self.store = store; self.secrets = secrets }

    public var current: String? { store.string(Self.owner) }

    /// A device already signed in before this was kept: what it keeps is that account's.
    public func settle(_ account: String?) {
        if let account, current == nil { store.set(account, for: Self.owner) }
    }

    /// `account` signed in: the one before it takes its things along. What belongs to nobody (a
    /// device used with Stremio alone) stays for the newcomer. True when another account was on until now.
    @discardableResult
    public func arrive(_ account: String) -> Bool {
        let before = current
        if before == account { return false }
        if before != nil { leave() }
        store.set(account, for: Self.owner)
        for k in Self.owned {
            if let v = secrets.string(Self.away(account, k)) {
                secrets.set(v, for: k)
                secrets.remove(Self.away(account, k))
            }
        }
        return before != nil
    }

    /// Signed out: kept for the account's return, or gone for good when the account is (`erase`).
    public func leave(erase: Bool = false) {
        let account = current
        store.remove(Self.owner)
        store.remove(Self.posters)
        for k in Self.owned {
            if let account, !erase, let v = secrets.string(k) { secrets.set(v, for: Self.away(account, k)) }
            secrets.remove(k)
        }
        if erase { store.remove(Self.lastProfile) }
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
