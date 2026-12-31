import HarborKit
import HarborPlayer
import SwiftUI

/// Which of Continue Watching a page shows: anime can be kept to its own page, and Shows has its series.
enum ContinueKind { case all, titles, anime, shows }

extension AppModel {
    var continueRules: ContinueRules { ContinueRules(settings: settings, apart: flag("cwPerProfile")) }

    func continueWatching(_ kind: ContinueKind) -> [ContinueItem] {
        if kind == .shows { return Array(home.continueWatching.filter { !$0.title.isMovie && $0.anime != true && !animeId($0.title.id) }.prefix(16)) }
        guard continueRules.animeApart, kind != .all else { return kind == .anime ? [] : home.continueWatching }
        return home.continueWatching.filter { ($0.anime == true) == (kind == .anime) }
    }

    /// Everything left part-way, from where Settings say, with finished episodes moved on to the next.
    /// While Stremio's library can't be read, what was last seen stays under what was watched since.
    func gatherContinue(_ p: Profile) async -> [ContinueItem] {
        let now = await continueNow(p)
        guard libraryUnread, !privateWatching else { return now }
        return now + home.continueWatching.filter { kept in !now.contains { $0.title.id == kept.title.id } }
    }

    private func continueNow(_ p: Profile) async -> [ContinueItem] {
        let rules = continueRules, points = WatchedPoints(settings: settings), now = nowMs()
        var own: [LibItem]
        if privateWatching {
            own = await vault.privateContinue(p.syncId, finished: true) { points.of(anime: animeId($0)) }
        } else {
            own = library.filter { !$0.removed || $0.temp }.filter { i in
                i.inProgress(point: point(i.id)) || i.type != "movie" && (i.state?.timeOffset ?? 0) > 0 || rules.advances && i.finishedLately(now: now, point: point(i.id))
            }.sorted { $0.mtimeMs > $1.mtimeMs }
        }
        own = oneOfEach(own, among: privateWatching ? await vault.privatePlaces(p.syncId) : library) { browse?.ids.imdb($0) ?? $0 }
        if !rules.library { own = rules.downloads ? own.filter { i in extras.downloads.items.contains { $0.titleId == i.id } } : [] }
        if let b = browse, b.isKid {
            let going = own.filter { $0.inProgress(point: point($0.id)) }
            return await b.browsing.gate.allowed(Array(going.prefix(20))).map { ContinueItem($0) }
        }
        var places: [TrackerPlace] = []
        // Asked side by side; what they say goes in as before, Trakt first.
        let from = rules.trackers
        async let trakt = from.contains(.trakt) ? trackers.places(p.syncId, .trakt) : nil
        async let simkl = from.contains(.simkl) ? trackers.places(p.syncId, .simkl) : nil
        async let publicMeta = rules.publicMeta ? publicMetaPlaces(p) : nil
        let found: [(from: Tracker?, on: Bool, places: [TrackerPlace]?)] = [
            (.trakt, from.contains(.trakt), await trakt), (.simkl, from.contains(.simkl), await simkl), (nil, rules.publicMeta, await publicMeta),
        ]
        guard active?.syncId == p.syncId else { return [] }
        for f in found where f.on {
            if let now = f.places { places += now; keptPlaces[f.from] = now } else { places += keptPlaces[f.from] ?? [] }
        }
        let gone = places.isEmpty ? [:] : TrackerDismissals(store, profile: p.syncId).all
        let all = TrackerPlaces.merged(own, places, gone: gone) { !$0.inProgress(point: point($0.id)) }
        return await movedOn(all, rules, p)
    }

