import Foundation

/// What one profile holds, gathered from its account, its addon list and this Mac.
public struct BackupParts: Sendable {
    /// Every plain setting with its value: the account's and this Mac's.
    public var settings: JSON.Object
    /// The settings with a document of their own, by field (`homeRows`, `navCustomization`…).
    public var arranged: JSON.Object
    /// The sealed ones: keys, and the few others that never travel in the open.
    public var sealed: JSON.Object
    public var signins: [String: String]
    public var library: JSON?
    public var watching: JSON?
    public var watched: JSON?
    public var addons: [JSON.Object]
    public var isPrimary: Bool

    public init(settings: JSON.Object = .init(), arranged: JSON.Object = .init(), sealed: JSON.Object = .init(), signins: [String: String] = [:], library: JSON? = nil,
                watching: JSON? = nil, watched: JSON? = nil, addons: [JSON.Object] = [], isPrimary: Bool = true) {
        self.settings = settings; self.arranged = arranged; self.sealed = sealed; self.signins = signins; self.library = library
        self.watching = watching; self.watched = watched; self.addons = addons; self.isPrimary = isPrimary
    }
}

/// Puts what a profile holds under the names the current app stores it by. The file is one profile's:
/// the current app, given one without a list of profiles, puts it all on the profile that is on.
public enum BackupMaker {
    /// The id the current app knows a profile by that has none.
    static let me = "default"

    /// Keyed lists of the account's sealed documents, and where the current app keeps each (private-sections.ts).
    struct Kept: Sendable { let section: String, name: String, key: String, set: Bool }
    static let kept: [Kept] = [
        .init(section: "sealed.library", name: "owners", key: "harbor.libowner.v1.", set: false),
        .init(section: "sealed.watching", name: "cw", key: "harbor.localcw.private.v1.", set: false),
        .init(section: "sealed.watching", name: "resume", key: "harbor.resume.private.v1.", set: false),
        .init(section: "sealed.watching", name: "dismissed", key: "harbor.cw.dismissed.private.v1.", set: false),
        .init(section: "sealed.watched", name: "flags", key: "harbor.watchedFlag.v1.", set: true),
        .init(section: "sealed.watched", name: "movies", key: "harbor.moviewatched.v1.", set: true),
        .init(section: "sealed.watched", name: "episodes", key: "harbor.manualwatched.v1.", set: true),
        .init(section: "sealed.watched", name: "unwatched", key: "harbor.manualunwatched.v1.", set: true),
        .init(section: "sealed.watched", name: "meta", key: "harbor.manualwatched.meta.v1.", set: false),
        .init(section: "sealed.watched", name: "watchedAt", key: "harbor.manualwatched.at.v1.", set: false),
        .init(section: "sealed.watched", name: "unwatchedAt", key: "harbor.manualunwatched.at.v1.", set: false),
    ]
    static let titles = "harbor.watchlist.v1.", addons = "harbor.installed-addons.", settingsKeys = "harbor.settings-secrets.v1.", ownKeys = "harbor.profile-keys.v1."

    /// The settings that are keys and tokens; the stored settings leave them empty (secret-fields.ts).
    static let secretFields = SettingScope.sealedFields.subtracting(["customJs", "customHtml", "webhooks", "webhookRules", "iptvPlaylists", "togetherRelayUrl", "togetherCfAccountId"])
    /// Sealed on the account, though the current app's own files hold them in the open.
    static let openFields = ["togetherRelayUrl", "togetherCfAccountId", "webhooks", "webhookRules"]

