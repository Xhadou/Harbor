import Foundation

/// Addons that are on this Mac alone: installed while the account they belong in couldn't be written. They are
/// used after the account's own. A Stremio account gets them when asked (addon-store.ts, move-to-account.ts),
/// Harbor's own as soon as it can be written.
public enum DeviceAddons {
    /// Their addresses can hold keys, so they lie with the secrets.
    static func key(_ profile: String) -> String { "addonsHere.\(profile)" }

    public static func list(_ secrets: Store, _ profile: String) -> [JSON.Object] {
        (secrets.string(key(profile)).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap(\.object).filter { AddonManager.urlOf($0) != nil }
    }

    public static func set(_ list: [JSON.Object], _ secrets: Store, _ profile: String) {
        if list.isEmpty { secrets.remove(key(profile)) } else { secrets.set(JSON.array(list.map { .object(slim($0)) }).serialized, for: key(profile)) }
    }

    /// In the place of the one it replaces, by its id, its address or `managed`; otherwise at the end.
    public static func put(_ found: JSON.Object, managed: String? = nil, in list: [JSON.Object]) -> [JSON.Object] {
        let id = AddonManager.idOf(found), url = AddonManager.urlOf(found)
        func same(_ a: JSON.Object) -> Bool {
            let u = AddonManager.urlOf(a)
            return AddonManager.idOf(a) == id || u == url || (managed != nil && u == managed)
        }
        let at = list.firstIndex(where: same) ?? list.count
        var out = list.filter { !same($0) }
        out.insert(found, at: min(at, out.count))
        return out
    }

    /// Those the account doesn't hold.
    public static func outside(_ account: [JSON.Object], _ here: [JSON.Object]) -> [JSON.Object] {
        let there = Set(account.compactMap(AddonManager.urlOf))
        return here.filter { AddonManager.urlOf($0).map { !there.contains($0) } ?? false }
    }

    /// Puts those kept here at the end of the Harbor account's own, once it can be written. Only what is
    /// there afterwards is taken off this Mac.
    public static func handOver(to shelf: AddonShelf, _ secrets: Store, _ profile: String) async {
        let here = list(secrets, profile)
        guard !shelf.stremio, !here.isEmpty, let before = try? await shelf.read() else { return }
        let next = here.reduce(before) { AddonManager.add($0, $1) ?? $0 }
        if next != before { guard (try? await shelf.write(before: before, next: next)) != nil else { return } }
        guard let after = try? await shelf.read() else { return }
        // Read again: one may have been installed meanwhile.
        set(outside(after, list(secrets, profile)), secrets, profile)
    }

    /// The addon with what it says of itself: a picture written into the address would fill the store.
    static func slim(_ a: JSON.Object) -> JSON.Object {
        guard var m = a.object("manifest") else { return a }
        for k in ["logo", "background"] where m.text(k)?.hasPrefix("data:") == true { m[k] = nil }
        var out = a
        out["manifest"] = .object(m)
        return out
    }

    public enum Failure: Error, Equatable, Sendable { case unreachable, notWritten, unconfirmed }

    public struct Moved: Equatable, Sendable {
        /// How many the account didn't have yet.
        public let count: Int
        /// Names of those that neither answered nor had said what they are: they stay.
        public let skipped: [String]
        /// What stays on this Mac.
        public let left: [JSON.Object]
    }

    /// Puts all of `here` at the end of the account's list, as each describes itself now, and reads it back.
    public static func move(
        _ here: [JSON.Object], to shelf: AddonShelf, ask: @escaping @Sendable (String) async -> JSON.Object?,
        step: @Sendable (AddonOrder.Step) async -> Void = { _ in }, backUp: @Sendable ([JSON.Object]) async -> Void
    ) async throws(Failure) -> Moved {
        await step(.checking)
        let ready = await withTaskGroup(of: (Int, JSON.Object?).self) { group in
            for (i, a) in here.enumerated() {
                group.addTask {
                    if let url = AddonManager.urlOf(a), let now = await ask(url) { return (i, now) }
                    return (i, a.object("manifest")?["resources"] != nil ? a : nil)
                }
            }
            var out = [JSON.Object?](repeating: nil, count: here.count)
            for await (i, a) in group { out[i] = a }
            return out
        }
        let left = zip(here, ready).filter { $1 == nil }.map(\.0), names = left.map(AddonManager.nameOf)
        guard let account = try? await shelf.read() else { throw .unreachable }
        var next = account
        for case let a? in ready { next = AddonManager.add(next, a) ?? next }
        let count = next.count - account.count
        guard count > 0 else { return Moved(count: 0, skipped: names, left: left) }
        await backUp(account)
        await step(.saving)
        do { try await shelf.write(before: account, next: next) } catch { throw .notWritten }
        await step(.verifying)
        guard let after = try? await shelf.read() else { throw .unconfirmed }
        let there = Set(after.compactMap(AddonManager.urlOf))
        guard next.dropFirst(account.count).allSatisfy({ AddonManager.urlOf($0).map(there.contains) ?? false }) else { throw .unconfirmed }
        return Moved(count: count, skipped: names, left: left)
    }
}
