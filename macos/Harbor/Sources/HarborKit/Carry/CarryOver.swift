import Foundation

/// Takes over, once, what the app before this one kept on this Mac and the account does not hold.
///
/// Only gaps are filled. What this app already has stays, and what lives on the account comes from
/// the account: by the time this runs the old copy may be the older of the two. The old app's own
/// data is left as it is. Nothing here is logged but how many things of a kind were taken.
public struct CarryOver {
    public enum Outcome: Equatable, Sendable {
        case done
        /// This app is signed in to another account than the old one was: its things stay behind.
        case otherAccount
    }

    private let old: OldApp
    private let store: any Store
    private let secrets: any Store
    private let downloads: URL?
    private let library: URL?
    private let now: Int
    /// Its own ids for the profiles, by the ones the account knows them under.
    private let ids: [(local: String, sync: String)]
    private let profiles: [JSON.Object]
    public private(set) var taken: [String: Int] = [:]

    /// `downloads`: the file this app lists its downloads in; `library`: the one of the files on this Mac.
    public init(_ old: OldApp, store: any Store, secrets: any Store, downloads: URL?, library: URL? = nil, now: Int = nowMs()) {
        self.old = old; self.store = store; self.secrets = secrets; self.downloads = downloads; self.library = library; self.now = now
        let known = Self.object(old.local["harbor.sync.idmap"])
        profiles = Self.object(old.local["harbor.profiles.v1"]).array("profiles")?.compactMap(\.object) ?? []
        ids = profiles.compactMap { p in p.string("id").flatMap { local in known.string(local).map { (local, $0) } } }
    }

    // MARK: Which of its keys are read

    static let keys: Set<String> = [
        "harbor.sync.idmap", "harbor.profiles.v1", "harbor.account.owner", "harbor.sync.account", "harbor.account.ended", "harbor.settings.shared", "harbor.settings",
        "harbor.pintries.v1", "harbor.collections.v1", "harbor.pagecollrows.v1", "harbor.pinnedcatalogs.v1", "harbor.search.recent",
        "harbor.player.prefs.v1", PlayerVolume.key, "harbor.season-lock.v1", "harbor.anime.detected.v2", "harbor.downloads.v1", "harbor.hero-muted.v1", "harbor.hero-known-audio.v1",
        "harbor.together.name", "harbor.together.clientId", "harbor.together.followHostExit", "harbor.player.chrome.profiles.v1",
        "harbor.mac.settings.showAll", "harbor.update.pending", "harbor.update.dismissed", "harbor.newEpisodes.dismissed.v1",
        "harbor.media-server.connections.v1", "harbor.library.local.v1", "harbor.library.local.removed.v1",
        "harbor.auto-download.v1", "harbor.advisory.ignored.v1", "harbor.onboarding", "harbor.player.skipExitConfirm",
        SavedLooks.key, SubtitleMemory.key, SyncSaved.key,
        "harbor.addonOrderBackups", StreamBadges.key, AwardIconPacks.key, "harbor.hiddenepisodes.v1", Tips.key, Announcement.seenKey, UpdateChannel.key,
        TasteBook.shared, VoyageBook.shared, SurprisePick.hidesKey,
        SportsConsent.key, SportsStores.favouritesKey, SportsStores.remindersKey, SportsSources.key,
    ]
    static let prefixes = [
        "harbor.settings.", "harbor.session.v1.", "harbor.sync.session-order.", "harbor.pin.v1.", "harbor.parentpin.v1.", "harbor.collections.",
        "harbor.pageRows.", "harbor.search.recent.", "harbor.playback-history.v1.", "harbor.playback-online-source.v1.", "harbor.newEpisodes.dismissed.", "harbor.curfew.",
        "harbor.reminders.v1.", "harbor.reminders.unseen.v1.", "harbor.queue.v2.profile.", "harbor.mal.rewatch-done.v1.", "harbor.anilist.rewatch-done.v1.",
        TasteBook.key(""), VoyageBook.key(""), MyList.key(""),
        "harbor.addons.disabled.", "harbor.installed-addons.", "harbor.libraryNameRepair.v1.", "harbor.hiddenepisodes.v1.",
        SportsStores.favouritesKey + ".", SportsStores.remindersKey + ".",
    ]

