import HarborKit
import SwiftUI

/// The form for a new profile, opened from inside the app. `from`: what was pressed for it.
struct AddingProfile: Equatable { var from: CGRect? }

/// What one profile brings to another, as the form has it ticked.
struct ProfileBring: Equatable {
    var parts: Set<ProfileCopy.Part> = []
    var addons: Set<String> = []
    var addonsHow = ProfileCopy.How.merge
    var watchlistHow = ProfileCopy.How.merge

    var isEmpty: Bool { parts.isEmpty }

    mutating func turn(_ part: ProfileCopy.Part, _ source: ProfileSource?) {
        if parts.remove(part) != nil {
            if part == .addons { addonsHow = .merge }
            if part == .watchlist { watchlistHow = .merge }
            return
        }
        parts.insert(part)
        if part == .addons { addons = ProfileCopy.usual(source?.addons ?? []) }
    }

    mutating func turn(addon url: String) {
        if addons.remove(url) == nil { addons.insert(url) }
        addonsHow = .merge
    }
}

/// What a profile has to give: its addons and its library.
struct ProfileSource {
    var addons: [JSON.Object] = []
    var saved: [LibraryEntry] = []

    func overlap(with other: ProfileSource) -> Int {
        let theirs = Set(other.saved.flatMap(\.ids))
        return saved.count { !theirs.isDisjoint(with: $0.ids) }
    }
}

extension AppModel {
    func newProfile(from: CGRect? = nil) {
        guard adding == nil, allows(.addProfiles) else { return }
        adding = AddingProfile(from: from)
    }

    /// A whole new profile. `picture` is one of its own, which stays on this Mac; `opens`: a child's PIN is asked
    /// for on the way in too. Nil when it couldn't be made, which has been said.
    func create(_ draft: ProfileDraft, picture: Data?, pin: String?, opens: Bool, bring: ProfileBring) async -> Profile? {
        var draft = draft
        let main = primary, bring = draft.kid == nil && !draft.shares ? bring : ProfileBring()
        if bring.parts.contains(.settings) { draft.settingsLinked = false }
        let id = newSyncId()
        switch await edits.add(draft, id: id) {
        case .done(let list, _):
            await trackers.startFresh(id, kid: draft.kid != nil)
            if let picture { OwnPictures.shared.put(picture, for: id) }
            profilesChanged(list)
        case .refused(let why): center.say(tr(why), bad: true); return nil
        case .ignored: return nil
        }
        guard let made = profiles.first(where: { $0.syncId == id }) else { return nil }
        if let pin {
            await setPin(made, pin)
            if made.kid, opens { await setPinOpens(made, true) }
        }
        if let main, !bring.isEmpty { await self.bring(bring, from: main, to: made) }
        return profiles.first { $0.syncId == id }
    }

    // MARK: From one to another

    private func library(of p: Profile) async -> TitleLibrary {
        let settings = await readSettings(p.syncId)
        let from = await trackers.source(p.syncId, "tmdbKey") == "own" ? p.syncId : primary?.syncId ?? p.syncId
        let gate = Browsing(profile: p, settings: settings, tmdbKey: await vault.sealedSetting(from, "tmdbKey"), http: DevTmdb.http).gate
        let points = WatchedPoints(settings: settings)
        return TitleLibrary(profile: p, profiles: profiles, settings: settings, vault: vault, stremio: stremio, gate: gate, point: { points.of(anime: animeId($0)) })
    }

    func source(of p: Profile) async -> ProfileSource {
        async let addons = try? shelf(of: holder(p)).read()
        async let saved = try? library(of: p).load().saved
        return await ProfileSource(addons: addons ?? [], saved: saved ?? [])
    }