    /// What was left part-way on PublicMetaDB, under the ids titles go by here where they can be found out; nil when it couldn't be asked.
    private func publicMetaPlaces(_ p: Profile) async -> [TrackerPlace]? {
        guard extras.sites.publicMetaState.connected else { return [] }
        guard let found = try? await extras.sites.publicMeta.places(p.syncId) else { return nil }
        guard let b = browse else { return TrackerPlaces.publicMeta(found) { _ in nil } }
        let unknown = TrackerPlaces.publicMeta(Array(found.prefix(60))) { b.ids.imdb($0) }.map(\.item).filter { $0.id.hasPrefix("tmdb:") }.map(TitleRef.init)
        if b.hasKey { await withTaskGroup(of: Void.self) { g in for t in unknown { g.addTask { _ = await b.resolved(t) } } } }
        return TrackerPlaces.publicMeta(found) { b.ids.imdb($0) }
    }

    /// The first 20 that still have something to go on with. Shows are asked about a few at a time.
    private func movedOn(_ all: [(item: LibItem, from: TrackerPlace?)], _ rules: ContinueRules, _ p: Profile) async -> [ContinueItem] {
        var out: [ContinueItem] = []
        let hides = flag("episodeHiding") ? HiddenEpisodes(store, profile: p.syncId) : nil
        var rest = Array(all.prefix(80))[...]
        while out.count < 20, !rest.isEmpty {
            let batch = rest.prefix(8)
            rest = rest.dropFirst(8)
            let shows = batch.filter { !$0.item.inProgress(point: point($0.item.id)) }.map(\.item)
            let metas = rules.advances || rules.hidesCaughtUp || rules.counts ? await showPages(shows) : [:]
            for (item, from) in batch {
                var c = ContinueItem(item)
                c.anime = isAnime(id: item.id, genres: []) || from?.anime == true ? true : nil
                c.from = from?.from
                guard shows.contains(where: { $0.id == item.id }) else { out.append(c); continue }
                guard let meta = metas[item.id] else { continue }
                if isAnime(id: meta.id, genres: meta.genres) { c.anime = true }
                let seen = await watched(meta, place: item).episodes
                switch rules.after(item, episodes: meta.videos, watched: seen, hidden: hides?.of(meta.id) ?? [], clock: BrowseClock(), anime: c.anime == true) {
                case .leaves: continue
                case .stays: if item.finishedLately(now: nowMs(), point: point(item.id)) { continue }
                case .moves(let v): if rules.advances { c.move(to: v) }
                case .waits(let v):
                    if let v { c.move(to: v) }
                    c.airs = v?.released ?? ""
                }
                out.append(c)
            }
        }
        return Array(out.prefix(20))
    }

    /// The shows' pages, each asked for once in six hours, or `anew`. The last one stands in for one that doesn't answer.
    func showPages(_ items: [LibItem], anew: Bool = false) async -> [String: Meta] {
        let now = nowMs()
        var out: [String: Meta] = [:], missing: [LibItem] = []
        for i in items {
            let k = keptShows[i.id]
            out[i.id] = k?.meta
            if anew || now - (k?.at ?? 0) >= 21_600_000 { missing.append(i) }
        }
        guard !missing.isEmpty else { return out }
        let client = client, addons = MetaSources.ordered(addons, settings), cinemeta = flag("cinemetaEnabled"), strict = browse?.sources(addons).strict == true
        await withTaskGroup(of: (String, Meta?).self) { group in
            for i in missing { group.addTask { (i.id, try? await client.meta(addons, type: "series", id: i.id, name: i.name, strict: strict, cinemeta: cinemeta)) } }
            for await (id, meta) in group {
                guard let meta, !meta.videos.isEmpty else { continue }
                out[id] = meta
                keptShows[id] = (now, meta)
            }
        }
        return out
    }

    /// The card's own picture: the frame it was left at, or the episode's still where Settings prefer it.
    func continuePicture(_ item: ContinueItem) -> String? {
        _ = framesTurn
        let still = item.still.flatMap { episodeStill($0, sharp: true) }
        if item.upNext == true { return still }
        if flag("cwPreferEpisodeStill"), let still { return still }
        guard let p = active, KeptFrames.days(settings) > 0 else { return still }
        return frames.kept.file(KeptFrames.key(profile: p.syncId, title: item.title.id))?.absoluteString ?? still
    }