    static func wants(_ key: String) -> Bool { keys.contains(key) || prefixes.contains { key.hasPrefix($0) } }

    // MARK: All of it

    public mutating func run() -> Outcome {
        let session = Self.object(old.secrets.string("harbor.theme-session.shared"))
        let owner = old.local["harbor.account.owner"]?.nilIfBlank ?? old.local["harbor.sync.account"]?.nilIfBlank ?? session.object("user")?.string("id")
        if let mine = store.string("harborUserId"), let owner, mine != owner { return .otherAccount }
        account(session, owner)
        settings()
        pins()
        collections()
        browsing()
        addons()
        playback()
        savedFiles()
        savedByThemselves()
        servers()
        localLibrary()
        sports()
        pictures()
        rest()
        return .done
    }

    // MARK: The account

    private mutating func account(_ session: JSON.Object, _ owner: String?) {
        guard let owner else { return }
        // Signed out of the app before this one too: whose things these are still holds.
        DeviceOwner(store: store, secrets: secrets).settle(owner)
        if let token = session.string("token"), let user = session.object("user"), user.string("id") == owner, secrets.string("harborToken") == nil {
            secrets.set(token, for: "harborToken")
            if let refresh = session.string("refresh") { secrets.set(refresh, for: "harborRefresh") }
            store.set(owner, for: "harborUserId")
            if let name = user.string("username") { store.set(name, for: "harborUser") }
            // It knew its session was refused: this one opens on the same last copy and says so too.
            if old.local["harbor.account.ended"]?.nilIfBlank != nil { store.set("true", for: "harborEnded") }
            taken["session", default: 0] += 1
        }
        secret("vaultKey.\(owner)", old.secrets.string("harbor.vault-key.v2.\(owner)"), as: "vault key")
        secret("passwordKey.\(owner)", old.secrets.string("harbor.vault-password.v1.\(owner)"), as: "vault key")
        // The same session of the account, not another device in its list.
        put("session.\(owner)", old.local["harbor.session.v1.\(owner)"], as: "device session")
        if let seen = Self.object(old.local["harbor.sync.session-order.\(owner)"]).object("seen") {
            put("sessionOrder.\(owner)", JSON.object(seen).serialized, as: "device session")
        }
        // The profile picker before the first answer from the account.
        let known = Dictionary(ids.map { ($0.local, $0.sync) }) { a, _ in a }
        let roster = profiles.compactMap { p -> JSON? in
            guard let id = p.string("id").flatMap({ known[$0] }) else { return nil }
            var o = p
            o["syncId"] = .string(id)
            if let share = p.string("shareStremioWith") { o["shareStremioWith"] = known[share].map(JSON.string) ?? .null }
            return .object(o)
        }
        let list = parseRoster(.array(roster))
        if !list.isEmpty { put("roster", encodeRoster(list), as: "profiles") }
    }

    // MARK: Settings of this Mac

    /// Only the fields that never leave a device: the rest is on the account, newer.
    private mutating func settings() {
        let shared = old.local["harbor.settings.shared"] ?? old.local["harbor.settings"]
        let document = shared.map { Self.object($0) } ?? old.settingsFile ?? JSON.Object()
        let device = DeviceSettings(store: store)
        fill(device, document, nil)
        for (p, id) in zip(profiles, profiles.map { p in ids.first { $0.local == p.string("id") }?.sync }) {
            guard let id, p["settingsLinked"]?.bool == false, let own = old.local["harbor.settings.\(p.string("id") ?? "")"] else { continue }
            if store.string("settings.thisMac.\(id)") == nil { fill(device, Self.object(own), id) }
        }
        // Its last language, for the screens before a profile is picked.
        let active = Self.object(old.local["harbor.settings"])
        put("uiLanguage", active.string("uiLanguage") ?? document.string("uiLanguage"), as: "settings of this Mac")
        if old.local["harbor.mac.settings.showAll"] == "1" { put("settings.showMore", "1", as: "settings of this Mac") }
    }

