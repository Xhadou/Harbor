import AppKit
import CoreAudio
import HarborKit
import SwiftUI

// What the pages of Settings do: each change goes to the account at once and is shown when it is
// through, with the words to say when it isn't.

extension AppModel {
    var isMain: Bool { active?.isPrimary ?? true }
    var primary: Profile? { profiles.first(where: \.isPrimary) }

    func allows(_ what: Capability) -> Bool { Permissions.allows(active, center.privileges, what) }

    /// Reads what Settings shows of the profile's vault: connections, keys, its Stremio account,
    /// how its Home is arranged.
    func readConnections() async {
        center.privileges = await edits.privileges(profiles)
        guard let p = active else { return }
        var connections: [Tracker: Connection] = [:]
        for t in Tracker.allCases {
            let session = await trackers.session(p.syncId, t)
            connections[t] = Connection(own: await trackers.source(p.syncId, t.key) == "own", connected: session != nil, name: session?.username, since: await trackers.since(p.syncId, t))
        }
        var keys: [String: KeyState] = [:]
        for field in keyFields {
            let own = await trackers.source(p.syncId, field) == "own"
            let theirs = primary.map(\.syncId)
            let main = theirs == nil ? nil : await vault.sealedSetting(theirs!, field)
            keys[field] = KeyState(own: own, value: own ? await vault.sealedSetting(p.syncId, field) : main, primaryHas: main != nil)
        }
        let borrowed = await trackers.borrowsSportsKey(p.syncId), sports = await trackers.sportsKey(p.syncId)
        keys[SportsKey.key] = KeyState(own: !borrowed, value: sports.isEmpty ? nil : sports, primaryHas: false)
        let user = await vault.stremioLogin(holder(p))?.user
        let home = await vault.home(p.syncId), anime = await vault.anime(p.syncId)
        guard active?.syncId == p.syncId else { return }
        if center.connections != connections { center.connections = connections }
        if center.keys != keys { center.keys = keys }
        if center.stremioUser != user { center.stremioUser = user }
        if center.homeDoc != home { center.homeDoc = home }
        if center.animeDoc != anime { center.animeDoc = anime }
        await extras.sites.read(p)
    }

    /// The key the active profile uses for a service.
    func key(_ field: String) -> String? { center.keys[field]?.value }

    // MARK: Profiles

    /// One change to the roster; true when it went through.
    @discardableResult
    func edit(_ change: @escaping @Sendable (JSON.Object, Int) -> JSON.Object?) async -> Bool {
        switch await edits.change(change) {
        case .done(let list, _): profilesChanged(list); return true
        case .refused(let why): center.say(tr(why), bad: true); return false
        case .ignored: return false
        }
    }

    /// On the settings everyone shares, or on its own.
    func linkSettings(_ id: String, _ on: Bool) async {
        await flushSettings()
        guard await edit({ setSettingsLinked($0, syncId: id, linked: on, now: $1) }) else { return }
        await settingsWriter.link(id, on, among: profiles)
        guard id == active?.syncId else { return }
        settings = await readSettings(id)
        settingsChanged(["uiLanguage", "trayAlwaysOnTop", "hideWatchedInCatalogs"])
    }

    func removeProfile(_ p: Profile) async -> Bool {
        switch await edits.remove(p, active: active, profiles: profiles) {
        case .done(let list, let passed):
            if let passed { passOn(passed, from: p) }
            profilesChanged(list)
            await forget([p.syncId])
            return true
        case .refused(let why): center.say(tr(why), bad: true)
        case .ignored: break
        }
        return false
    }

    /// The one who takes over a removed profile's Stremio login keeps its places on it too.
    private func passOn(_ login: PassedLogin, from p: Profile) {
        let vault = vault, stremio = stremio, points = WatchedPoints(settings: settings)
        Task.detached {
            let point: @Sendable (String) -> Double? = { points.of(anime: animeId($0)) }
            for item in await vault.privateContinue(login.heir, point: point).filter({ $0.id.hasPrefix("tt") }).reversed() {
                guard let s = item.state else { continue }
                try? await stremio.saveProgress(login.authKey, type: item.type, id: item.id, name: item.name, poster: item.poster,
                                                videoId: s.videoId ?? item.id, offsetMs: s.timeOffset, durationMs: s.duration, videos: nil, point: point(item.id))
            }
        }
    }

