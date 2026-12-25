import CryptoKit
import Foundation

/// profile-password.ts, so a PIN set on the Mac opens here and the other way round: the hex
/// SHA-256 of "harbor-profile-v1|<pin>".
public func pinHash(_ pin: String) -> String {
    SHA256.hash(data: Data("harbor-profile-v1|\(pin)".utf8)).map { String(format: "%02x", $0) }.joined()
}

/// A PIN as it travels in a profile's vault: its hash (nil: taken off) and when it was changed.
public struct SharedPin: Hashable, Sendable {
    public var t: Int
    public var hash: String?

    public init(t: Int, hash: String?) { self.t = t; self.hash = hash }

    public var json: JSON.Object { ["t": JSON(t), "v": hash.map(JSON.string) ?? .null] }

    /// As the Mac's: with the same time, one of the two wins on every device.
    public func newerThan(_ other: SharedPin?) -> Bool {
        guard let other else { return true }
        return t > other.t || (t == other.t && other.hash.orEmpty.isBefore(hash.orEmpty))
    }

    /// The vault's `pin` or `parentPin`; nil when the profile never had one.
    public static func of(_ vault: JSON?, _ field: String) -> SharedPin? {
        guard let o = vault?.object?[field]?.object, let t = o["t"]?.looseInt else { return nil }
        return SharedPin(t: t, hash: o["v"]?.string)
    }
}

/// The profiles' own PINs on this Mac (Pins.kt `PinStore`): what the vaults said last, or a change
/// made here on its way there. Kept in `store` as "t|hash" under "sharedPin.<syncId>".
public final class PinStore: Sendable {
    private let store: Store
    private let now: @Sendable () -> Int

    public init(store: Store, now: @escaping @Sendable () -> Int = nowMs) { self.store = store; self.now = now }

    public func entry(_ id: String) -> SharedPin? {
        guard let parts = store.string("sharedPin.\(id)")?.split(separator: "|", omittingEmptySubsequences: false),
              parts.count == 2, let t = Int(parts[0]) else { return nil }
        return SharedPin(t: t, hash: parts[1].isEmpty ? nil : String(parts[1]))
    }

    private func keep(_ id: String, _ pin: SharedPin) { store.set("\(pin.t)|\(pin.hash ?? "")", for: "sharedPin.\(id)") }

    public func has(_ id: String) -> Bool { entry(id)?.hash != nil }

    public func check(_ id: String, _ pin: String) -> Bool { entry(id)?.hash == pinHash(pin) }

    private func stamp(_ id: String) -> Int { max(now(), (entry(id)?.t ?? 0) + 1) }

    @discardableResult public func set(_ id: String, _ pin: String) -> SharedPin {
        let p = SharedPin(t: stamp(id), hash: pinHash(pin)); keep(id, p); return p
    }

    @discardableResult public func clear(_ id: String) -> SharedPin {
        let p = SharedPin(t: stamp(id), hash: nil); keep(id, p); return p
    }

    /// The id a child's parent PIN is kept under (kid-pin.ts keeps the two apart as well).
    public static func parent(_ id: String) -> String { "parent.\(id)" }

    /// A hash already known: a child's one PIN asked for on the way in as well, or no longer.
    @discardableResult public func keep(_ id: String, hash: String?) -> SharedPin {
        let p = SharedPin(t: stamp(id), hash: hash); keep(id, p); return p
    }

    /// What the profile's vault says, taken when it is newer than what is known here, and than what still waits.
    public func take(_ id: String, _ theirs: SharedPin) {
        if theirs.newerThan(entry(id)) { keep(id, theirs); store.remove(Self.waits(id)) }
    }

    private static func waits(_ id: String) -> String { "pinWaits.\(id)" }

    /// A change made here has still to reach the vault, however long that takes.
    public func owe(_ id: String) { store.set("1", for: Self.waits(id)) }

    /// The change that has still to go; nil when the vault has it.
    public func owed(_ id: String) -> SharedPin? { store.string(Self.waits(id)) == nil ? nil : entry(id) }

    /// The vault has `pin`, or a newer one. One set here meanwhile goes on waiting.
    public func sent(_ id: String, _ pin: SharedPin) { if entry(id) == pin { store.remove(Self.waits(id)) } }

    /// The profile is gone.
    public func forget(_ id: String) {
        for k in [id, Self.parent(id)] { store.remove("sharedPin.\(k)"); store.remove(Self.waits(k)) }
    }
}

/// Four digits are quickly run through, so what keeps a PIN is the waiting (Pins.kt `PinGuard`,
/// pin-guard.ts): five wrong tries are free, then each one more costs a wait that doubles from
/// 30 seconds up to 15 minutes. Kept in `store`, so a relaunch doesn't give the tries back.
public final class PinGuard: Sendable {
    private let store: Store
    private let now: @Sendable () -> Int

    static let freeTries = 5
    static let firstWaitMs = 30_000
    static let maxWaitMs = 15 * 60_000

    public init(store: Store, now: @escaping @Sendable () -> Int = nowMs) { self.store = store; self.now = now }

    private func key(_ id: String, _ parent: Bool) -> String { parent ? "pinTries.parent.\(id)" : "pinTries.own.\(id)" }

    private func read(_ key: String) -> (wrong: Int, until: Int) {
        let parts = store.string(key)?.split(separator: "|", omittingEmptySubsequences: false) ?? []
        return (parts.first.flatMap { Int($0) } ?? 0, parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
    }

    private func write(_ key: String, _ wrong: Int, _ until: Int) { store.set("\(wrong)|\(until)", for: key) }

    /// How long until this PIN may be tried again; 0 when it may be now.
    public func waitMs(_ id: String, parent: Bool = false) -> Int {
        let k = key(id, parent)
        let (wrong, until) = read(k)
        let left = until - now()
        if left <= Self.maxWaitMs { return max(0, left) }
        // The clock was set back: the wait starts over rather than lasting for days.
        write(k, wrong, now() + Self.maxWaitMs)
        return Self.maxWaitMs
    }

    /// Runs `verify` unless the PIN has to wait, and counts what it answers.
    public func guarded(_ id: String, parent: Bool = false, verify: () -> Bool) -> Bool {
        if waitMs(id, parent: parent) > 0 { return false }
        let k = key(id, parent)
        if verify() {
            store.remove(k)
            return true
        }
        let wrong = read(k).wrong + 1
        let over = wrong - Self.freeTries
        let wait = over < 0 ? 0 : min(Self.firstWaitMs << min(over, 10), Self.maxWaitMs)
        write(k, wrong, wait > 0 ? now() + wait : 0)
        return false
    }

    public func forget(_ id: String, parent: Bool = false) { store.remove(key(id, parent)) }
}