    private mutating func fill(_ device: DeviceSettings, _ document: JSON.Object, _ owner: String?) {
        let mine = owner == nil ? device.document() : JSON.Object()
        var changes: [String: JSON?] = [:]
        for (field, value) in document where SettingScope.of(field) == .device && mine[field] == nil { changes[field] = value }
        guard !changes.isEmpty else { return }
        device.write(changes, owner)
        taken["settings of this Mac", default: 0] += changes.count
    }

    // MARK: PINs

    /// So a profile is as closed on the first launch here as it was: the vault's copy is only read
    /// once the account answers, and the newer of the two holds.
    private mutating func pins() {
        let kept = PinStore(store: store)
        let tries = Self.object(old.local["harbor.pintries.v1"])
        for (local, sync) in ids {
            let profile = profiles.first { $0.string("id") == local }
            for (prefix, hash, id, lock) in [
                ("harbor.pin.v1.", profile?.string("passwordHash"), sync, "own"),
                ("harbor.parentpin.v1.", profile?.object("kid")?.string("parentPinHash"), PinStore.parent(sync), "parent"),
            ] {
                let pin = SharedPin.of(.object(Self.object(old.local[prefix + local])), "pin") ?? hash.map { SharedPin(t: 1, hash: $0) }
                if let pin, pin.newerThan(kept.entry(id)) { kept.take(id, pin); taken["PINs", default: 0] += 1 }
                if let t = tries.object("\(lock):\(local)"), let wrong = t.int("wrong") { put("pinTries.\(lock).\(sync)", "\(wrong)|\(t.int("until") ?? 0)", as: "PINs") }
            }
        }
    }

    // MARK: Collections, pages, searches

    private mutating func collections() {
        same("harbor.collections.v1", as: "collections")
        same("harbor.pagecollrows.v1", as: "collections")
        same("harbor.pinnedcatalogs.v1", as: "pinned catalogues")
        for (local, sync) in ids { put("harbor.collections.\(sync)", list(old.local["harbor.collections.\(local)"]), as: "collections") }
    }

    private mutating func browsing() {
        // Kept once for the whole Mac before each profile had its own: the primary's (taste-scope.ts).
        let main = (profiles.first { $0["isPrimary"]?.bool == true } ?? profiles.first)?.string("id")
        same(SurprisePick.hidesKey, as: "Surprise me")
        for (local, sync) in ids {
            for (shared, key, kind) in [(TasteBook.shared, TasteBook.key, "taste"), (VoyageBook.shared, VoyageBook.key, "voyages")] {
                let had = Self.object(old.local[key(local)] ?? (local == main ? old.local[shared] : nil))
                if !had.isEmpty { put(key(sync), JSON.object(had).serialized, as: kind) }
            }
            if let list = Self.array(old.local[MyList.key(local)]), !list.isEmpty { put(MyList.key(sync), JSON.array(list).serialized, as: "My List") }
            // One arrangement for the whole Mac before; each profile starts from it now.
            for (key, value) in old.local where key.hasPrefix("harbor.pageRows.") {
                let rows = PageRows(json: .object(Self.object(value)))
                if rows.changed { put("pageRows.\(sync).\(key.dropFirst("harbor.pageRows.".count))", rows.json.serialized, as: "page rows") }
            }
            put("harbor.search.recent.\(sync)", list(old.local["harbor.search.recent.\(local)"]), as: "recent searches")
            let reminders = Self.object(old.local["harbor.reminders.v1.\(local)"])
            if !reminders.isEmpty { put(ReminderStore.key(sync), JSON.object(reminders).serialized, as: "reminders") }
            if let unseen = Self.array(old.local["harbor.reminders.unseen.v1.\(local)"]), !unseen.isEmpty {
                put(ReminderStore.unseenKey(sync), unseen.compactMap(\.string).joined(separator: "\n"), as: "reminders")
            }
            if let seen = Self.array(old.local["harbor.newEpisodes.dismissed.\(local)"] ?? old.local["harbor.newEpisodes.dismissed.v1"]) {
                put("newEpisodesDismissed.\(sync)", seen.compactMap(\.string).joined(separator: "\n"), as: "dismissed new episodes")
            }
        }
        if let anime = Self.array(old.local["harbor.anime.detected.v2"]) {
            put("animeTitles", anime.compactMap(\.string).suffix(400).joined(separator: "\n"), as: "titles known as anime")
        }
    }