    /// Profiles that are gone leave nothing on this Mac: PINs, tries, sign-ins, choices, last sources, Home.
    func forget(_ ids: Set<String>) async {
        await extras.liveDesk.forget(ids)
        await trackers.forget(ids)
        await servers.forget(ids)
        for id in ids {
            pinGuard.forget(id)
            device.forget(id)
            sourceMemory.forget(id)
            SourceHistory(store).forget(id)
            LocalPlaces.forget(store, profile: id)
            watching.forget(profile: id)
            extras.trackerRows.forget(profile: id)
            SportsStores(store, profile: id).forget()
            store.remove("sharedPin.\(id)")
            store.remove(Self.entrySound(id))
            store.remove("sharedPin.\(PinStore.parent(id))")
            pinGuard.forget(id, parent: true)
            try? FileManager.default.removeItem(at: HomeContent.file(id))
        }
    }

    // MARK: PINs

    /// A child's one PIN, the parent's, is kept as two (kid-pin.ts): the way out, and the way in when asked for there.
    /// One from before the profile became a child's is the parent's too.
    func hasParentPin(_ p: Profile) -> Bool { p.kid && (pins.has(PinStore.parent(p.syncId)) || hasPin(p)) }

    /// A PIN to change or take off, whichever kind the profile has.
    func hasAnyPin(_ p: Profile) -> Bool { hasPin(p) || hasParentPin(p) }

    func setPin(_ p: Profile, _ pin: String) async {
        guard p.kid else { return await keepPin(p, pins.set(p.syncId, pin)) }
        let parent = pins.set(PinStore.parent(p.syncId), pin)
        await keepKidPins(p, parent: parent, own: hasPin(p) ? pins.keep(p.syncId, hash: parent.hash) : nil)
    }

    func clearPin(_ p: Profile) async {
        pinGuard.forget(p.syncId)
        pinGuard.forget(p.syncId, parent: true)
        guard p.kid else { return await keepPin(p, pins.clear(p.syncId)) }
        await keepKidPins(p, parent: pins.clear(PinStore.parent(p.syncId)), own: hasPin(p) ? pins.clear(p.syncId) : nil)
    }

    /// Whether a child's PIN is asked for on the way in too.
    func setPinOpens(_ p: Profile, _ on: Bool) async {
        let parent = PinStore.parent(p.syncId)
        guard on != hasPin(p), let hash = (pins.entry(parent) ?? pins.entry(p.syncId))?.hash else { return }
        // A PIN from before the profile became a child's is the parent's from now on.
        let kept = pins.has(parent) ? nil : pins.keep(parent, hash: hash)
        await keepKidPins(p, parent: kept, own: pins.keep(p.syncId, hash: on ? hash : nil))
    }

    private func keepKidPins(_ p: Profile, parent: SharedPin?, own: SharedPin?) async {
        center.pinsChanged += 1
        do { _ = try await vault.writeKidPins(p.syncId, parent: parent, own: own) } catch {
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
        }
    }

