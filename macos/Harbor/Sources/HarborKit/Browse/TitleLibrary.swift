import Foundation

/// A profile's library as last read.
public struct ProfileLibrary: Hashable, Codable, Sendable {
    /// What the profile saved, newest first.
    public var saved: [LibraryEntry] = []
    /// What it watched or began, last watched first.
    public var history: [LibraryEntry] = []

    public init(saved: [LibraryEntry] = [], history: [LibraryEntry] = []) { self.saved = saved; self.history = history }

    public func contains(_ ids: [String]) -> Bool { saved.contains { e in e.ids.contains(where: ids.contains) } }
    public func contains(_ m: Meta) -> Bool { contains([m.id] + (m.imdbId.map { [$0] } ?? [])) }

    /// The shows this profile is part-way through, for the Shows page (shows.tsx): sixteen at
    /// most, anime left to its own page. `continuing` is the profile's Continue Watching.
    public static func continueShows(_ continuing: [LibItem]) -> [LibItem] {
        Array(continuing.filter { i in i.type == "series" && !["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: i.id.startsWith) }.stableSorted { $0.mtimeMs > $1.mtimeMs }.prefix(16))
    }
}

/// The Library page of a profile, wherever its library lives: its own Stremio login, one it
/// shares, or the account's vault without one. Changes go there too, for the TV and the other
/// Macs to read.
///
///     let library = TitleLibrary(profile: p, profiles: roster, settings: settings, vault: vault, stremio: api, gate: browsing.gate)
///     let now = try await library.load()
///     LibraryView(settings: settings).groups(now.saved)
///     let next = try await library.set(meta, on: true)
public actor TitleLibrary {
    /// The change isn't in the account: this Mac can't write there now.
    public struct Locked: Error, Sendable { public init() {} }

    private let profile: Profile
    private var profiles: [Profile]
    private let settings: JSON.Object?
    private let vault: Vault
    private let stremio: StremioAPI
    private let gate: KidsGate
    private let point: @Sendable (String) -> Double?
    private let now: @Sendable () -> Int
    private var cloud: [LibItem] = []

    /// `point` is the watched point the profile chose for a title, if it did.
    public init(
        profile: Profile, profiles: [Profile], settings: JSON.Object?, vault: Vault, stremio: StremioAPI = StremioAPI(), gate: KidsGate,
        point: @escaping @Sendable (String) -> Double? = { _ in nil }, now: @escaping @Sendable () -> Int = nowMs
    ) {
        self.profile = profile; self.profiles = profiles; self.settings = settings; self.vault = vault; self.stremio = stremio; self.gate = gate
        self.point = point; self.now = now
    }

    /// The household as it is now: who else is on the login decides whose a title is.
    public func use(_ now: [Profile]) { profiles = now }

    private var shared: LibraryShare? { LibraryShare(profile, profiles, settings: settings) }

    /// cw-profile.ts `cwIsPrivate`: what the profile watched is its own record, not the shared cloud's.
    private var watchesApart: Bool { HarborKit.watchesApart(profile, among: profiles, settings: settings) }

    private func key() async -> String? { await vault.stremioKey(loginHolder(profiles, profile.syncId)) }

    private func withRecords(_ share: LibraryShare) async -> LibraryShare {
        var s = share
        for id in s.group { s.records[id] = await vault.owners(id) }
        return s
    }

    /// Reads it again. Throws when Stremio can't be reached; what was read before stays with the caller. `read`: the login's
    /// library, where it was just read.
    @discardableResult
    public func load(_ read: [LibItem]? = nil) async throws -> ProfileLibrary {
        guard let key = await key() else { cloud = []; return await library(nil) }
        let list = if let read { read } else { try await stremio.library(key) }
        cloud = list
        return await library(list)
    }

    /// `cloud`: the login's titles, nil without one. Another reading may put its own in their place meanwhile.
    private func library(_ cloud: [LibItem]?) async -> ProfileLibrary {
        var out = ProfileLibrary()
        let apart = cloud == nil || watchesApart
        let own = apart ? await vault.privatePlaces(profile.syncId) : []
        let marks = apart ? await vault.watchedMarks(profile.syncId) : WatchedMarks(episodes: [], unwatched: [], movies: [])
        func mine(_ ids: [String]) -> LibItem? { own.first { ids.contains($0.id) } }
        func seen(_ ids: [String], _ place: LibItem?) -> Bool {
            !marks.movies.isDisjoint(with: ids) || (place?.state.map { $0.duration > 0 && Double($0.timeOffset) / Double($0.duration) >= point(ids[0]) ?? 0.9 } ?? false)
        }

        if let cloud {
            var share = shared
            if let s = share { share = await withRecords(s) }
            let bookmarked = settings?.bool("libraryBookmarkedOnly") ?? true
            let mineToo = cloud.filter { !$0.removed && !(bookmarked && $0.temp) && share?.owns([$0.id]) != false }
            out.saved = mineToo.map { i in
                if !apart { return LibraryEntry(i, date: Self.date(i.mtime), point: point(i.id)) }
                // On a login it shares, the cloud's place in a title is somebody else's.
                let place = mine([i.id])
                var item = i
                item.state = place?.state
                return LibraryEntry(item, date: Self.date(i.mtime), watched: seen([i.id], place), point: point(i.id))
            }
        } else {
            out.saved = await vault.titles(profile.syncId).map { t in
                var item = t.item
                let place = mine(t.forms)
                item.state = place?.state
                return LibraryEntry(item, ids: t.forms, date: Self.date(item.mtime), watched: seen(t.forms, place), point: point(item.id))
            }
        }
        out.saved = out.saved.stableSorted { $0.date ?? 0 > $1.date ?? 0 }

        let watched = apart ? own : (cloud ?? []).filter { i in
            guard !i.removed || i.temp, let s = i.state else { return false }
            return s.flaggedWatched > 0 || s.timesWatched > 0 || s.timeOffset > 0
        }
        out.history = watched.map { i in
            LibraryEntry(i, date: Self.date(i.state?.lastWatched ?? i.mtime), watched: apart ? seen([i.id], i) : nil, point: point(i.id))
        }.stableSorted { $0.date ?? 0 > $1.date ?? 0 }

        if gate.viewer.isKid {
            out.saved = await gate.filter(out.saved) { ($0.id, $0.item.type) }
            out.history = await gate.filter(out.history) { ($0.id, $0.item.type) }
        }
        return out
    }

    private static func date(_ iso: String) -> Int? { ISODate.instantMs(iso) ?? { let ms = isoMs(iso); return ms > 0 ? ms : nil }() }

    /// Puts a title in the library or takes it out, and gives the library as it is then. On a
    /// shared login the profile's record says whose it is, and the cloud's copy stays while
    /// another profile has it (AppModel.setLibrary, watchlist.ts). Throws when it didn't happen.
    @discardableResult
    public func set(_ m: Meta, on: Bool) async throws -> ProfileLibrary {
        var ids = [m.id]
        if let imdb = m.imdbId, imdb != m.id { ids.append(imdb) }
        guard let key = await key() else {
            guard try await vault.recordTitle(profile.syncId, meta: m, forms: ids, on: on) else { throw Locked() }
            return await library(nil)
        }
        var keep = false
        if let share = shared {
            let s = await withRecords(share)
            if cloud.isEmpty { cloud = try await stremio.library(key) }
            let stored = cloud.filter { ids.contains($0.id) }
            keep = !on && s.heldByOthers(ids)
            // Taken out part-way through, it stays in Continue Watching (removed + temp); a record
            // of "off" would hide it there too, so it is written only where the cloud's copy stays.
            let watching = stored.contains { $0.inProgress(point: point($0.id)) }
            if on || keep || !watching {
                for w in s.writes(ids, on: on, inCloud: stored.contains { !$0.removed }, t: now()) {
                    guard try await vault.recordOwnership(w.profile, ids: ids, on: w.on, t: w.t) else { throw Locked() }
                }
            }
        }
        if !keep {
            // Taken out under whichever of its ids the cloud has it.
            let under = cloud.filter { ids.contains($0.id) && !$0.removed }.map(\.id)
            let imdb = ids.first { $0.startsWith("tt") } ?? m.id
            for id in on ? [under.first ?? imdb] : (under.isEmpty ? [imdb] : under) {
                try await stremio.setInLibrary(key, id: id, type: m.type, name: m.name, poster: m.poster, on: on)
            }
        }
        return try await load()
    }

    /// Puts many in, leaving alone what is there already; how many went in. `step` hears how far it is.
    public func add(_ all: [Meta], step: @Sendable (_ done: Int, _ of: Int) async -> Void = { _, _ in }) async throws -> Int {
        let have = try await load()
        let new = all.filter { !have.contains($0) }.map { m in (meta: m, forms: [m.id] + (m.imdbId.flatMap { $0 == m.id ? nil : [$0] } ?? [])) }
        guard !new.isEmpty else { return 0 }
        guard let key = await key() else {
            guard try await vault.recordTitles(profile.syncId, new) else { throw Locked() }
            return new.count
        }
        if let share = shared {
            let s = await withRecords(share), t = now()
            var writes: [String: [(ids: [String], on: Bool, t: Int)]] = [:]
            for m in new {
                let there = cloud.contains { m.forms.contains($0.id) && !$0.removed }
                for w in s.writes(m.forms, on: true, inCloud: there, t: t) { writes[w.profile, default: []].append((m.forms, w.on, w.t)) }
            }
            for (p, list) in writes { guard try await vault.recordOwnerships(p, list) else { throw Locked() } }
        }
        // One that can't be saved doesn't stop the rest.
        var added = 0, first: Error?
        for (i, m) in new.enumerated() {
            let id = cloud.first { m.forms.contains($0.id) }?.id ?? m.meta.id
            do { try await stremio.setInLibrary(key, id: id, type: m.meta.type, name: m.meta.name, poster: m.meta.poster, on: true); added += 1 } catch { first = first ?? error }
            await step(i + 1, new.count)
        }
        if added == 0, let first { throw first }
        return added
    }

    /// Forgets what was watched of a title in the Stremio account. False where the history isn't
    /// Stremio's to clear: an anime id, or a profile whose watching is its own record.
    public func clearHistory(_ id: String) async throws -> Bool {
        guard let key = await key(), !watchesApart, !["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: id.startsWith) else { return false }
        try await stremio.clearHistory(key, id: id)
        return true
    }
}

/// Whether what the profile watches is kept apart from the Stremio account it shares with others here.
public func watchesApart(_ profile: Profile, among profiles: [Profile], settings: JSON.Object?) -> Bool {
    let holder = loginHolder(profiles, profile.syncId)
    guard profiles.contains(where: { $0.syncId != profile.syncId && loginHolder(profiles, $0.syncId) == holder }) else { return false }
    return settings?.bool("cwPerProfile") == true || (LibraryShare.separates(settings) && holder != profile.syncId)
}