    // MARK: Addons

    /// Their addresses can hold keys, so both lie with the secrets here. One list of saved orders for
    /// the whole Mac before; an order only ever sorts what a profile has.
    private mutating func addons() {
        for (key, at) in old.local where key.hasPrefix("harbor.libraryNameRepair.v1.") {
            put(LibraryRepair.namesKey(String(key.dropFirst("harbor.libraryNameRepair.v1.".count))), at, as: "library names put right")
        }
        for (local, sync) in ids {
            let off = (Self.array(old.local["harbor.addons.disabled.\(local)"]) ?? []).compactMap(\.string)
            if !off.isEmpty { secret(AddonSwitches.key(sync), JSON.array(off.sorted().map(JSON.string)).serialized, as: "addons switched off") }
            // Every addon the Mac had, the account's too: those give way once the account is read.
            let here = (Self.array(old.local["harbor.installed-addons.\(local)"]) ?? []).compactMap(\.object).compactMap { a -> JSON.Object? in
                guard let url = a.content("transportUrl") else { return nil }
                let bare: JSON.Object = ["id": a["id"] ?? .string(url), "name": a["name"] ?? a["id"] ?? .string(url)]
                return AddonManager.descriptor(url: url, manifest: a.object("manifest") ?? bare)
            }
            if !here.isEmpty { secret(DeviceAddons.key(sync), JSON.array(here.map { .object(DeviceAddons.slim($0)) }).serialized, as: "addons on this Mac") }
            let orders = (Self.array(old.local["harbor.addonOrderBackups"]) ?? []).compactMap(\.object).filter { $0.strings("urls") != nil }
            if !orders.isEmpty { secret(AddonOrder.key(sync), JSON.array(orders.prefix(5).map(JSON.object)).serialized, as: "saved addon orders") }
        }
    }

    // MARK: Playing

    private mutating func playback() {
        for (local, sync) in ids {
            let sources = lastSources(Self.object(old.local["harbor.playback-history.v1.\(local)"]))
            merge(sources, into: "sources.\(sync)", most: 120, as: "last sources")
            merge(sourceEntries("harbor.playback-history.v1.\(local)"), into: SourceHistory.played(sync), most: 200, as: "last sources")
            merge(sourceEntries("harbor.playback-online-source.v1.\(local)"), into: SourceHistory.series(sync), most: 200, as: "last sources")
            merge(tracks(), into: "tracks.\(sync)", most: 200, as: "languages picked for a show")
            if let queue = Self.queue(Self.object(old.local["harbor.queue.v2.profile.\(local)"])) { put("queue.\(sync)", queue.serialized, as: "queue") }
            if let bars = playerBars() { put(LayoutProfiles.key(sync), bars, as: "player layouts") }
        }
        merge(sourceEntries("harbor.season-lock.v1"), into: SourceHistory.seasons, most: 300, as: "last sources")
        finished()
    }

    /// The sources videos, titles and seasons were watched from, with a digest where a link was.
    private func sourceEntries(_ key: String) -> JSON.Object {
        JSON.Object(Self.object(old.local[key]).compactMap { e in
            guard !["local:", "iptv:", "playback-private:"].contains(where: e.key.hasPrefix), let s = PlayedSource(e.value), s.isOnline || s.link != nil else { return nil }
            return (e.key, s.json)
        })
    }