    /// Copies what was ticked, and says how it went. What `to` watched itself stays beside what it gets.
    @discardableResult
    func bring(_ b: ProfileBring, from: Profile, to: Profile) async -> Bool {
        await flushSettings()
        await center.homeSaving?.value
        var ok = true
        if b.parts.contains(.settings) {
            if to.settingsLinked { ok = await edit { setSettingsLinked($0, syncId: to.syncId, linked: false, now: $1) } }
            if ok { ok = await settingsWriter.copy(from: from.syncId, to: to.syncId, among: profiles) }
        }
        let target = profiles.first { $0.syncId == to.syncId } ?? to
        do {
            if !b.parts.isDisjoint(with: [.settings, .watched, .places]) {
                let elsewhere = try await inStremio(from, b.parts)
                ok = try await vault.copy(from: from.syncId, to: to.syncId, b.parts, elsewhere: elsewhere) && ok
                // One with a login of its own reads its places there.
                if b.parts.contains(.places), await vault.stremioKey(target.syncId) != nil { await carry.signedIn(target.syncId) }
            }
            if b.parts.contains(.addons), !b.addons.isEmpty { try await bringAddons(b, from: from, to: target) }
            if b.parts.contains(.watchlist) { try await bringWatchlist(b.watchlistHow, from: from, to: target) }
        } catch {
            log.error("not everything reached the other profile")
            ok = false
        }
        if ok { center.say(tr("Data copied from {name}", ["name": from.name])) } else {
            center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
        }
        if to.syncId == active?.syncId {
            settings = await readSettings(to.syncId)
            settingsChanged(["uiLanguage", "trayAlwaysOnTop", "hideWatchedInCatalogs"])
            await accountChanged()
        }
        return ok
    }

    /// What `p` has watched where its Stremio login keeps it (marksInStremio, privateWatching).
    private func inStremio(_ p: Profile, _ parts: Set<ProfileCopy.Part>) async throws -> [VaultEdit] {
        let holder = holder(p), here = p.syncId == active?.syncId
        guard !parts.isDisjoint(with: [.watched, .places]), let key = await vault.stremioKey(holder) else { return [] }
        let own = here ? settings : await readSettings(p.syncId), points = WatchedPoints(settings: own)
        var parts = parts
        if watchesApart(p, among: profiles, settings: own) {
            parts.remove(.places)
            if holder != p.syncId { parts.remove(.watched) }
        }
        guard !parts.isDisjoint(with: [.watched, .places]) else { return [] }
        let library = here && !libraryUnread ? library : watching.waiting.over(try await stremio.library(key), of: holder)
        let pages = parts.contains(.watched) ? await showPages(ProfileCopy.ticked(library)) : [:]
        return ProfileCopy.history(library, parts, episodes: pages.mapValues(\.videos)) { points.of(anime: animeId($0)) }
    }

    private func bringAddons(_ b: ProfileBring, from: Profile, to: Profile) async throws {
        let theirs = try await shelf(of: holder(from)).read(), shelf = await shelf(of: holder(to))
        let before = try await shelf.read(), next = ProfileCopy.addons(theirs, picked: b.addons, into: before, b.addonsHow)
        guard next != before else { return }
        try await shelf.write(before: before, next: next)
        // One switched off there comes switched off; one it had already stays as it was.
        let had = Set(before.compactMap(AddonManager.urlOf)), off = AddonSwitches.off(secrets, from.syncId)
        for url in next.compactMap(AddonManager.urlOf) where !had.contains(url) && off.contains(url) { AddonSwitches.set(url, on: false, secrets, to.syncId) }
    }

    private func bringWatchlist(_ how: ProfileCopy.How, from: Profile, to: Profile) async throws {
        let theirs = try await library(of: from).load().saved, mine = await library(of: to)
        func meta(_ e: LibraryEntry) -> Meta {
            Meta(id: e.id, type: e.item.type, name: e.item.name, poster: e.item.poster, imdbId: e.ids.first { $0.hasPrefix("tt") })
        }
        if how == .replace {
            let keep = Set(theirs.flatMap(\.ids)), before = try await mine.load().saved
            for e in before where keep.isDisjoint(with: e.ids) { try await mine.set(meta(e), on: false) }
        }
        _ = try await mine.add(theirs.map(meta))
    }

    // MARK: The primary

