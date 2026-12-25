import HarborKit
import Observation
import SwiftUI

/// What the profile's trackers know was watched, and the anime lists kept at what is watched here
/// (use-watched-sets.ts, use-resume-autosave.ts, use-anime-watched-routing.ts).
@MainActor
@Observable
final class ListsDesk {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private(set) lazy var elsewhere = WatchedElsewhere(app.trackers)
    @ObservationIgnored private lazy var keeper = AnimeListKeeper(app.trackers, store: app.store) { [weak self] t, e in Task { @MainActor in self?.said(t, e) } }
    @ObservationIgnored private var known: (session: ObjectIdentifier, entries: AnimeEntries)?
    /// Ticks the trackers have for a title, kept while the profile is in.
    @ObservationIgnored private var ticks: [String: Set<String>] = [:]
    /// What the badge says; nil when it is away.
    private(set) var badge: Badge?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    struct Badge: Equatable { var tracker: Tracker, what: ListSync }

    init(app: AppModel) { self.app = app }

    private func entries() -> AnimeEntries? {
        guard let b = app.browse else { return nil }
        if let known, known.session == ObjectIdentifier(b) { return known.entries }
        let made = b.browsing.animeEntries()
        known = (ObjectIdentifier(b), made)
        ticks = [:]
        return made
    }

    // MARK: Ticks

    /// The marks with the trackers' own, as far as they have been read.
    func with(_ own: Set<String>, _ m: Meta) async -> Set<String> {
        guard let p = app.active, let there = ticks["\(p.syncId)|\(m.id)"], !there.isEmpty else { return own }
        return await merged(own, there, m, p)
    }

    private func merged(_ own: Set<String>, _ there: Set<String>, _ m: Meta, _ p: Profile) async -> Set<String> {
        let off = app.marksInVault ? await app.vault.watchedMarks(p.syncId).unwatched : Set(TakenOff(app.store, profile: p.syncId).all.keys)
        return withElsewhere(own, there, ids: idForms([m.id] + (m.imdbId.map { [$0] } ?? [])), off: off)
    }

    /// Reads what Trakt, Simkl and PublicMetaDB have of a show. True when that ticks something new.
    func read(_ m: Meta) async -> Bool {
        guard let p = app.active, !p.kid, m.type != "movie" else { return false }
        async let lists = elsewhere.episodes(p.syncId, m)
        async let site = app.extras.sites.publicMetaState.connected ? app.extras.sites.publicMeta.seen(p.syncId, m, episodes: m.videos.compactMap(\.place)) : nil
        let (a, b) = await (lists, site)
        let there = b?.episodes ?? []
        return keep(a.union(there.isEmpty ? [] : m.videos.filter { v in v.place.map(there.contains) ?? false }.map(\.key)), m, p)
    }

    /// What AniList and MyAnimeList count of the entry a season is. True when that ticks something new.
    func read(_ m: Meta, season: Int, standing: TitleStanding?) async -> Bool {
        guard let p = app.active, !p.kid, let b = app.browse, !b.lists.connected.isDisjoint(with: [.aniList, .mal]), let part = await entries()?.part(m, season: season) else { return false }
        let there: [Tracker: TrackedTitle]
        if let s = standing, s.ids.mal == part.ids.mal, s.ids.aniList == part.ids.aniList { there = s.on } else { there = await b.lists.lists.counts(part.ids) }
        var out = Set<String>()
        for t in [Tracker.aniList, .mal] {
            guard let x = there[t], x.status != nil else { continue }
            out.formUnion(countedEpisodes(part.videos, progress: x.progress, completed: x.status == .completed, total: x.total, now: nowMs()))
        }
        return keep(out, m, p)
    }

    private func keep(_ found: Set<String>, _ m: Meta, _ p: Profile) -> Bool {
        let key = "\(p.syncId)|\(m.id)", was = ticks[key] ?? []
        guard app.active?.syncId == p.syncId, !found.isSubset(of: was) else { return false }
        ticks[key] = was.union(found)
        return true
    }