    /// Links were never kept, being private: only the release a title was played from, by its addon
    /// and its group. That is what finds it again in a new list of sources.
    private func lastSources(_ history: JSON.Object) -> JSON.Object {
        var out = JSON.Object()
        for (key, value) in history {
            guard let e = value.object, let at = e.int("savedAt") else { continue }
            let title = key.substringBeforeLast("|")
            if let held = out[title]?.object?.int("at"), held >= at { continue }
            let played = ([e.object("actual")] + (e.object("actualByProfile") ?? JSON.Object()).map { $0.value.object?.object("actual") }).compactMap { $0?.object("src") }
            let file = e.string("url").flatMap { $0.hasPrefix("file:") ? $0 : nil }
            let addon = played.compactMap { $0.object("streamRef")?.string("addonName") }.first
            guard file != nil || (addon != nil && e.string("bingeGroup") != nil) else { continue }
            var video = played.compactMap { $0.object("episode")?.string("videoId") }.first
            if video == nil, let numbers = key.substringAfterLast("|").wholeMatch(of: /s(\d+)e(\d+)/) {
                video = title.hasPrefix("kitsu:") ? "\(title):\(numbers.2)" : "\(title):\(numbers.1):\(numbers.2)"
            }
            var o: JSON.Object = ["v": .string(video ?? title), "u": .string(file ?? "")]
            if let addon { o["a"] = .string(addon) }
            if let group = e.string("bingeGroup") { o["b"] = .string(group) }
            o["at"] = JSON(at)
            out[title] = .object(o)
        }
        return out
    }

    /// Kept for the whole Mac before; each profile starts from them.
    private func tracks() -> JSON.Object {
        var out = JSON.Object()
        for (show, value) in Self.object(old.local["harbor.player.prefs.v1"]) {
            guard let p = value.object else { continue }
            var o = JSON.Object()
            if p["subsOff"]?.bool == true { o["t"] = .string(offKey) } else if let l = p.string("subLang").map(langKey), l != "und" { o["t"] = .string(l) }
            if let l = p.string("audioLang").map(langKey), l != "und" { o["a"] = .string(l) }
            if let r = p["rate"]?.double, (0.1...4).contains(r) { o["r"] = JSON(r) }
            if let d = p["subDelaySec"]?.double, d != 0, abs(d) <= 120 { o["d"] = JSON(d); o["x"] = JSON(p.string("subDelayTrackKind") != "embedded") }
            guard !o.isEmpty else { continue }
            o["at"] = JSON(p.int("updatedAt") ?? 0)
            out[show] = .object(o)
        }
        return out
    }

    private static func queue(_ o: JSON.Object) -> JSON? {
        func all(_ key: String, _ more: (JSON.Object) -> [(String, JSON)]?) -> [JSON] {
            (o.array(key) ?? []).compactMap { e in
                guard let own = e.object, var out = queued(e)?.object, let extra = more(own) else { return nil }
                for (k, v) in extra { out[k] = v }
                return .object(out)
            }
        }
        let items = all("items") { _ in [] }
        let history = all("history") { h in h.int("finishedAt").map { [("at", JSON($0))] } }
        let shows = all("shows") { s in
            s.int("enabledAt").map { [("imdbId", JSON(s.string("imdbId"))), ("since", JSON($0)), ("checkedAt", JSON(s.int("checkedAt") ?? 0)), ("handled", .array((s.strings("handled") ?? []).map(JSON.string)))] }
        }
        guard !items.isEmpty || !history.isEmpty || !shows.isEmpty else { return nil }
        // Known there by a number of its own, here by what it plays.
        let at = o.string("resumeItemId").flatMap { id in o.array("items")?.first { $0["id"]?.string == id } }.flatMap(queued)
        return ["items": .array(items), "history": .array(history), "shows": .array(shows), "resume": at?["video"]?["id"] ?? at?["id"] ?? .null]
    }

