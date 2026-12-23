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
    func ticked(_ ids: [String], _ episodes: [SeasonEpisode], _ on: Bool) {
        guard let p = app.active, !app.marksInVault, !episodes.isEmpty else { return }
        let book = TakenOff(app.store, profile: p.syncId), t = nowMs()
        for id in ids { book.set(id, episodes, off: !on, now: t) }
    }

    // MARK: Moving the lists

    /// The lists the profile keeps up to date by watching.
    private var kept: [Tracker] {
        [(Tracker.aniList, "anilistAutoSync"), (.mal, "malAutoSync")].filter { app.center.connections[$0.0]?.connected == true && app.flag($0.1) }.map(\.0)
    }

    private func again(_ t: Tracker) -> Bool { app.flag(t == .mal ? "malCountRewatches" : "anilistCountRewatches") }

    /// Past the watched point the episode is the list's progress; before that the title is being watched.
    func watcher(_ r: PlaybackRequest) -> [Scrobbler] {
        let lists = kept
        guard !lists.isEmpty, app.keepsPlace(r), let p = app.active, let entries = entries() else { return [] }
        let ids = [r.title.id] + ([r.meta?.imdbId].compactMap { $0 }), film = r.title.isMovie, listed = film ? nil : seasonEpisode(r.title.id, r.videoId), aired = r.episode?.aired
        let again = Dictionary(uniqueKeysWithValues: lists.map { ($0, again($0)) }), name = r.title.name, keeper = keeper, video = r.videoId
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
    func tell(_ m: Meta, _ episodes: [SeasonEpisode]) {
        let lists = kept
        guard !lists.isEmpty, !episodes.isEmpty, let p = app.active, let entries = entries() else { return }
        let out = Set(releasedEpisodes(m.videos, now: nowMs())), wanted = Set(episodes)
        let videos = m.videos.filter { v in
            let own = SeasonEpisode(season: v.season, episode: v.episode)
            return out.contains(own) && (wanted.contains(own) || seasonEpisode(m.id, v.id).map(wanted.contains) == true)
        }
        let ids = [m.id] + (m.imdbId.map { [$0] } ?? []), again = Dictionary(uniqueKeysWithValues: lists.map { ($0, again($0)) }), keeper = keeper
        Task {
            for at in await entries.furthest(ids, videos) {
                for t in lists { await keeper.watched(p.syncId, t, at, title: m.name, countRewatches: again[t] ?? true) }
            }
        }
    }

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

/// "Synced to AniList", over whatever is on screen (anilist-sync-toast.tsx).
struct SyncBadge: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let desk = model.extras.lists, at = model.setting("syncIndicatorPosition")?.string ?? "top-right", low = at.hasPrefix("bottom")
        ZStack {
            if let b = desk.badge {
                pill(b).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: low ? 14 : -14)))
            }
        }
        .padding(.horizontal, 24).padding(.top, 64).padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.places[at] ?? .topTrailing)
        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: desk.badge)
        .allowsHitTesting(false)
    }

    private static let places: [String: Alignment] = ["top-left": .topLeading, "top-right": .topTrailing, "bottom-left": .bottomLeading, "bottom-right": .bottomTrailing, "bottom-center": .bottom]

    private func pill(_ b: ListsDesk.Badge) -> some View {
        let (kicker, words) = Self.words(b)
        return HStack(spacing: 11) {
            ZStack {
                if case .syncing = b.what { ProgressView().controlSize(.small) } else {
                    Image(systemName: failed(b) ? "exclamationmark" : "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(failed(b) ? Theme.inkMuted : Theme.ink)
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(kicker).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkSubtle)
                Text(words).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail).frame(maxWidth: 300, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
            .contentTransition(.opacity)
        }
        .padding(.leading, 14).padding(.trailing, 20).padding(.vertical, 9)
        .background(Theme.elevated.opacity(0.95), in: .capsule).shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func failed(_ b: ListsDesk.Badge) -> Bool { if case .failed = b.what { true } else { false } }

    private static func words(_ b: ListsDesk.Badge) -> (String, String) {
        let mal = b.tracker == .mal
        func line(_ title: String, _ episode: Int) -> String { tr("{title} · Episode {episode}", ["title": title, "episode": episode]) }
        switch b.what {
        case .syncing(let t, let e, let again): return (again ? mal ? tr("Rewatching on MyAnimeList") : tr("Rewatching on AniList") : mal ? tr("Syncing to MyAnimeList") : tr("Syncing to AniList"), line(t, e))
        case .done(let t, let e, let again): return (again ? mal ? tr("Rewatched on MyAnimeList") : tr("Rewatched on AniList") : mal ? tr("Synced to MyAnimeList") : tr("Synced to AniList"), line(t, e))
        case .watching(let t): return (mal ? tr("Now watching on MyAnimeList") : tr("Now watching on AniList"), t)
        case .failed(_, let away):
            return (mal ? tr("MyAnimeList sync") : tr("AniList sync"), away ? mal ? tr("Couldn't reach MyAnimeList.") : tr("Couldn't reach AniList.") : mal ? tr("MAL did not confirm the update.") : tr("AniList did not confirm the update."))
        }
    }
}
