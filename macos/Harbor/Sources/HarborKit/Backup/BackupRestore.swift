import Foundation

/// What a back-up file brings to one profile, sorted by where this app keeps it.
public struct BackupShare: Sendable {
    public var profile: String
    /// Plain settings with a new value, this Mac's among them.
    public var settings: [String: JSON] = [:]
    /// Settings with a document of their own, by field.
    public var arranged: [String: JSON] = [:]
    /// Keys and the other settings that are kept sealed.
    public var sealed: [String: JSON] = [:]
    public var signins: [String: String] = [:]
    /// Lists for the account's sealed documents: section, list, its entries by key.
    var lists: [(kept: BackupMaker.Kept, entries: [(key: String, value: JSON)])] = []
    /// As a list of addons holds them.
    public var addons: [JSON.Object] = []
    /// Everything this app takes over as it does from the app before it.
    private var rest: [String: String] = [:]

    /// The settings this app and the current one know; anything else in a file is an old build's.
    static let known: Set<String> = Set(macDefaultSettings.map(\.key)).union(SettingScope.deviceFields).union(SettingScope.sectionFields).subtracting(["defaultProfileId", "nuvioDefaultProfileId", "iptvPlaylists"])
    static let paths = ["downloadDir", "localSubtitleFolder", "streamCacheDir", "playbackCacheDir", "playerExternalMpvPath", "playerAnime4kFolder", "svpVpyPath"]
    static let taken = ["harbor.pageRows.", "harbor.pagecollrows.v1", "harbor.pinnedcatalogs.v1", "harbor.collections.", "harbor.search.recent", "harbor.reminders.",
                        "harbor.newEpisodes.dismissed.", "harbor.anime.detected.v2", "harbor.queue.v2.profile.", "harbor.player.prefs.v1", "harbor.player.chrome.profiles.v1",
                        "harbor.playback-history.v1.", "harbor.playback-online-source.v1.", "harbor.season-lock.v1", "harbor.hero-muted.v1", "harbor.hero-known-audio.v1", "harbor.together.name", "harbor.together.followHostExit",
                        "harbor.addons.disabled.", "harbor.addonOrderBackups", TasteBook.shared, VoyageBook.shared, MyList.key(""), SurprisePick.hidesKey]

    /// An empty one, to be filled from another profile (ProfileCopy.swift).
    init(profile: String) { self.profile = profile }

    // MARK: Whose is what

    /// The file's profiles that are the account's too, when it lists them and the primary restores it; else
    /// all of it goes to whoever is on, as in the current app. `profiles`: the account's.
    public static func of(_ file: BackupFile, active: Profile, profiles: [Profile]) -> [BackupShare] {
        let data = file.data
        let listed = object(data["harbor.profiles.v1"])
        let theirs = listed.array("profiles")?.compactMap(\.object) ?? []
        let ids = object(data["harbor.sync.idmap"])
        let known = theirs.compactMap { p -> (local: String, profile: Profile, own: Bool)? in
            guard let local = p.string("id"), let sync = ids.string(local), let mine = profiles.first(where: { $0.syncId == sync }) else { return nil }
            return (local, mine, p["settingsLinked"]?.bool == false)
        }
        let every = Set(theirs.compactMap { $0.string("id") })
        func of(_ local: String, _ p: Profile, own: Bool, all: Bool) -> BackupShare { BackupShare(only(data, local, every), p, own: own, primarys: !all || p.isPrimary) }
        if active.isPrimary, !known.isEmpty { return known.map { of($0.local, $0.profile, own: $0.own, all: true) } }
        if let me = known.first(where: { $0.profile.syncId == active.syncId }) { return [of(me.local, active, own: me.own, all: true)] }
        if let on = listed.string("activeId") ?? theirs.first?.string("id") {
            return [of(on, active, own: theirs.first { $0.string("id") == on }?["settingsLinked"]?.bool == false, all: false)]
        }
        return [BackupShare(gathered(data), active, own: false, primarys: true)]
    }

