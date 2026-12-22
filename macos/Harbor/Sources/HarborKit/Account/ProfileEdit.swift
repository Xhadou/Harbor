import Foundation

// Changes to the household's profiles, made on the roster document (the `profiles` section) as
// the Mac's profile editor makes them (src/lib/profile-sync/roster.ts `toWire`): only the profile
// changed is touched, stamped with the time, and every field this build doesn't know is kept.
// Each returns the new document, or nil when the change can't be made.

/// The Mac's profile colours (profiles.tsx PROFILE_COLORS).
public let profileColours: [(hex: String, name: String)] = [
    ("#7dd3fc", "Sky"), ("#60a5fa", "Blue"), ("#a78bfa", "Violet"), ("#f472b6", "Pink"), ("#fb7185", "Rose"),
    ("#fb923c", "Orange"), ("#fbbf24", "Amber"), ("#a3e635", "Lime"), ("#34d399", "Green"), ("#22d3ee", "Cyan"),
]

/// A kid profile's daily limits, as the Mac offers them (kids-setup-panel.tsx).
public let dailyLimits: [Int?] = [nil, 30, 60, 90, 120, 180]

/// The ages the Mac offers for a kid profile (kids-setup-panel.tsx).
public let kidAges: [Int] = [3, 5, 7, 9, 12]

public func dailyLimitLabel(_ minutes: Int?) -> String {
    switch minutes {
    case nil: "No limit"
    case 60: "1 hour a day"
    case 90: "1½ hours a day"
    case let m?: m % 60 == 0 ? "\(m / 60) hours a day" : "\(m) minutes a day"
    }
}

/// The first of the Mac's colours no profile has yet, as the Mac picks one.
public func freeColour(taken: [String]) -> String {
    profileColours.map(\.hex).first { !taken.contains($0) } ?? profileColours[taken.count % profileColours.count].hex
}

public func colourName(_ hex: String) -> String {
    profileColours.first { $0.hex.lowercased() == hex.lowercased() }?.name ?? "Your own"
}

/// A new profile's id, in the Mac's shape (roster.ts `newSyncId`).
public func newSyncId() -> String { "s_" + UUID().uuidString.lowercased() }

private let nameMax = 32
public let kidAge = 7

private func idOf(_ e: JSON) -> String? { e.object?["syncId"]?.text }

private func live(_ e: JSON) -> Bool {
    guard let d = e.object?["deletedAt"] else { return true }
    return d == .null
}

private func profilesOf(_ value: JSON.Object) -> [JSON] { value["profiles"]?.array ?? [] }

private func cleanName(_ name: String) -> String? {
    let n = name.trimmed.take(nameMax)
    return n.isEmpty ? nil : n
}

/// The document with `syncId`'s live profile changed by `change` (nil refuses) and stamped `now`.
private func editOne(_ value: JSON.Object, _ syncId: String, _ now: Int, _ change: (JSON.Object) -> [(String, JSON)]?) -> JSON.Object? {
    let list = profilesOf(value)
    guard let at = list.firstIndex(where: { idOf($0) == syncId && live($0) }), let target = list[at].object,
          let changes = change(target) else { return nil }
    var next = list
    next[at] = .object(target.setting(changes + [("updatedAt", JSON(now))]))
    return value.setting([("profiles", .array(next))])
}

/// Adds a profile, as the Mac's `createProfile`: not the primary, on the login the primary uses,
/// not a kid. The first profile on an account with none is its primary.
public func addProfile(_ value: JSON.Object, syncId: String, name: String, colour: String, avatar: String?, now: Int) -> JSON.Object? {
    guard let clean = cleanName(name) else { return nil }
    let list = profilesOf(value)
    if list.contains(where: { idOf($0) == syncId }) { return nil }
    let household = parseRoster(.object(value))
    let login = household.first { $0.isPrimary }.map { loginHolder(household, $0.syncId) }
    let first = !list.contains(where: live)
    var profile: JSON.Object = [
        "syncId": .string(syncId), "name": .string(clean), "avatar": avatar.map(JSON.string) ?? .null, "color": .string(colour),
        "isPrimary": .bool(first), "kid": .null, "hideContent": .null, "lockedTabs": .null, "settingsLinked": .bool(true),
    ]
    if !first, let login { profile["shareStremioWith"] = .string(login) }
    profile["createdAt"] = JSON(now)
    profile["updatedAt"] = JSON(now)
    profile["deletedAt"] = .null
    return value.setting([("profiles", .array(list + [.object(profile)]))])
}

public func renameProfile(_ value: JSON.Object, syncId: String, name: String, now: Int) -> JSON.Object? {
    guard let clean = cleanName(name) else { return nil }
    return editOne(value, syncId, now) { _ in [("name", .string(clean))] }
}

