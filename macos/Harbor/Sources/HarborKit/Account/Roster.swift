import Foundation

// The household's profiles as the sync server carries them (the plain, readable `profiles`
// section): what is read from the document and what is written back to it. The calls to the
// server are not here.

/// A Harbor profile.
public struct Profile: Hashable, Sendable {
    public var syncId: String
    public var name: String
    public var avatar: String?
    public var color: String
    public var isPrimary: Bool
    /// The profile whose Stremio login this one uses (its syncId), if it shares one.
    public var shareWith: String?
    /// A kid profile: held to the Kids pages, and the Mac doesn't offer it a Stremio login of its own.
    public var kid: Bool
    /// A kid profile's daily watching limit, if it has one.
    public var curfewMinutes: Int?
    /// A kid profile's age, which decides how old its films may be meant for.
    public var age: Int?
    /// The places its sidebar leaves out until its PIN is typed (lockable-tabs.ts keys).
    public var lockedTabs: Set<String>
    /// On the settings the household shares; false keeps settings of its own.
    public var settingsLinked: Bool
    /// When it was made, in milliseconds, where that is known.
    public var createdAt: Int?

    public init(
        syncId: String, name: String, avatar: String? = nil, color: String, isPrimary: Bool, shareWith: String? = nil,
        kid: Bool = false, curfewMinutes: Int? = nil, age: Int? = nil, lockedTabs: Set<String> = [], settingsLinked: Bool = true, createdAt: Int? = nil
    ) {
        self.syncId = syncId; self.name = name; self.avatar = avatar; self.color = color; self.isPrimary = isPrimary
        self.shareWith = shareWith; self.kid = kid; self.curfewMinutes = curfewMinutes; self.age = age
        self.lockedTabs = lockedTabs; self.settingsLinked = settingsLinked; self.createdAt = createdAt
    }
}

/// The profile that holds the Stremio login `id` uses: itself, or the one its link leads to
/// (shared-login.ts on the Mac). What the login's cloud holds with no record of its own is that
/// profile's, whoever is primary. Links that lead in a circle are settled on the primary.
public func loginHolder(_ profiles: [Profile], _ id: String) -> String {
    var seen: [String] = []
    var at = id
    while !seen.contains(at) {
        seen.append(at)
        guard let next = profiles.first(where: { $0.syncId == at })?.shareWith else { return at }
        if next == at || !profiles.contains(where: { $0.syncId == next }) { return at }
        at = next
    }
    let circle = Array(seen[seen.firstIndex(of: at)!...])
    if let primary = circle.first(where: { x in profiles.contains { $0.syncId == x && $0.isPrimary } }) { return primary }
    return circle.dropFirst().reduce(circle[0]) { $1.isBefore($0) ? $1 : $0 }
}

/// Who takes over the login `id` holds when that profile goes; nil when nobody else uses it.
public func loginHeir(_ profiles: [Profile], _ id: String) -> String? {
    let users = profiles.filter { $0.syncId != id && loginHolder(profiles, $0.syncId) == id }
    return (users.first { $0.isPrimary } ?? users.first { !$0.kid } ?? users.first)?.syncId
}

/// The household's profiles from a `profiles` document (or the copy kept of one).
public func parseRoster(_ v: JSON?) -> [Profile] {
    let list: [JSON]
    switch v {
    case .object(let o)?: list = o["profiles"]?.array ?? []
    case .array(let a)?: list = a
    default: return []
    }
    var out: [Profile] = []
    for e in list {
        guard let o = e.object else { continue }
        if let d = o["deletedAt"]?.text, d != "null" { continue }
        guard let syncId = o["syncId"]?.text else { continue }
        let kid = o["kid"]?.object
        out.append(Profile(
            syncId: syncId,
            name: o["name"]?.text ?? "Profile",
            avatar: o["avatar"]?.text.flatMap { $0 != "null" ? $0 : nil },
            color: o["color"]?.text ?? "#888888",
            isPrimary: o["isPrimary"]?.text == "true",
            shareWith: o["shareStremioWith"]?.text.flatMap { $0 != "null" && !$0.isBlank ? $0 : nil },
            kid: kid != nil,
            curfewMinutes: kid?["curfewMinutes"]?.text?.toInt,
            age: kid?["age"]?.text?.toInt,
            lockedTabs: Set((o["lockedTabs"]?.object ?? JSON.Object()).compactMap { k, v in v.text == "true" ? k : nil }),
            settingsLinked: o["settingsLinked"]?.text != "false",
            createdAt: o["createdAt"]?.int
        ))
    }
    return out
}

/// The profiles removed from the account, on any device: a removed one stays on the document, marked.
public func removedProfiles(_ v: JSON?) -> Set<String> {
    var gone = Set<String>()
    for e in v?.object?["profiles"]?.array ?? [] {
        guard let o = e.object, o["deletedAt"]?.text != nil, let id = o["syncId"]?.text else { continue }
        gone.insert(id)
    }
    return gone
}

/// Whether a preference is kept for one of `profiles`: its id is a part of the key ("curfew.<id>", "speed.<id>.<show>").
public func keptFor(_ key: String, _ profiles: Set<String>) -> Bool {
    key.utf8.split(omittingEmptySubsequences: false, whereSeparator: { $0 == 0x2E || $0 == 0x2F })
        .contains { profiles.contains(String(decoding: $0, as: UTF8.self)) }
}

/// The copy kept for offline launches. A set's keys are written in order, which Kotlin's insertion order was not.
public func encodeRoster(_ list: [Profile]) -> String {
    JSON.array(list.map { p in
        var o: JSON.Object = ["syncId": .string(p.syncId), "name": .string(p.name)]
        if let avatar = p.avatar { o["avatar"] = .string(avatar) }
        o["color"] = .string(p.color)
        o["isPrimary"] = .bool(p.isPrimary)
        if let share = p.shareWith { o["shareStremioWith"] = .string(share) }
        if p.kid {
            var kid = JSON.Object()
            if let minutes = p.curfewMinutes { kid["curfewMinutes"] = JSON(minutes) }
            if let age = p.age { kid["age"] = JSON(age) }
            o["kid"] = .object(kid)
        }
        if !p.lockedTabs.isEmpty {
            var tabs = JSON.Object()
            for k in p.lockedTabs.sorted() { tabs[k] = .bool(true) }
            o["lockedTabs"] = .object(tabs)
        }
        if !p.settingsLinked { o["settingsLinked"] = .bool(false) }
        if let made = p.createdAt { o["createdAt"] = JSON(made) }
        return .object(o)
    }).serialized
}

/// The roster `value` with profile `syncId` linked to `shareWith`'s Stremio login (nil: its own)
/// and stamped `now`; every other field and profile as it was. Nil when the profile isn't there.
public func withShare(_ value: JSON.Object, syncId: String, shareWith: String?, now: Int) -> JSON.Object? {
    guard let list = value["profiles"]?.array else { return nil }
    func idOf(_ e: JSON) -> String? { e.object?["syncId"]?.text }
    if !list.contains(where: { idOf($0) == syncId }) { return nil }
    let next = list.map { e -> JSON in
        guard idOf(e) == syncId, var o = e.object else { return e }
        o["shareStremioWith"] = shareWith.map(JSON.string) ?? .null
        o["updatedAt"] = JSON(now)
        return .object(o)
    }
    return value.setting([("profiles", .array(next))])
}