    /// What is `local`'s, under the id of whoever is on, with what is nobody's in particular.
    private static func only(_ data: [String: String], _ local: String, _ every: Set<String>) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in data {
            let id = k.substringAfterLast(".")
            if id == local { out[k.dropLast(id.count) + BackupMaker.me] = v } else if !every.contains(id), !isProfile(id) { out[k] = v }
        }
        return out
    }

    /// A file without a list of profiles: every profile's entries go to one, the longest of them where there are several (retargetProfileKeys).
    private static func gathered(_ data: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in data.sorted(by: { $0.key < $1.key }) {
            let id = k.substringAfterLast(".")
            let to = isProfile(id) ? k.dropLast(id.count) + BackupMaker.me : k == "harbor.watchlist.v1" ? "\(k).\(BackupMaker.me)" : k
            if let held = out[to], held.count >= v.count { continue }
            out[to] = v
        }
        return out
    }

    private static func isProfile(_ id: String) -> Bool { id == BackupMaker.me || id.wholeMatch(of: /p_[a-z0-9]+_[a-z0-9]+/) != nil }

    private static func object(_ text: String?) -> JSON.Object { text.flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object() }

    // MARK: One profile's

    /// `primarys`: the shared settings' keys are this profile's too.
    private init(_ d: [String: String], _ p: Profile, own: Bool, primarys: Bool) {
        profile = p.syncId
        let me = BackupMaker.me
        func json(_ key: String) -> JSON? { d[key].flatMap { try? JSON(parsing: $0) } }
        func first(_ keys: [String]) -> JSON.Object? { keys.lazy.compactMap { json($0)?.object }.first }

        // The copy in use is this profile's only in a file of one; the others are certain.
        let copies = own ? [me, "shared", "mirror"] : ["shared", "mirror", me]
        let document = first(copies.map { $0 == "mirror" ? "harbor.settings" : "harbor.settings.\($0)" }) ?? JSON.Object()
        for (k, v) in document {
            if BackupMaker.secretFields.contains(k) {
                // Files from before keys were kept apart hold them right in the settings.
                if primarys, let key = v.content { sealed[k] = .string(key) }
            } else if BackupMaker.openFields.contains(k) {
                if primarys, !v.isNull, v != "", v != [] { sealed[k] = v }
            } else if SettingScope.sectionFields.contains(k) {
                if v.object != nil { arranged[k] = v }
            } else if Self.known.contains(k), k != "secondaryPrivileges" || p.isPrimary {
                if Self.paths.contains(k), let path = v.content, !FileManager.default.fileExists(atPath: path) { continue }
                settings[k] = v
            }
        }
        let keys = primarys ? first(copies.map { BackupMaker.settingsKeys + $0 })?.object("fields") : nil
        for (k, v) in (keys ?? .init()).merging(json(BackupMaker.ownKeys + me)?.object ?? .init()) where BackupMaker.secretFields.contains(k) { if let key = v.content { sealed[k] = .string(key) } }
        for key in Self.signinKeys { signins[key] = (d["\(key).\(me)"] ?? d[key])?.nilIfBlank }

        for k in BackupMaker.kept {
            guard let held = json(k.key + me) else { continue }
            let entries = k.set ? (held.array ?? []).compactMap { $0.content.map { ($0, JSON.null) } } : (held.object ?? .init()).filter { !$0.value.isNull }.map { ($0.key, $0.value) }
            if !entries.isEmpty { lists.append((k, entries)) }
        }
        let kept = (json(BackupMaker.titles + me)?.array ?? []).compactMap(Self.title)
        if !kept.isEmpty { lists.append((.init(section: "sealed.library", name: "titles", key: BackupMaker.titles, set: false), kept)) }
        // In the order they were shown in: the arranged ones first.
        let order = (json("harbor.addonOrder")?.array ?? []).compactMap(\.string)
        let place = Dictionary(order.enumerated().map { ($1, $0) }) { a, _ in a }
        addons = (json(BackupMaker.addons + me)?.array ?? []).compactMap(\.object).filter { $0.content("transportUrl") != nil }
            .enumerated().sorted { (place[$0.element.string("transportUrl")!] ?? .max, $0.offset) < (place[$1.element.string("transportUrl")!] ?? .max, $1.offset) }
            .compactMap { a in a.element.object("manifest").flatMap { AddonManager.descriptor(url: a.element.string("transportUrl")!, manifest: $0) } }
        rest = d.filter { k, _ in Self.taken.contains(where: k.hasPrefix) }
    }

    /// Sign-ins a profile's vault carries (account-signins.ts SIGNIN_KEYS).
    static let signinKeys = Tracker.allCases.map(\.key) + [
        "harbor.publicmetadb.session.v1", "harbor.letterboxd.session.v1", "harbor.lastfm.v1.apiKey", "harbor.lastfm.v1.apiSecret", "harbor.lastfm.v1.sessionKey",
        "harbor.lastfm.v1.username", "harbor.sports.api-sports.v1", BackupFile.playlists,
    ]

    /// A title of a watchlist as the account keeps one (signed-out-stores.ts toTitle).
    private static func title(_ e: JSON) -> (key: String, value: JSON)? {
        let o = e.string.map { ["id": .string($0)] } ?? e.object ?? JSON.Object()
        guard let id = o.content("id") else { return nil }
        let series = o["type"].map { $0.string == "series" } ?? (id.contains(":tv:") || id.contains(":series:"))
        var out: JSON.Object = ["id": .string(id), "type": series ? "series" : "movie", "name": .string(o.string("name") ?? "")]
        if let poster = o.content("poster"), !poster.hasPrefix("data:") { out["poster"] = .string(poster) }
        if let imdb = o.string("imdbId"), imdb.wholeMatch(of: /tt\d+/) != nil { out["imdbId"] = .string(imdb) }
        out["addedAt"] = JSON(o["addedAt"]?.millis ?? 0)
        return (id, .object(out))
    }

    // MARK: Putting it back

    /// What this Mac keeps for the profile, over what is there.
    public func keep(store: any Store, secrets: any Store) {
        var local = rest
        local["harbor.profiles.v1"] = #"{"profiles":[{"id":"\#(BackupMaker.me)"}]}"#
        local["harbor.sync.idmap"] = JSON.object([BackupMaker.me: .string(profile)]).serialized
        let made = MemoryStore(), sealed = MemoryStore()
        var carry = CarryOver(OldApp(local: local), store: made, secrets: sealed, downloads: nil)
        _ = carry.run()
        for k in made.keys where k != "roster" {
            guard let new = made.string(k) else { continue }
            // Lists by title: another title's entry stays.
            let byTitle = ["sources.\(profile)", "tracks.\(profile)", SourceHistory.played(profile), SourceHistory.series(profile), SourceHistory.seasons].contains(k)
            store.set(byTitle ? Self.object(store.string(k)).merging(Self.object(new)).text : new, for: k)
        }
        for k in sealed.keys { if let v = sealed.string(k) { secrets.set(v, for: k) } }
    }
}