    private static func queued(_ item: JSON) -> JSON? {
        guard let o = item.object, let meta = o.object("meta"), let id = meta.string("id"), let type = meta.string("type") else { return nil }
        var out: JSON.Object = [
            "type": .string(type), "id": .string(id), "name": .string(meta.string("name") ?? ""), "poster": JSON(meta.string("poster")),
            "background": JSON(meta.string("background")), "genres": .array((meta.strings("genres") ?? []).map(JSON.string)),
        ]
        if let e = o.object("episode"), let season = e.int("season"), let episode = e.int("episode") {
            out["video"] = [
                "id": .string(e.string("videoId") ?? "\(id):\(season):\(episode)"), "title": JSON(e.string("name")), "season": JSON(season),
                "episode": JSON(episode), "thumbnail": JSON(e.string("still")),
            ]
        }
        return .object(out)
    }

    /// The player's layouts, which were one list for the whole Mac.
    private func playerBars() -> String? {
        let all = LayoutProfiles(json: .object(Self.object(old.local["harbor.player.chrome.profiles.v1"])))
        return all.list.isEmpty ? nil : all.json.serialized
    }

    /// The finales already counted, so that playing one again doesn't start a rewatch on the lists.
    private mutating func finished() {
        var all = JSON.Object()
        for (local, sync) in ids {
            for (key, tracker) in [("harbor.mal.rewatch-done.v1.", "Mal"), ("harbor.anilist.rewatch-done.v1.", "AniList")] {
                for (title, episode) in Self.object(old.local[key + local]) {
                    guard title.hasPrefix("kitsu:"), let id = Int(title.dropFirst(6)), let episode = episode.looseInt else { continue }
                    all[FinishedEpisodes.key(profile: sync, tracker: tracker, kitsu: id)] = JSON(episode)
                }
            }
        }
        if !all.isEmpty { put("animeLists.finished.v1", JSON.object(all).serialized, as: "finished anime") }
    }

    // MARK: Downloads

    private mutating func savedFiles() {
        guard let downloads, !FileManager.default.fileExists(atPath: downloads.path(percentEncoded: false)) else { return }
        let list = (Self.array(old.local["harbor.downloads.v1"]) ?? []).compactMap(Self.download)
        guard !list.isEmpty else { return }
        try? FileManager.default.createDirectory(at: downloads.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try Data(JSON.array(list).serialized.utf8).write(to: downloads, options: [.atomic, .completeFileProtectionUnlessOpen])
            taken["downloads"] = list.count
        } catch { taken["downloads"] = 0 }
    }

