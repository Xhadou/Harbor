import Foundation

/// The order of a profile's addons, changed as one step, and the last five orders kept in case
/// (addons-store/reorder.ts).
public enum AddonOrder {
    public struct Backup: Hashable, Sendable, Identifiable {
        public let at: Date
        public let urls: [String]
        public let names: [String]
        public var id: Date { at }
    }

    public enum Step: Sendable { case checking, saving, verifying }

    public enum Failure: Error, Equatable, Sendable {
        /// The new list is not the old one in another order: nothing was written.
        case notTheSame
        case unreachable
        /// Changed on another device meanwhile: nothing was written.
        case changed
        case notWritten
        case unconfirmed
        case otherOrder
    }

    public static func move<T>(_ list: [T], from: Int, to: Int) -> [T] {
        let target = max(0, min(list.count - 1, to))
        guard list.indices.contains(from), from != target else { return list }
        var next = list
        next.insert(next.remove(at: from), at: target)
        return next
    }

    /// The same addons, each as often and unchanged.
    public static func sameItems(_ a: [JSON.Object], _ b: [JSON.Object]) -> Bool {
        guard a.count == b.count else { return false }
        var left = a
        for item in b {
            guard let i = left.firstIndex(of: item) else { return false }
            left.remove(at: i)
        }
        return true
    }

    /// `items` in the order of `urls`; those it doesn't name keep theirs at the end.
    public static func apply(_ items: [JSON.Object], _ urls: [String]) -> [JSON.Object] {
        var left = items, out: [JSON.Object] = []
        for url in urls { if let i = left.firstIndex(where: { AddonManager.urlOf($0) == url }) { out.append(left.remove(at: i)) } }
        return out + left
    }

    /// Writes `next` in the place of `baseline`: only when the shelf still holds that, and read back after.
    public static func save(_ shelf: AddonShelf, baseline: [JSON.Object], next: [JSON.Object], step: @Sendable (Step) async -> Void = { _ in }, backUp: @Sendable () async -> Void) async throws(Failure) {
        await step(.checking)
        guard !baseline.isEmpty, sameItems(baseline, next) else { throw .notTheSame }
        guard let fresh = try? await shelf.read() else { throw .unreachable }
        guard sameItems(baseline, fresh) else { throw .changed }
        await backUp()
        await step(.saving)
        do { try await shelf.write(before: fresh, next: next) } catch { throw .notWritten }
        await step(.verifying)
        guard let after = try? await shelf.read() else { throw .unconfirmed }
        guard after.map(AddonManager.urlOf) == next.map(AddonManager.urlOf) else { throw .otherOrder }
    }

    // MARK: Backups

    static func key(_ profile: String) -> String { "addonOrderBackups.\(profile)" }

    /// Kept with the keys: an addon's address can hold one.
    public static func backups(_ secrets: Store, _ profile: String) -> [Backup] {
        (secrets.string(key(profile)).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { b in
            guard let at = b["at"]?.double, let urls = b.object?.strings("urls"), let names = b.object?.strings("names") else { return nil }
            return Backup(at: Date(timeIntervalSince1970: at / 1000), urls: urls, names: names)
        }
    }

    public static func backUp(_ items: [JSON.Object], _ secrets: Store, _ profile: String, now: Date) {
        guard !items.isEmpty else { return }
        let new = Backup(at: now, urls: items.compactMap(AddonManager.urlOf), names: items.map(AddonManager.nameOf))
        let all = [new] + backups(secrets, profile)
        secrets.set(JSON.array(all.prefix(5).map { b in
            ["at": JSON((b.at.timeIntervalSince1970 * 1000).rounded()), "urls": .array(b.urls.map(JSON.string)), "names": .array(b.names.map(JSON.string))]
        }).serialized, for: key(profile))
    }
}

/// Addons switched off on this Mac: they stay in the account, and nothing is asked of them here.
public enum AddonSwitches {
    static func key(_ profile: String) -> String { "addonsOff.\(profile)" }

    public static func off(_ secrets: Store, _ profile: String) -> Set<String> {
        Set((secrets.string(key(profile)).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap(\.string))
    }

    public static func set(_ url: String, on: Bool, _ secrets: Store, _ profile: String) {
        var all = off(secrets, profile)
        if on { all.remove(url) } else { all.insert(url) }
        if all.isEmpty { secrets.remove(key(profile)) } else { secrets.set(JSON.array(all.sorted().map(JSON.string)).serialized, for: key(profile)) }
    }
}

/// What a link to an addon would do to a profile's list (install-modal.tsx).
public enum AddonInstall {
    public enum Match: Equatable, Sendable {
        case new
        /// The same addon with other options, at this address now.
        case update(String)
        /// Another addon from the same address: most likely the same, set up again.
        case replace(String, name: String)
        /// Exactly this is there already.
        case there
    }

    /// Host and path without the manifest or the options' page: two addons of one host stay two.
    static func place(_ url: String) -> String? {
        guard let u = URLComponents(string: url), let host = u.host?.lowercased() else { return nil }
        var path = u.percentEncodedPath
        for end in ["/manifest.json", "/configure"] where path.lowercased().hasSuffix(end) { path.removeLast(end.count) }
        while path.hasSuffix("/") { path.removeLast() }
        return host + (u.port.map { ":\($0)" } ?? "") + path
    }

    /// `managed`: the address whose options are being set.
    public static func match(_ found: JSON.Object, in list: [JSON.Object], managed: String? = nil) -> Match {
        guard let url = AddonManager.urlOf(found), let id = AddonManager.idOf(found) else { return .new }
        if list.contains(where: { AddonManager.urlOf($0) == url }) { return .there }
        if let managed, let old = list.first(where: { AddonManager.urlOf($0) == managed }) {
            return AddonManager.idOf(old) == id ? .update(managed) : .replace(managed, name: AddonManager.nameOf(old))
        }
        // One addon can be there twice with different options; then neither gives way unasked.
        let same = list.filter { AddonManager.idOf($0) == id }
        if same.count == 1, let old = AddonManager.urlOf(same[0]) { return .update(old) }
        if same.isEmpty, let p = place(url), let old = list.first(where: { AddonManager.urlOf($0).flatMap(place) == p }), let u = AddonManager.urlOf(old) {
            return .replace(u, name: AddonManager.nameOf(old))
        }
        return .new
    }

    public static func apply(_ found: JSON.Object, _ match: Match, to list: [JSON.Object]) -> [JSON.Object]? {
        switch match {
        case .new: AddonManager.add(list, found)
        case .update(let old), .replace(let old, _): AddonManager.replace(list, url: old, with: found)
        case .there: nil
        }
    }
}