    /// The primary role goes to `p`; true when it has it.
    func makePrimary(_ p: Profile) async -> Bool {
        await flushSettings()
        switch await edits.makePrimary(p, trackers: trackers, active: active, profiles: profiles) {
        case .done(let list, _):
            profilesChanged(list)
            extras.identity.crowned(p)
            await readConnections()
            browseAgain()
            return true
        case .refused(let why): center.say(tr(why), bad: true); return false
        case .ignored: return false
        }
    }
}

// MARK: Its picture

extension AppModel {
    /// A picture for a profile that is there; nil takes it off. `tracker`: whose it is, which it then follows.
    func wear(_ pick: PictureRequest.Pick?, _ p: Profile, tracker: Tracker? = nil) {
        let id = p.syncId, colour = p.color
        if id == active?.syncId { follow(tracker) }
        if case .own(let data) = pick {
            OwnPictures.shared.put(data, for: id)
            extras.identity.picture(data, of: p)
            if p.isPrimary { extras.social.pictureChanged(own: true) }
            return
        }
        OwnPictures.shared.put(nil, for: id)
        Task {
            await edit { doc, now in
                guard case .bundled(let address) = pick else { return setProfileColour(doc, syncId: id, colour: colour, now: now) }
                return setProfilePicture(doc, syncId: id, avatar: address, now: now)
            }
            if p.isPrimary { extras.social.pictureChanged() }
        }
    }

    /// One tracker's picture at a time, or none.
    private func follow(_ t: Tracker?) {
        let wrong = Tracker.allCases.filter { flag($0.wears) != ($0 == t) }
        if !wrong.isEmpty { change(Dictionary(uniqueKeysWithValues: wrong.map { ($0.wears, .bool($0 == t)) })) }
    }

    /// "Use my Trakt avatar as my Harbor avatar", on or off.
    func wear(_ t: Tracker, _ on: Bool, _ p: Profile) async {
        guard on else { return wear(nil, p) }
        switch await trackerPicture(t) {
        case .picture(let data): if profiles.contains(where: { $0.syncId == p.syncId }) { wear(.own(data), p, tracker: t) }
        case .none: center.say(t.hasNoPicture, bad: true)
        case .failed: center.say(t.isAway, bad: true)
        }
    }
}

extension Tracker {
    /// The setting that says its picture is worn.
    var wears: String {
        switch self {
        case .trakt: "useTraktAvatar"
        case .simkl: "useSimklAvatar"
        case .mal: "useMalAvatar"
        case .aniList: "useAnilistAvatar"
        }
    }

    var useAvatar: String { self == .trakt ? tr("Use Trakt avatar") : self == .simkl ? tr("Use Simkl avatar") : tr("Use AniList avatar") }

    var hasNoPicture: String {
        switch self {
        case .trakt: tr("Couldn't find a Trakt avatar on your account.")
        case .simkl: tr("Couldn't find a Simkl avatar on your account.")
        case .mal: tr("Couldn't find a MyAnimeList avatar on your account.")
        case .aniList: tr("Couldn't find an AniList avatar on your account.")
        }
    }

    var isAway: String {
        switch self {
        case .trakt: tr("Couldn't reach Trakt.")
        case .simkl: tr("Couldn't reach Simkl.")
        case .mal: tr("Couldn't reach MyAnimeList.")
        case .aniList: tr("Couldn't reach AniList.")
        }
    }

    /// Those a profile's picture can be taken from in its form.
    static let pictured: [Tracker] = [.trakt, .aniList, .simkl]
}

// MARK: A tracker's picture

enum TrackerPicture { case picture(Data), none, failed }

extension AppModel {
    /// The picture the person has at a tracker, as one of the profile's own.
    func trackerPicture(_ t: Tracker) async -> TrackerPicture {
        guard let p = active, let address = await trackers.face(p.syncId, t) else { return .none }
        guard let url = URL(string: address), let (data, answer) = try? await CountedSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20)),
              (answer as? HTTPURLResponse)?.statusCode == 200, let small = Pictures.avatar(data) else { return .failed }
        return .picture(small)
    }
}