    /// The shows whose new episodes save themselves, beside the list of downloads.
    private mutating func savedByThemselves() {
        guard let file = downloads?.deletingLastPathComponent().appending(path: AutoSeries.file), !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)),
              let list = Self.array(old.local["harbor.auto-download.v1"])?.filter({ $0.object?.string("id") != nil }), !list.isEmpty else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let wrote: Void? = try? Data(JSON.array(list).serialized.utf8).write(to: file, options: .atomic)
        taken["automatic downloads"] = wrote == nil ? 0 : list.count
    }

    private static func download(_ item: JSON) -> JSON? {
        guard let o = item.object, let id = o.string("id"), let title = o.string("metaId"), let path = o.string("path"),
              o.string("kind") != "ebook", let status = o.string("status"), status != "canceled" else { return nil }
        let season = o.int("season"), episode = o.int("episode")
        var source: JSON.Object = [
            "addon": .string(o.object("sourceRef")?.string("addonName") ?? ""), "needsHeaders": JSON(o["requiresHeaders"]?.bool ?? false),
        ]
        if let hash = o.string("torrentInfoHash") { source["infoHash"] = .string(hash) } else if let url = o.string("url") { source["url"] = .string(url) }
        if let index = o.int("torrentFileIdx") { source["fileIdx"] = JSON(index) }
        var out: JSON.Object = [
            "id": .string(id), "titleId": .string(title), "type": .string(season == nil ? "movie" : "series"), "name": .string(o.string("title") ?? ""),
            "genres": [], "videoId": .string(season.flatMap { s in episode.map { "\(title):\(s):\($0)" } } ?? title), "source": .object(source),
            "path": .string(path), "received": JSON(o.int("receivedBytes") ?? 0), "startedAt": JSON(o.int("startedAt") ?? 0),
            // Nothing runs across the change of app; what was under way can be started again.
            "status": .string(status == "done" || status == "error" ? status : "interrupted"),
        ]
        for (to, value) in [("poster", o.string("poster")), ("label", o.string("streamLabel")), ("episodeName", o.string("subtitle"))] { if let value { out[to] = .string(value) } }
        for (to, value) in [("season", season), ("episode", episode), ("total", o.int("totalBytes"))] { if let value { out[to] = JSON(value) } }
        return .object(out)
    }

    // MARK: Home servers and the files on this Mac

    /// Each profile's servers, still signed in. What they hold isn't taken: it is read from them anew.
    private mutating func servers() {
        guard store.string(ServerConnections.key) == nil else { return }
        let sync = Dictionary(ids.map { ($0.local, $0.sync) }) { a, _ in a }
        let list = (Self.array(old.local["harbor.media-server.connections.v1"]) ?? []).compactMap { c -> JSON? in
            guard var o = c.object, let id = o.string("id"), let local = o.string("profileId"), let mine = sync[local] else { return nil }
            o["profileId"] = .string(mine)
            o["lastSyncAt"] = nil; o["lastSyncResult"] = nil
            secret(ServerConnections.tokenKey(profile: mine, id: id), old.secrets.string("harbor.media-server.token.v1.\(local).\(id)"), as: "home server sign-ins")
            return .object(o)
        }
        if !list.isEmpty {
            store.set(JSON.array(list).serialized, for: ServerConnections.key)
            taken["home servers"] = list.count
        }
        for (local, mine) in ids { secret(PlexSignIn.deviceKey(mine), old.secrets.string("harbor.plex-auth.device.v1.\(local)"), as: "home server sign-ins") }
    }

    /// The old app moved its list to a database only a web view reads; what is still in its local
    /// storage is taken, and what was removed from the list stays off it when a folder is added again.
    private mutating func localLibrary() {
        guard let library, !FileManager.default.fileExists(atPath: library.path(percentEncoded: false)) else { return }
        let files = (Self.array(old.local["harbor.library.local.v1"]) ?? []).compactMap { $0.object.flatMap(LocalFile.init) }
        let removed = Set((Self.array(old.local["harbor.library.local.removed.v1"]) ?? []).compactMap(\.string))
        guard !files.isEmpty || !removed.isEmpty else { return }
        let all = LocalLibrary(files: files, removed: removed)
        do {
            try LocalLibraryStore.write(all, to: library)
            taken["local files"] = all.files.count
        } catch { taken["local files"] = 0 }
    }

    // MARK: Sports

    /// Both lists were once one for the whole Mac. A pasted stream's address can hold a token.
    private mutating func sports() {
        same(SportsConsent.key, as: "sports")
        secret(SportsSources.key, old.local[SportsSources.key], as: "sports")
        for (local, sync) in ids {
            for key in [SportsStores.favouritesKey, SportsStores.remindersKey] {
                put("\(key).\(sync)", old.local["\(key).\(local)"] ?? old.local[key], as: "sports")
            }
        }
    }

    // MARK: Badges and award icons

    /// Files beside the list of the local ones: their pictures may be large.
    private mutating func pictures() {
        guard let folder = library?.deletingLastPathComponent() else { return }
        for (key, name) in [(StreamBadges.key, "stream-badges.json"), (AwardIconPacks.key, "award-icons.json")] {
            let file = folder.appending(path: name)
            guard let text = old.local[key], !Self.object(text).isEmpty, !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { continue }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if (try? Data(text.utf8).write(to: file, options: .atomic)) != nil { taken["badges and award icons", default: 0] += 1 }
        }
    }

    // MARK: The rest

    private mutating func rest() {
        put("hero.muted", old.local["harbor.hero-muted.v1"], as: "trailer sound")
        put("hero.known-audio", old.local["harbor.hero-known-audio.v1"], as: "trailer sound")
        same(PlayerVolume.key, as: "the volume")
        same("harbor.together.clientId", as: "watch together")
        same("harbor.together.followHostExit", as: "watch together")
        for (local, sync) in ids {
            put("harbor.together.name.\(sync)", old.local["harbor.together.name"], as: "watch together")
            put(HiddenEpisodes.key(sync), list(old.local["harbor.hiddenepisodes.v1.\(local)"] ?? old.local["harbor.hiddenepisodes.v1"]), as: "hidden episodes")
            let day = Self.object(old.local["harbor.curfew.\(local)"])
            if let date = day.string("date") { put("curfew.\(sync)", "\(date)|\(day.int("seconds") ?? 0)|\(day["unlocked"]?.bool ?? false)", as: "today's screen time") }
        }
        for key in [SavedLooks.key, SubtitleMemory.key, SyncSaved.key] { same(key, as: "subtitle looks and choices") }
        same("harbor.player.skipExitConfirm", as: "questions already asked")
        same("harbor.advisory.ignored.v1", as: "titles without an advisory")
        // Only a new install is asked about it.
        let told = Self.object(old.local["harbor.onboarding"])
        if !told.isEmpty, told.object("nudges")?["content-advisory"]?.bool != false { put("advisory.asked", "1", as: "questions already asked") }
        // Set up there already: no second round here.
        same(Tips.key, as: "tips")
        same(Announcement.seenKey, as: "tips")
        // The update that brought this app: it can say so.
        put("update.pending", old.local["harbor.update.pending"], as: "update")
        same(UpdateChannel.key, as: "update")
        for key in [LibraryKept.hide, LibraryKept.view, LibraryKept.flatHistory, LibraryKept.flatSaved] { same(key, as: "how the library was left") }
        put("update.dismissed", old.local["harbor.update.dismissed"], as: "update")
    }

    // MARK: Writing

    /// Fills `key` when it is empty here.
    private mutating func put(_ key: String, _ value: String?, as kind: String) {
        guard let value, !value.isEmpty, store.string(key) == nil else { return }
        store.set(value, for: key)
        taken[kind, default: 0] += 1
    }

    private mutating func same(_ key: String, as kind: String) { put(key, old.local[key], as: kind) }

    private mutating func secret(_ key: String, _ value: String?, as kind: String) {
        guard let value, !value.isEmpty, secrets.string(key) == nil else { return }
        secrets.set(value, for: key)
        taken[kind, default: 0] += 1
    }

    /// Titles this app has nothing for yet, the most recent ones where there are too many.
    private mutating func merge(_ theirs: JSON.Object, into key: String, most: Int, as kind: String) {
        var all = Self.object(store.string(key))
        let fresh = theirs.filter { all[$0.key] == nil }
        guard !fresh.isEmpty else { return }
        for (k, v) in fresh { all[k] = v }
        var kept = JSON.Object()
        for e in all.sorted(by: { (Self.moment($0.value), $1.key) > (Self.moment($1.value), $0.key) }).prefix(most) { kept[e.key] = e.value }
        store.set(JSON.object(kept).serialized, for: key)
        taken[kind, default: 0] += fresh.count
    }

    // MARK: Reading

    private static func moment(_ e: JSON) -> Int { e["at"]?.looseInt ?? e["savedAt"]?.looseInt ?? 0 }

    private static func object(_ text: String?) -> JSON.Object { text.flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object() }
    private static func array(_ text: String?) -> [JSON]? { text.flatMap { try? JSON(parsing: $0) }?.array }
    private func list(_ text: String?) -> String? { Self.array(text).flatMap { $0.isEmpty ? nil : text } }
}
