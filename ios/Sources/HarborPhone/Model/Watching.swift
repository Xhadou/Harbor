import HarborKit
import SwiftUI

// What was left part-way, and saving it: the Mac's ContinueDesk and Saving, without the trackers.

extension PhoneModel {
    var marksInStremio: Bool { activeKey != nil && (!privateWatching || active.map { holder($0) == $0.syncId } == true) }

    func gatherContinue(_ p: Profile) async -> [ContinueItem] {
        let now = nowMs(), points = WatchedPoints(settings: settings), rules = ContinueRules(settings: settings, apart: settings?["cwPerProfile"]?.bool ?? false)
        var own: [LibItem]
        if privateWatching {
            own = await vault.privateContinue(p.syncId, finished: true) { points.of(anime: animeId($0)) }
        } else {
            own = library.filter { !$0.removed || $0.temp }.filter { $0.inProgress(point: point($0.id)) || $0.type != "movie" && ($0.state?.timeOffset ?? 0) > 0 || rules.advances && $0.finishedLately(now: now, point: point($0.id)) }
                .sorted { $0.mtimeMs > $1.mtimeMs }
        }
        own = Array(oneOfEach(own, among: privateWatching ? await vault.privatePlaces(p.syncId) : library) { $0 }.prefix(40))
        // Shows whose last episode is done move on to the next, which their pages know.
        let shows = own.filter { !$0.inProgress(point: point($0.id)) }
        let client = client, addons = addons
        var pages: [String: Meta] = [:]
        await withTaskGroup(of: (String, Meta?).self) { g in
            for i in shows { g.addTask { (i.id, try? await client.meta(addons, type: "series", id: i.id, name: i.name)) } }
            for await (id, meta) in g { pages[id] = meta }
        }
        var out: [ContinueItem] = []
        for item in own {
            var c = ContinueItem(item)
            guard shows.contains(where: { $0.id == item.id }) else { out.append(c); continue }
            guard let meta = pages[item.id], !meta.videos.isEmpty else { continue }
            let seen = await watched(meta, among: item)
            switch rules.after(item, episodes: meta.videos, watched: seen, now: now, anime: animeId(item.id)) {
            case .leaves, .waits: continue
            case .stays: if item.finishedLately(now: now, point: point(item.id)) { continue }
            case .moves(let v):
                c.videoId = v.id; c.season = v.season; c.episode = v.episode; c.offsetMs = 0; c.durationMs = 0; c.upNext = true
            }
            out.append(c)
        }
        return Array(out.prefix(20))
    }

    /// After a playback: a show whose episode is done goes on with its next.
    func refreshContinue() async {
        guard let p = active else { return }
        await saving?.value
        let going = await gatherContinue(p)
        guard active?.syncId == p.syncId, playing == nil, going != home.continueWatching else { return }
        withAnimation(Motion.quick) { home.continueWatching = going }
        home.keep(p.syncId)
    }

    /// The keys ("1:4") of a show's episodes that were seen.
    func watched(_ meta: Meta, among item: LibItem? = nil) async -> Set<String> {
        guard let p = active else { return [] }
        let place = item ?? library.first { $0.id == meta.id }
        return episodesWatched(ids: [meta.id], cloud: marksInStremio ? library.first { $0.id == meta.id } : nil, videos: meta.videos,
                               marks: await vault.watchedMarks(p.syncId), place: place, point: point(meta.id))
    }

    /// Where a film or an episode was left, when it isn't finished.
    func left(_ title: TitleRef, videoId: String) async -> (ms: Int, of: Int)? {
        guard let p = active else { return nil }
        let film = title.isMovie
        let places = privateWatching ? await vault.privatePlaces(p.syncId) : library
        guard let item = places.first(where: { $0.id == title.id && (film || $0.state?.videoId == videoId) }),
              let ms = item.leftAt(videoId, film: film, point: point(title.id)) else { return nil }
        return (ms, item.state?.duration ?? 0)
    }

    /// One save of a playback. `resting`: paused, closed or put away, not just another while.
    func keepPlace(_ play: Playing, offsetMs: Int, durationMs: Int, resting: Bool) {
        guard let p = active, durationMs > 0, offsetMs > 5_000 else { return }
        let t = play.title, now = nowMs(), point = point(t.id), type = t.isMovie ? "movie" : "series"
        let progress = OwnProgress.make(id: t.id, type: type, name: t.name, poster: t.poster, videoId: play.videoId, offsetMs: offsetMs, durationMs: durationMs, point: point, now: now)
        let edits = VaultEdit.of(progress, now: now), before = saving, vault = vault
        var next = home.continueWatching.filter { $0.title.id != t.id }
        if !progress.done {
            var card = ContinueItem(progress.item(now: now))
            card.title = t
            next.insert(card, at: 0)
        }
        home.continueWatching = next
        if resting { home.keep(p.syncId) }
        if privateWatching {
            saving = Task {
                await before?.value
                let marked = progress.watched ? alreadyMarked(await vault.watchedMarks(p.syncId), id: t.id, season: progress.season, episode: progress.episode) : true
                if await !vault.keep(p.syncId, marked ? Array(edits.prefix(1)) : edits) { log.warning("the vault can't be written to") }
            }
            if marksInStremio, progress.watched {
                let what: StremioEdit.What = if let s = progress.season, let e = progress.episode { .episodes([.init(season: s, episode: e)], true, videos: play.meta?.videos ?? []) } else { .film(true) }
                tellStremio(StremioEdit(id: t.id, type: type, name: t.name, poster: t.poster, t: now, what: what), p)
            }
        } else {
            tellStremio(StremioEdit(id: t.id, type: type, name: t.name, poster: t.poster, t: now,
                                    what: .progress(videoId: play.videoId, offsetMs: offsetMs, durationMs: durationMs, videos: play.meta?.videos ?? [], point: point)), p, visit: play.visit)
            if resting {
                let told = saving
                saving = Task { await told?.value; _ = await vault.keep(p.syncId, Array(edits.prefix(1))) }
            }
        }
    }

    /// Kept until Stremio has it, over a closed app too.
    private func tellStremio(_ edit: StremioEdit, _ p: Profile, visit: StremioVisit? = nil) {
        guard let key = activeKey else { return }
        let who = holder(p), waiting = waiting, stremio = stremio, before = saving
        waiting.keep(who, edit)
        library = edit.over(library)
        saving = Task {
            await before?.value
            guard waiting.of(who).contains(edit) else { return }
            if waiting.of(who).contains(where: { $0.id == edit.id && $0 != edit }) { await waiting.send(who, key, stremio); return }
            do { _ = try await stremio.write(key, edit, visit: visit); waiting.settle(who, edit) } catch { log.warning("Stremio was not told, kept for later") }
        }
    }
}