    private func keepPin(_ p: Profile, _ pin: SharedPin) async {
        if p.syncId == active?.syncId { center.unlocked = p.syncId }
        center.pinsChanged += 1
        do { _ = try await vault.writePin(p.syncId, pin) } catch { center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true) }
    }

    /// Checks a typed PIN against the wait the wrong tries have earned.
    func provePin(_ p: Profile, _ typed: String) -> PinAnswer {
        let parent = hasParentPin(p), id = parent && pins.has(PinStore.parent(p.syncId)) ? PinStore.parent(p.syncId) : p.syncId
        let wait = pinGuard.waitMs(p.syncId, parent: parent)
        if wait > 0 { return .wait(wait) }
        if pinGuard.guarded(p.syncId, parent: parent, verify: { pins.check(id, typed) }) { return .right }
        let after = pinGuard.waitMs(p.syncId, parent: parent)
        return after > 0 ? .wait(after) : .wrong
    }

    /// A forgotten PIN comes off with the account's password, which is checked as a sign-in is:
    /// the service is sent what it proves, never the password. Nil when it is off.
    func forgetPin(_ p: Profile, password: String) async -> String? {
        guard let name = harbor.username else { return tr("Something went wrong. Try again.") }
        do {
            await vault.rememberPasswordKey(try await harbor.signIn(username: name, password: password))
            await clearPin(p)
            return nil
        } catch {
            return (error as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.")
        }
    }

    // MARK: Trackers and keys

    func useOwn(_ item: String, _ own: Bool) async {
        guard let p = active, !p.isPrimary else { return }
        await trackers.setSource(p.syncId, item, own ? "own" : "primary")
        await readConnections()
        browseAgain()
    }

    func disconnect(_ t: Tracker) async {
        guard let p = active else { return }
        let name = await trackers.session(p.syncId, t)?.username
        await trackers.disconnect(p.syncId, t)
        if t == .simkl {
            change(SettingsCatalog.simklUsual)
            browse?.lists.lists.forgetSimkl(name)
        }
        await extras.trackerRows.forget(t)
        await trackersOnHome()
        await readConnections()
        browseAgain()
    }

    /// Saves a key typed for the profile; one that isn't the primary then uses its own. Blank takes it out.
    func saveKey(_ field: String, _ value: String) async -> Bool {
        guard let p = active else { return false }
        let typed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if field == SportsKey.key { return await keepSportsKey(p, typed) }
        do { _ = try await vault.writeSealedSetting(p.syncId, field, typed.isEmpty ? nil : typed) } catch {
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
            return false
        }
        if !p.isPrimary, !typed.isEmpty { await trackers.setSource(p.syncId, field, "own") }
        if field == "omdbKey" { OmdbBudget.shared.newKey() }
        await readConnections()
        browseAgain()
        return true
    }

    // MARK: Stremio and addons

    /// Signs the profile in to Stremio with its own account; nil when it went through.
    func signInStremio(_ p: Profile, email: String, password: String) async -> String? {
        do {
            let login = try await stremio.login(email: email.trimmingCharacters(in: .whitespaces), password: password)
            let user: JSON.Object? = if let known = login.user { known } else { await stremio.user(login.authKey) }
            return try await keepStremio(p, login.authKey, user ?? JSON.Object())
        } catch let e as StremioRefused {
            return e.message
        } catch {
            return (error as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.")
        }
    }

    /// The same with the key Stremio's own page handed over.
    func signInStremio(_ p: Profile, key: String) async -> String? {
        guard let user = await stremio.user(key) else { return tr("That Stremio sign-in did not go through. Try again.") }
        do { return try await keepStremio(p, key, user) } catch {
            return (error as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.")
        }
    }

    private func keepStremio(_ p: Profile, _ key: String, _ user: JSON.Object) async throws -> String? {
        guard try await vault.writeStremio(p.syncId, authKey: key, user: user) else { return tr("This device needs your key") }
        if p.shareWith != nil { profilesChanged(try await harbor.setShareWith(p.syncId, nil)) }
        await carry.signedIn(p.syncId)
        await accountChanged()
        return nil
    }

    /// What the profiles on this login kept without one goes into it, before it is read.
    func carryIntoStremio(_ holder: String, _ key: String) async {
        guard let p = profiles.first(where: { $0.syncId == holder }) else { return }
        let group = profiles.filter { self.holder($0) == holder }.map(\.syncId)
        let own = active?.syncId == holder ? settings : await readSettings(holder), points = WatchedPoints(settings: own)
        let moved = await carry.run(holder: holder, group: group, key: key, apart: watchesApart(p, among: profiles, settings: own)) { points.of(anime: animeId($0)) }
        // The list on screen was read while they were still going over.
        if moved.addons > 0, center.shelf != nil { await readShelf() }
    }

    func signOutStremio(_ p: Profile) async {
        guard let login = await vault.stremioLogin(p.syncId) else { return }
        do { _ = try await vault.clearStremio(p.syncId, authKey: login.authKey) } catch {
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
        }
        await accountChanged()
    }

    /// Whose Stremio login the profile uses: another's, or its own when nil.
    func shareStremio(_ p: Profile, with other: Profile?) async {
        do { profilesChanged(try await harbor.setShareWith(p.syncId, other?.syncId)) } catch {
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
        }
        await accountChanged()
    }

    /// The library, the addons and Home, read again from the login now in use.
    func accountChanged() async {
        center.shelf = nil
        center.shelfRead = nil
        await readConnections()
        refreshHome()
        await readShelf()
    }

    /// The shelf the active profile's addons are on: its Stremio account's, or Harbor's own.
    func addonShelf() async -> AddonShelf? {
        guard let p = active else { return nil }
        return await shelf(of: holder(p))
    }

    func shelf(of login: String) async -> AddonShelf {
        await vault.stremioKey(login).map { StremioShelf(key: $0, api: stremio) } ?? HarborShelf(vault: vault, syncId: login)
    }

    func readShelf() async {
        guard let shelf = await addonShelf() else { return }
        do {
            let list = try await shelf.read()
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.shelf = list; center.shelfRead = Date(); center.here = addonsHere(besides: shelf.stremio ? list : nil) }
        } catch {
            if center.shelf == nil { center.shelf = [] }
            center.here = addonsHere(besides: shelf.stremio ? center.shelf : nil)
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
        }
    }

    /// Shows the list `change` makes of the addons at once and sends it; it goes back when that fails. What is
    /// written is made of the list as it is now, which another device may have changed: one that can't be read
    /// is never written over. One change waits for the one before.
    @discardableResult
    func changeAddons(quietly: Bool = false, _ change: @escaping ([JSON.Object]) -> [JSON.Object]?) async -> Bool {
        let earlier = center.shelfTurn
        let me = Task {
            _ = await earlier?.value
            guard let shelf = await addonShelf() else { return false }
            let shown = center.shelf
            @MainActor func show(_ l: [JSON.Object]?) { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.shelf = l } }
            if let next = shown.flatMap(change) { show(next) }
            do {
                let before = try await shelf.read()
                guard let next = change(before), next != before else { show(before); return false }
                show(next)
                try await shelf.write(before: before, next: next)
                // What was taken off doesn't come back from this Mac's own list.
                let kept = Set(next.compactMap(AddonManager.urlOf))
                for a in before where !kept.contains(AddonManager.urlOf(a) ?? "") { dropHere(a) }
                refreshHome()
                return true
            } catch {
                show(shown)
                if !quietly { center.say(tr("Couldn't save the change. Try again."), bad: true) }
                return false
            }
        }
        center.shelfTurn = me
        return await me.value
    }

    /// Installs the addon at a pasted address; the words when it can't be.
    func installAddon(_ typed: String) async -> String? {
        guard let url = AddonManager.normalise(typed) else { return tr("Couldn't read that addon URL.") }
        guard let manifest = try? await URLSessionHTTP().send(HTTPRequest("GET", url)).json?.object,
              let found = AddonManager.descriptor(url: url, manifest: manifest) else { return tr("Couldn't read that addon URL.") }
        if center.shelf == nil { await readShelf() }
        if center.shelf?.contains(where: { AddonManager.urlOf($0) == url }) == true { return nil }
        return await extras.addons.apply(found, managed: nil) == nil ? tr("Install failed.") : nil
    }

    // MARK: Home rows

    var homeArrangement: HomeArrangement { HomeArrangement(center.homeDoc) }

    /// Changes how Home is arranged: here at once, then for every profile on the same settings.
    func arrangeHome(_ change: @escaping @Sendable (inout JSON.Object) -> Void) {
        guard let p = active else { return }
        var doc = center.homeDoc ?? homeRows
        change(&doc)
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.homeDoc = doc }
        arrangeRows()
        let vault = vault, ids = settingsSharers(profiles, of: p.syncId), before = center.homeSaving, center = center
        center.homeSaving = Task {
            await before?.value
            for id in ids {
                do {
                    _ = try await vault.writeHome(id) { var next = $0; change(&next); return next }
                } catch {
                    center.say(tr("Couldn't save the change. Try again."), bad: true)
                }
            }
        }
    }

    // MARK: Video tuning

    func tweak(_ key: String) -> String? { setting("mpvTweaks")?[key]?.text }

    func setTweaks(_ changes: [String: String?]) {
        var all = setting("mpvTweaks")?.object ?? JSON.Object()
        for (k, v) in changes { all[k] = v.map(JSON.string) }
        change("mpvTweaks", .object(all))
    }

    func streamFilter(_ id: String) -> CustomStreamFilter? { CustomStreamFilters.saved(settings).first { $0.id == id } }

    // MARK: Harbor account

    func deleteAccount(password: String) async -> String? {
        let account = harbor.accountId
        switch await edits.deleteAccount(password: password, active: active, profiles: profiles) {
        case .deleted(let gone):
            await forget(gone)
            await signOut(.deleted)
            if let account {
                await sessions.forget(account)
                await edits.forgetPrivileges(account)
                owner.erase(account)
                gate?.restart()
            }
            return nil
        case .refused(let why): return tr(why)
        case .ignored: return tr("Something went wrong. Try again.")
        }
    }
}

/// The Mac's sound outputs, as mpv names them.
enum AudioOutputs {
    private static let picked = "audioDeviceName"
    /// Said again when it is unplugged, as the system no longer knows it then.
    static func remember(_ id: String) { UserDefaults.standard.set(all().first { $0.id == id }?.name, forKey: picked) }
    static func name(of id: String) -> String {
        UserDefaults.standard.string(forKey: picked) ?? (id.hasPrefix("coreaudio/") ? String(id.dropFirst(10)) : id)
    }

    static func all() -> [(id: String, name: String)] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard plays(id), let uid = text(id, kAudioDevicePropertyDeviceUID), let name = text(id, kAudioObjectPropertyName) else { return nil }
            return ("coreaudio/\(uid)", name)
        }
    }

    private static func plays(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func text(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