    public static func entries(_ p: BackupParts, profile: String, store: any Store, secrets: any Store, now: Int = nowMs()) -> [String: String] {
        var out: [String: String] = [:]
        func put(_ key: String, _ value: JSON?) { if let value { out[key] = value.serialized } }
        func lines(_ key: String) -> JSON? { store.string(key).flatMap { $0.isEmpty ? nil : .array($0.split(separator: "\n").map { .string(String($0)) }) } }

        // Settings: the copy in use, and those it is read back from for a profile on the shared ones and one with its own.
        var settings = p.settings
        for (k, v) in p.arranged { settings[k] = v }
        for f in openFields { if let v = p.sealed[f] { settings[f] = v } }
        for f in secretFields.sorted() { settings[f] = "" }
        settings["iptvPlaylists"] = nil
        settings["_savedAt"] = JSON(now)
        let copies = ["mirror": "harbor.settings", "shared": "harbor.settings.shared", me: "harbor.settings.\(me)"]
        for key in copies.values {
            var copy = settings
            copy["_savedSource"] = .string(key == "harbor.settings" ? "harbor.settings.shared" : key)
            put(key, .object(copy))
        }
        let keys = JSON.Object(p.sealed.compactMap { k, v in secretFields.contains(k) ? v.content.map { (k, .string($0)) } : nil })
        if !keys.isEmpty {
            // Another profile's own keys are kept apart: in the shared settings they would become the primary's.
            if p.isPrimary { for name in copies.keys { put(settingsKeys + name, ["fields": .object(keys)]) } } else { put(ownKeys + me, .object(keys)) }
        }
        for (key, value) in p.signins {
            // Kept once for the whole account there, or handed from there to the primary; another profile's must not end up as the primary's.
            let wide = key.hasPrefix("harbor.lastfm.") || (p.isPrimary && (key == BackupFile.playlists || key.hasPrefix("harbor.letterboxd.")))
            out[wide ? key : "\(key).\(me)"] = value
        }

        for k in kept {
            let items = storeItems(k.section == "sealed.library" ? p.library : k.section == "sealed.watching" ? p.watching : p.watched, k.name)
            guard !items.isEmpty else { continue }
            put(k.key + me, k.set ? .array(items.map { .string($0.key) }) : .object(JSON.Object(items.compactMap { key, e in e["v"].map { (key, $0) } })))
        }
        let titled = storeItems(p.library, "titles").compactMap { $0.value["v"] }
        if !titled.isEmpty { put(titles + me, .array(titled)) }
        let list: [JSON] = p.addons.enumerated().compactMap { i, a in
            guard let url = AddonManager.urlOf(a), let id = AddonManager.idOf(a) else { return nil }
            return ["id": .string(id), "transportUrl": .string(url), "installedAt": JSON(now + i), "name": .string(AddonManager.nameOf(a)), "manifest": a["manifest"] ?? .null]
        }
        if !list.isEmpty {
            put(addons + me, .array(list))
            put("harbor.addonOrder", .array(list.compactMap { $0["transportUrl"] }))
        }
        put("harbor.addons.disabled.\(me)", secrets.string(AddonSwitches.key(profile)).flatMap { try? JSON(parsing: $0) })
        put("harbor.addonOrderBackups", secrets.string(AddonOrder.key(profile)).flatMap { try? JSON(parsing: $0) })

        for key in store.keys where key.hasPrefix("pageRows.\(profile).") { out["harbor.pageRows." + key.dropFirst("pageRows.\(profile).".count)] = store.string(key) }
        for key in ["harbor.collections.v1", "harbor.pagecollrows.v1", "harbor.pinnedcatalogs.v1", "harbor.together.followHostExit", SurprisePick.hidesKey] { out[key] = store.string(key) }
        for (to, from) in [
            ("harbor.collections.\(me)", "harbor.collections.\(profile)"), ("harbor.search.recent.\(me)", "harbor.search.recent.\(profile)"),
            (TasteBook.key(me), TasteBook.key(profile)), (MyList.key(me), MyList.key(profile)), (VoyageBook.shared, VoyageBook.key(profile)),
            ("harbor.reminders.v1.\(me)", ReminderStore.key(profile)), ("harbor.together.name", "harbor.together.name.\(profile)"),
            ("harbor.hero-muted.v1", "hero.muted"), ("harbor.hero-known-audio.v1", "hero.known-audio"),
        ] { out[to] = store.string(from) }
        put("harbor.reminders.unseen.v1.\(me)", lines(ReminderStore.unseenKey(profile)))
        put("harbor.newEpisodes.dismissed.\(me)", lines("newEpisodesDismissed.\(profile)"))
        put("harbor.anime.detected.v2", lines("animeTitles"))
        put("harbor.queue.v2.profile.\(me)", queue(store.string("queue.\(profile)"), now))
        put("harbor.player.prefs.v1", tracks(store.string("tracks.\(profile)")))
        for (to, from) in [("harbor.playback-history.v1.\(me)", SourceHistory.played(profile)), ("harbor.playback-online-source.v1.\(me)", SourceHistory.series(profile)),
                           ("harbor.season-lock.v1", SourceHistory.seasons)] { out[to] = store.string(from) }
        if let bar = store.string("player.layout.\(profile)").flatMap({ try? JSON(parsing: $0) }) {
            put("harbor.player.chrome.profiles.v1", [
                "profiles": [["id": "p_harbor_mac", "name": "Harbor", "themeId": "default", "config": bar, "createdAt": JSON(now), "modifiedAt": JSON(now)]],
                "active": ["default": "p_harbor_mac"],
            ])
        }
        return out
    }