    /// Not out yet, and Settings say to wait for it.
    func mayPlay(_ item: ContinueItem) -> Bool {
        guard let airs = item.airs, !continueRules.playsUnreleased else { return true }
        let at = EpisodeDates.out(airs, BrowseClock())
        return at > 0 && at <= nowMs()
    }

    /// The trackers' part of taking a title off the row.
    func forgetAtTrackers(_ item: ContinueItem) { forgetting(item)?() }

    /// The same for later, of the profile that is on now.
    func forgetting(_ item: ContinueItem) -> (() -> Void)? {
        guard let p = active else { return nil }
        let rules = continueRules, held = keptPlaces.values.flatMap { $0 }.filter { $0.item.id == item.title.id || $0.alternates.contains(item.title.id) }
        return { [self] in
            frames.kept.forget([KeptFrames.key(profile: p.syncId, title: item.title.id)])
            guard !rules.trackers.isEmpty || rules.publicMeta else { return }
            TrackerDismissals(store, profile: p.syncId).add([item.title.id] + held.flatMap { [$0.item.id] + $0.alternates }, now: nowMs())
            guard rules.clearsTrackers else { return }
            let trackers = trackers, site = extras.sites.publicMeta
            Task {
                for h in held {
                    if h.tracker != nil { await trackers.forget(p.syncId, h) } else if let place = h.place { await site.dismiss(p.syncId, place) }
                }
            }
        }
    }
}

extension ContinueItem {
    mutating func move(to v: Video) {
        videoId = v.id
        season = v.season
        episode = v.episode
        still = v.thumbnail
        offsetMs = 0
        durationMs = 0
        upNext = true
    }

    /// "in 2d 4h" until the episode is out.
    func countdown(now: Date, zone: TimeZone = .current) -> String? {
        guard let airs else { return nil }
        let at = EpisodeDates.out(airs, BrowseClock(zone: zone))
        guard at > 0 else { return tr("Airing soon") }
        let minutes = Int((Double(at) - now.timeIntervalSince1970 * 1000) / 60_000)
        if minutes <= 0 { return tr("Airing now") }
        let days = minutes / 1440, hours = minutes / 60 % 24
        if days > 0 { return tr("in {days}d {hours}h", ["days": days, "hours": hours]) }
        return hours > 0 ? tr("in {hours}h {minutes}m", ["hours": hours, "minutes": minutes % 60]) : tr("in {minutes}m", ["minutes": max(1, minutes)])
    }
}

extension AppModel {
    /// Continue Watching has something in it; the queue's card counts where the row shows it.
    func continues(_ kind: ContinueKind) -> Bool {
        !continueWatching(kind).isEmpty || kind != .anime && kind != .shows && extras.lineup.state.resumeItem != nil
    }
}

/// Takes the frames while something plays.
@MainActor
final class FrameDesk {
    let kept = KeptFrames(folder: AppPaths.support.appending(path: "Frames", directoryHint: .isDirectory))

    /// `closing`: the last chance, so a frame of a minute ago is taken again.
    func take(_ req: PlaybackRequest, atMs: Int, of durationMs: Int, model: AppModel, player: Player, closing: Bool) async {
        guard System.showsFilm, let p = model.active, KeptFrames.days(model.settings) > 0, !req.isChannel, !req.isPlaylistFilm, KeptFrames.worthTaking(atMs: atMs, of: durationMs) else { return }
        let key = KeptFrames.key(profile: p.syncId, title: req.title.id), now = nowMs()
        guard closing || kept.isDue(key, now: now) else { return }
        let file = FileManager.default.temporaryDirectory.appending(path: "frame-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        guard await player.run(["screenshot-to-file", file.path, "video"]) == nil else { return }
        let side = model.flag("cwSnapshotFullQuality") ? 1280 : 640, kept = kept
        await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return }
            let data = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(out, small, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
            if CGImageDestinationFinalize(out) { kept.keep(key, data as Data, now: now) }
        }.value
    }
}
