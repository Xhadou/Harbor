import Foundation

/// Who of the account watched each title last (watched-by.ts, watched-by-merge.ts): one document for
/// the whole account, sealed, `{ mediaId: { p: syncId, t: ms } }`.
public enum WatchedBy {
    public static let most = 300

    /// The first builds kept a bare profile id.
    static func who(_ entry: JSON) -> (profile: String, at: Int)? {
        if let p = entry.string { return p.isEmpty ? nil : (p, 0) }
        guard let o = entry.object, let p = o["p"]?.string, !p.isEmpty else { return nil }
        return (p, o["t"]?.looseInt ?? 0)
    }

    public static func read(_ doc: JSON.Object?) -> [String: String] {
        (doc ?? JSON.Object()).reduce(into: [:]) { out, e in if let w = who(e.value) { out[e.key] = w.profile } }
    }

    /// The title is this profile's now, and its time goes on as it watches on. `waited`: since `t`, so whoever watched it
    /// meanwhile stays; what plays now counts also where another device's clock runs ahead. Past `most`, the longest ago go.
    static func note(_ doc: inout JSON.Object, title: String, profile: String, at t: Int, waited: Bool = false) -> Bool {
        let had = doc[title].flatMap(who)
        if let had, had.at >= t, waited || had.profile == profile { return false }
        doc[title] = .object(["p": .string(profile), "t": JSON(max(t, (had?.at ?? 0) + 1))])
        trim(&doc, to: most)
        return true
    }

    static func trim(_ doc: inout JSON.Object, to n: Int) {
        guard doc.count > n else { return }
        let old = doc.map { ($0.key, who($0.value)?.at ?? -1) }.stableSorted { $0.1 > $1.1 }.dropFirst(n)
        for (k, _) in old { doc[k] = nil }
    }

    /// The other profile whose face goes on a Continue Watching card: one in the same Stremio
    /// library, where the profiles aren't kept apart.
    public static func onCard(_ watcher: String?, active: Profile, profiles: [Profile], settings: JSON.Object?) -> Profile? {
        guard let watcher, watcher != active.syncId, let other = profiles.first(where: { $0.syncId == watcher }),
              loginHolder(profiles, watcher) == loginHolder(profiles, active.syncId),
              !LibraryShare.separates(settings) else { return nil }
        return other
    }
}

extension Vault {
    public func watchedBy() -> [String: String] { WatchedBy.read(open("account", "sealed.watchedby")?.object) }

    /// False when this Mac can't seal for the account. `since`: where it couldn't be said then.
    public func recordWatchedBy(_ syncId: String, title: String, since: Int? = nil) async throws -> Bool {
        let t = since ?? now()
        return try await editSealedIf("account", "sealed.watchedby") { WatchedBy.note(&$0, title: title, profile: syncId, at: t, waited: since != nil) }
    }
}