    /// A tick set or taken back by hand, where the profile's marks are Stremio's alone.
    func ticked(_ ids: [String], _ episodes: [SeasonEpisode], _ on: Bool, _ w: Presser) {
        guard !w.inVault, !episodes.isEmpty else { return }
        let book = TakenOff(app.store, profile: w.profile.syncId), t = nowMs()
        for id in ids { book.set(id, episodes, off: !on, now: t) }
    }

    // MARK: Moving the lists

    /// The lists the profile keeps up to date by watching, and whether each counts what is watched again.
    struct Kept { var lists: [Tracker], again: [Tracker: Bool], entries: AnimeEntries }

    func keptUp() -> Kept? {
        let lists = [(Tracker.aniList, "anilistAutoSync"), (.mal, "malAutoSync")].filter { app.center.connections[$0.0]?.listens == true && app.flag($0.1) }.map(\.0)
        guard !lists.isEmpty, let entries = entries() else { return nil }
        return Kept(lists: lists, again: Dictionary(uniqueKeysWithValues: lists.map { ($0, app.flag($0 == .mal ? "malCountRewatches" : "anilistCountRewatches")) }), entries: entries)
    }

    /// Past the watched point the episode is the list's progress; before that the title is being watched.
    func watcher(_ r: PlaybackRequest) -> [Scrobbler] {
        guard app.keepsPlace(r), let p = app.active, let k = keptUp() else { return [] }
        let ids = [r.title.id] + ([r.meta?.imdbId].compactMap { $0 }), film = r.title.isMovie, listed = film ? nil : seasonEpisode(r.title.id, r.videoId), aired = r.episode?.aired
        let lists = k.lists, again = k.again, entries = k.entries, name = r.title.name, keeper = keeper, video = r.videoId
        return [Scrobbler(lists: AnimeWatch(point: app.point(r.title.id)) { ready in
            Task {
                guard let at = await entries.at(ids, videoId: video, listed: listed, aired: aired) else { return }
                await withTaskGroup(of: Void.self) { g in
                    for t in lists {
                        g.addTask { if ready { await keeper.watched(p.syncId, t, at, title: name, countRewatches: again[t] ?? true) } else { await keeper.watching(p.syncId, t, at.ids, title: name) } }
                    }
                }
            }
        })]
    }

    /// Episodes ticked by hand move the lists to the furthest one of each entry.
    func tell(_ m: Meta, _ episodes: [SeasonEpisode], _ w: Presser) {
        guard let k = w.lists, !episodes.isEmpty else { return }
        let out = Set(releasedEpisodes(m.videos, now: nowMs())), wanted = Set(episodes)
        let videos = m.videos.filter { v in
            let own = SeasonEpisode(season: v.season, episode: v.episode)
            return out.contains(own) && (wanted.contains(own) || seasonEpisode(m.id, v.id).map(wanted.contains) == true)
        }
        let ids = [m.id] + (m.imdbId.map { [$0] } ?? []), p = w.profile, keeper = keeper
        Task {
            for at in await k.entries.furthest(ids, videos) {
                for t in k.lists { await keeper.watched(p.syncId, t, at, title: m.name, countRewatches: k.again[t] ?? true) }
            }
        }
    }

    /// What the lists weren't told while the phone was locked, or their token refused. True when nothing is left.
    func sendWaiting(_ profile: String) async -> Bool { await keeper.sendWaiting(profile) }
    func anyWaiting(_ profile: String) async -> Bool { await keeper.anyWaiting(profile) }

    // MARK: The badge

    private func said(_ t: Tracker, _ e: ListSync) {
        guard app.flag(t == .mal ? "malSyncIndicator" : "anilistSyncIndicator") else { return }
        leaving?.cancel()
        badge = Badge(tracker: t, what: e)
        if case .syncing = e { return }
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(4200))) != nil else { return }
            self?.badge = nil
        }
    }
}
