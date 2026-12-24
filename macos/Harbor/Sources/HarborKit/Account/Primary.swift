import Foundation

// A profile made whole in one change, and the primary role handed to another profile
// (profiles.tsx `createProfile` and `setPrimary`, profile-sync/primary-handover.ts).

/// What the new-profile form came to.
public struct ProfileDraft: Hashable, Sendable {
    public struct Kid: Hashable, Sendable {
        public var age = kidAge
        public var minutes: Int?
        public init(age: Int = kidAge, minutes: Int? = nil) { self.age = age; self.minutes = minutes }
    }

    public var name = ""
    public var colour: String
    /// One of the apps' pictures, or an address; nil shows the initials, or a picture kept on this Mac.
    public var avatar: String?
    public var kid: Kid?
    public var lockedTabs: Set<String> = []
    /// On the primary's Stremio login, or one of its own.
    public var shares = true
    public var settingsLinked = true

    public init(colour: String) { self.colour = colour }

    public var ready: Bool { !name.trimmed.isEmpty }
}

public func addProfile(_ value: JSON.Object, syncId: String, _ d: ProfileDraft, now: Int) -> JSON.Object? {
    guard var next = addProfile(value, syncId: syncId, name: d.name, colour: d.colour, avatar: d.avatar, now: now) else { return nil }
    func then(_ change: (JSON.Object) -> JSON.Object?) -> Bool {
        guard let changed = change(next) else { return false }
        next = changed
        return true
    }
    if let kid = d.kid {
        guard then({ setKid($0, syncId: syncId, on: true, now: now) }), then({ setKidAge($0, syncId: syncId, age: kid.age, now: now) }),
              then({ setDailyLimit($0, syncId: syncId, minutes: kid.minutes, now: now) }) else { return nil }
    } else if !d.lockedTabs.isEmpty {
        guard then({ setLockedTabs($0, syncId: syncId, tabs: d.lockedTabs, now: now) }) else { return nil }
    }
    // A child stays on the login and the settings of the household: the form shows neither choice for one.
    if d.kid == nil {
        if !d.shares, parseRoster(.object(next)).first(where: { $0.syncId == syncId })?.shareWith != nil {
            guard then({ withShare($0, syncId: syncId, shareWith: nil, now: now) }) else { return nil }
        }
        if !d.settingsLinked { guard then({ setSettingsLinked($0, syncId: syncId, linked: false, now: now) }) else { return nil } }
    }
    return next
}

/// The role goes to `syncId`: never to a child, and nobody's Stremio login changes hands with it.
public func setPrimary(_ value: JSON.Object, syncId: String, now: Int) -> JSON.Object? {
    guard let list = value["profiles"]?.array else { return nil }
    let household = parseRoster(.object(value))
    guard let to = household.first(where: { $0.syncId == syncId }), !to.isPrimary, !to.kid else { return nil }
    return value.setting([("profiles", .array(list.map { e in
        guard let p = e.object, let id = p["syncId"]?.text, household.contains(where: { $0.syncId == id }) else { return e }
        let was = p["isPrimary"]?.text == "true"
        guard id == syncId || was else { return e }
        return .object(p.setting([("isPrimary", .bool(id == syncId)), ("updatedAt", JSON(now))] + (id == syncId ? [("kid", .null)] : [])))
    }))])
}

/// The API keys the next primary needs of its own before it has the role.
public struct KeyHandover: Hashable, Sendable {
    /// To write into its settings.
    public var write: [String: String] = [:]
    /// Keys it had of its own that differ: the old primary keeps its own of these, and follows the new one for the rest.
    public var differ: Set<String> = []

    /// A key it hasn't filled in stays the household's.
    public init(_ fields: [String], borrows: (String) -> Bool, theirs: (String) -> String?, own: (String) -> String?) {
        for f in fields {
            let old = theirs(f)?.trimmed ?? "", held = own(f)?.trimmed ?? "", mine = borrows(f) ? "" : held
            if !mine.isEmpty, mine != old { differ.insert(f) }
            let next = mine.isEmpty ? old : mine
            if next != held { write[f] = next }
        }
    }
}

extension Trackers {
    /// Every sign-in a profile takes from the primary or has of its own.
    static let signinItems: [String] = Tracker.allCases.map(\.key) + [LivePlaylists.key, SportsKey.key, PublicMetaDb.key, Letterboxd.key]

    /// Whether `profile` chose the primary's, as far as it is known; also while the role changes hands.
    public func borrows(_ profile: String, _ item: String) -> Bool { choicesOf(profile)[item]?.v != "own" }

    /// A profile made here starts on sign-ins and keys of its own; a child on the household's keys.
    public func startFresh(_ profile: String, kid: Bool) {
        for item in Self.signinItems + (kid ? [] : keyFields) { startOnOwn(profile, item) }
    }

    /// The role went from `old` to `next`. A connection is moved, never copied: a token renewed by one copy ends
    /// the other. What `next` had of its own it keeps, and so does `old`. `differ`: `KeyHandover`'s.
    public func handOver(from old: String, to next: String, differ: Set<String>) {
        var moved: [String: String?] = [:], choice: [String: String] = [:]
        for item in Self.signinItems {
            let borrowed = borrows(next, item)
            if borrowed { moved[item] = .some(entries(old)[item]?.v) }
            choice[item] = borrowed ? "primary" : "own"
        }
        for f in keyFields { choice[f] = differ.contains(f) ? "own" : "primary" }
        take(old, next, moved, choice)
    }
}