private extension JSON.Object {
    var text: String { JSON.object(self).serialized }
}

/// Puts a file's entries into one keyed list of a sealed document. Nothing in it is lost: an entry that
/// changed later than the file's stays, and what the file doesn't have stays too.
func putBack(_ next: inout JSON.Object, _ name: String, set: Bool, _ entries: [(key: String, value: JSON)], t now: Int) {
    let held = next[name]?.object
    let items = held?["items"]?.object ?? JSON.Object(), gone = held?["gone"]?.object ?? JSON.Object()
    var store = next[name]
    for (key, value) in entries {
        let own = value.millis ?? value["t"]?.millis ?? value["addedAt"]?.millis
        if let there = items[key]?["t"]?.millis, there >= own ?? 0 { continue }
        // One that was taken off since comes back: later than its removal.
        let t = max(own ?? now, (gone[key]?.millis ?? -1) + 1)
        var value = value
        if own != nil, t != own { if value.object == nil { value = JSON(t) } else if case .object(var o) = value, o["t"] != nil { o["t"] = JSON(t); value = .object(o) } }
        store = keyedWith(store, key: key, t: t, value: value, set: set)
    }
    if let store { next[name] = store }
}

extension Vault {
    /// The sealed documents and settings of a profile, for a back-up. The arranged ones are asked for: this app doesn't keep them all.
    public func parts(_ syncId: String) async -> (sealed: JSON.Object, arranged: JSON.Object, library: JSON?, watching: JSON?, watched: JSON?) {
        var arranged = JSON.Object()
        let state = (try? await sync.state()) ?? []
        for (field, section) in Self.arrangedSections {
            if let v = state.first(where: { Self.keyOf($0) == "\(syncId):\(section)" })?["value"], v.object != nil { arranged[field] = v }
        }
        if arranged["homeRows"] == nil, let home = home(syncId) { arranged["homeRows"] = .object(home) }
        return (open(syncId, "vault")?["settings"]?.object ?? .init(), arranged, open(syncId, "sealed.library"), open(syncId, "sealed.watching"), open(syncId, "sealed.watched"))
    }