    private static func queue(_ text: String?, _ now: Int) -> JSON? {
        guard let kept = text.flatMap({ try? JSON(parsing: $0) }).map(WatchQueue.State.init), kept != .init() else { return nil }
        func entry(_ item: WatchQueue.Item, _ id: String, _ more: [(String, JSON)]) -> JSON {
            var meta: JSON.Object = ["id": .string(item.titleId), "type": .string(item.type), "name": .string(item.name)]
            for (k, v) in [("poster", item.poster), ("background", item.background)] { if let v { meta[k] = .string(v) } }
            if !item.genres.isEmpty { meta["genres"] = .array(item.genres.map(JSON.string)) }
            var out: JSON.Object = ["id": .string(id), "meta": .object(meta)]
            if let v = item.video {
                var episode: JSON.Object = ["season": JSON(v.season), "episode": JSON(v.episode), "videoId": .string(v.id)]
                for (k, x) in [("name", v.title ?? v.name), ("still", v.thumbnail)] { if let x { episode[k] = .string(x) } }
                out["episode"] = .object(episode)
            }
            for (k, v) in more { out[k] = v }
            return .object(out)
        }
        let items = kept.items.enumerated().map { entry($1, "q_\(now + $0)", [("addedAt", JSON(now + $0))]) }
        return [
            "items": .array(items),
            "history": .array(kept.history.enumerated().map { entry($1.item, "h_\(now + $0)", [("addedAt", JSON($1.at)), ("finishedAt", JSON($1.at))]) }),
            "shows": .array(kept.shows.enumerated().map { i, s in
                entry(s.item, "s_\(now + i)", (s.imdbId.map { [("imdbId", .string($0))] } ?? []) + [("enabledAt", JSON(s.since)), ("checkedAt", JSON(s.checkedAt)), ("handled", .array(s.handled.sorted().map(JSON.string)))])
            }),
            "resumeItemId": kept.items.firstIndex { $0.id == kept.resumeId }.map { .string("q_\(now + $0)") } ?? .null, "sleepAtEnd": false,
        ]
    }

    /// The languages picked for a show.
    private static func tracks(_ text: String?) -> JSON? {
        guard let all = text.flatMap({ try? JSON(parsing: $0) })?.object, !all.isEmpty else { return nil }
        return .object(JSON.Object(all.compactMap { show, e in
            guard let o = e.object else { return nil }
            var p: JSON.Object = ["updatedAt": o["at"] ?? 0]
            if let a = o.string("a") { p["audioLang"] = .string(a) }
            if let t = o.string("t") { if t == offKey { p["subsOff"] = true } else { p["subLang"] = .string(t) } }
            if let r = o["r"] { p["rate"] = r }
            if let d = o["d"] { p["subDelaySec"] = d; p["subDelayTrackKind"] = .string(o["x"]?.bool == false ? "embedded" : "external") }
            return (show, .object(p))
        }))
    }
}