/// A colour of its own: the picture goes, and the profile shows its initial on the colour.
public func setProfileColour(_ value: JSON.Object, syncId: String, colour: String, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { _ in [("color", .string(colour)), ("avatar", .null)] }
}

/// The picture put back beside a changed colour, whichever kind it is.
public func keepPicture(_ value: JSON.Object, syncId: String, picture: String) -> JSON.Object? {
    var list = profilesOf(value)
    guard let at = list.firstIndex(where: { idOf($0) == syncId && live($0) }), let p = list[at].object else { return nil }
    list[at] = .object(p.setting([("avatar", .string(picture))]))
    return value.setting([("profiles", .array(list))])
}

/// One of the pictures bundled with the apps ("/avatars/…" or "/kids/avatars/…"), the only kind every device can show.
public func setProfilePicture(_ value: JSON.Object, syncId: String, avatar: String, now: Int) -> JSON.Object? {
    if !avatar.startsWith("/avatars/") && !avatar.startsWith("/kids/avatars/") { return nil }
    return editOne(value, syncId, now) { _ in [("avatar", .string(avatar))] }
}

/// Kids on or off. Never the primary; a kid's age and limit are kept while it stays one.
public func setKid(_ value: JSON.Object, syncId: String, on: Bool, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { p in
        if p["isPrimary"]?.text == "true" { return nil }
        if !on { return [("kid", .null)] }
        if p["kid"]?.object != nil { return [] }
        return [("kid", ["age": JSON(kidAge), "curfewMinutes": .null])]
    }
}

public func setKidAge(_ value: JSON.Object, syncId: String, age: Int, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { p in
        guard let kid = p["kid"]?.object else { return nil }
        return [("kid", .object(kid.setting([("age", JSON(age))])))]
    }
}

/// A kid profile's daily limit in minutes; nil for none.
public func setDailyLimit(_ value: JSON.Object, syncId: String, minutes: Int?, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { p in
        guard let kid = p["kid"]?.object else { return nil }
        let age = kid["age"]?.text?.toInt ?? kidAge
        return [("kid", .object(kid.setting([("age", JSON(age)), ("curfewMinutes", minutes.map { JSON($0) } ?? .null)])))]
    }
}

/// Takes a profile off the account. It stays on the roster marked removed (a tombstone, as
/// roster-section.ts `noteProfileDeleted` leaves), or a device that still has it sends it back.
/// Never the primary, and never the profile that is on. A Stremio login it held for others goes
/// to `heir` (`loginHeir`), whom they are linked to instead; nil refuses a roster on which
/// someone else would now take it over.
public func removeProfile(_ value: JSON.Object, syncId: String, active: String?, heir: String?, now: Int) -> JSON.Object? {
    if syncId == active { return nil }
    let household = parseRoster(.object(value))
    if loginHeir(household, syncId) != heir { return nil }
    guard var next = editOne(value, syncId, now, { p in
        p["isPrimary"]?.text == "true" ? nil : [("deletedAt", JSON(now))]
    }) else { return nil }
    guard let heir else { return next }
    for p in household {
        if p.syncId == syncId || loginHolder(household, p.syncId) != syncId { continue }
        guard let changed = withShare(next, syncId: p.syncId, shareWith: heir != p.syncId ? heir : nil, now: now) else { return nil }
        next = changed
    }
    return next
}

// MARK: Locks and scope

/// The sidebar's places a profile can put behind its PIN, by the current app's names (lockable-tabs.ts).
public let lockableTabs: [(key: String, name: String)] = [
    ("discover", trKey("Discover")), ("movies", trKey("Movies")), ("shows", trKey("Shows")), ("sports", trKey("Sports")),
    ("anime", trKey("Anime")), ("liveTv", trKey("Live TV")), ("calendar", trKey("Calendar")), ("library", trKey("My Library")),
    ("addons", trKey("Addons")),
]

/// Which places wait for the PIN. As the current app writes it: every place named, or null when none does.
public func setLockedTabs(_ value: JSON.Object, syncId: String, tabs: Set<String>, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { p in
        if tabs.isEmpty { return [("lockedTabs", .null)] }
        // A place a newer build added stays as it was.
        let kept = p["lockedTabs"]?.object ?? JSON.Object()
        return [("lockedTabs", .object(kept.setting(lockableTabs.map { ($0.key, JSON.bool(tabs.contains($0.key))) })))]
    }
}

/// On the household's shared settings, or on its own.
public func setSettingsLinked(_ value: JSON.Object, syncId: String, linked: Bool, now: Int) -> JSON.Object? {
    editOne(value, syncId, now) { _ in [("settingsLinked", .bool(linked))] }
}