    static let arrangedSections = [("homeRows", "home"), ("animeRows", "anime"), ("navCustomization", "nav"), ("streaming", "services")]

    /// Everything of `share` that lives on the account. False when a part couldn't be saved; the others still are.
    /// `titles`: the profile keeps its own watchlist, having no Stremio login. `alike`: who shares its settings.
    public func restore(_ share: BackupShare, titles: Bool, alike: [String]) async throws -> Bool {
        var begun = false
        do { return try await restore(share, titles: titles, alike: alike, begun: &begun) } catch {
            if begun { throw BackupInterrupted() }
            throw error
        }
    }

    private func restore(_ share: BackupShare, titles: Bool, alike: [String], begun: inout Bool) async throws -> Bool {
        let t = now()
        var ok = true
        for section in ["sealed.library", "sealed.watching", "sealed.watched"] {
            let lists = share.lists.filter { $0.kept.section == section && (titles || $0.kept.name != "titles") }
            guard !lists.isEmpty else { continue }
            ok = try await editSealedIf(share.profile, section) { next in
                let before = next
                for l in lists {
                    // An episode ticked since the file was made stays ticked, and one it has ticked is no longer unticked.
                    let ticked = Set(storeItems(.object(next), "episodes").map(\.key))
                    let entries = ["unwatched", "unwatchedAt"].contains(l.kept.name) ? l.entries.filter { !ticked.contains($0.key) } : l.entries
                    putBack(&next, l.kept.name, set: l.kept.set, entries, t: t)
                    guard l.kept.name == "episodes" else { continue }
                    for off in ["unwatched", "unwatchedAt"] {
                        let there = Set(storeItems(.object(next), off).map(\.key))
                        for e in entries where there.contains(e.key) { next[off] = keyedWith(next[off], key: e.key, t: t, value: nil) }
                    }
                }
                return next != before
            } && ok
            begun = true
        }
        if !share.sealed.isEmpty {
            ok = try await editSealedIf(share.profile, "vault") { next in
                var settings = next["settings"]?.object ?? JSON.Object()
                let before = settings
                for (k, v) in share.sealed { settings[k] = v }
                next["settings"] = .object(settings)
                return settings != before
            } && ok
            begun = true
        }
        if !share.signins.isEmpty {
            ok = try await writeSignins(share.profile, mine: share.signins.mapValues { SigninEntry(t: t, v: $0) }, choices: [:]) && ok
            begun = true
        }
        for (field, section) in Self.arrangedSections {
            guard let v = share.arranged[field]?.object else { continue }
            for id in alike { ok = try await writePlain("\(id):\(section)", { v }, { _ in v }) && ok; begun = true }
        }
        return ok
    }
}

/// A restore that stopped after some of it was saved.
public struct BackupInterrupted: Error {}
