import HarborKit
import SwiftUI

// Places and marks on their way to where the profile keeps them. Each shows at once and is kept until it has
// arrived; what another device changed since is left alone (HarborKit/Watching).

/// Whose press it was, as things stood then. What it asks for goes to this profile's accounts, also where an answer it
/// waits for comes after somebody else came in.
struct Presser {
    let profile: Profile
    /// The Stremio login it uses, and who holds that.
    let key: String?, holder: String
    /// Its places are its own record, not the login's; and where its marks go.
    let apart: Bool, inStremio: Bool, inVault: Bool
    let places: KeptPlaces
    /// Nil: not read yet.
    let library: [LibItem]?
    let publicMeta: Bool, lists: ListsDesk.Kept?
    let browse: BrowseSession?, addons: [Addon], settings: JSON.Object?, cinemeta: Bool
}

extension AppModel {
    var presser: Presser? {
        active.map { p in
            Presser(profile: p, key: activeKey, holder: holder(p), apart: privateWatching, inStremio: marksInStremio, inVault: marksInVault, places: watching.places, library: libraryIsOurs ? library : nil,
                    publicMeta: extras.sites.publicMetaState.connected, lists: extras.lists.keptUp(), browse: browse, addons: addons, settings: settings, cinemeta: flag("cinemetaEnabled"))
        }
    }

    /// Only then does what is shown here change with it.
    func isOn(_ w: Presser) -> Bool { active?.syncId == w.profile.syncId }

    /// Marks go to the Stremio account the profile uses, unless it only borrows it.
    var marksInStremio: Bool { activeKey != nil && (!privateWatching || active.map { holder($0) == $0.syncId } == true) }
    /// And to its vault, but for the household's own login, whose marks are the account's alone (marksAreTheAccounts).
    var marksInVault: Bool { activeKey == nil || primaryLoginHolder(profiles) != active?.syncId }

    /// A place worth keeping: channels, playlist films, files of a debrid service and files nobody knows have their own.
    func keepsPlace(_ r: PlaybackRequest) -> Bool { !r.isChannel && !r.isPlaylistFilm && !r.isCloudFile && !LocalFile.isOwnId(r.title.id) }

    /// The library as it was just read for `p`, with what Stremio hasn't been told yet; nil: it couldn't be read.
    /// `asOf`: `libraryChanges` as it was asked for, where there may have been one since.
    func takeLibrary(_ read: [LibItem]?, _ p: Profile, asOf: Int? = nil) {
        guard active?.syncId == p.syncId else { return }
        let owner = Self.owner(p, activeKey)
        libraryUnread = read == nil && activeKey != nil
        guard let read else {
            if libraryOf != owner { library = activeKey == nil ? [] : watching.waiting.over([], of: holder(p)); libraryOf = owner }
            return
        }
        library = activeKey == nil ? read : watching.waiting.over(read, of: holder(p))
        libraryOf = owner
        libraryAsOf = asOf ?? libraryChanges
    }

    /// A library was changed where it is kept: a list asked for before doesn't have it, and is asked for again.
    func libraryChanged() { libraryChanges += 1; tellings += 1 }

    /// The films seen, and marks another app took off (stremio-watched-pull.ts).
    func readMarks(_ p: Profile) async {
        let marks = marksInVault ? await vault.watchedMarks(p.syncId) : WatchedMarks()
        guard active?.syncId == p.syncId, libraryIsOurs else { return }
        guard marksInStremio else { watchedFilms = marks.movies; return }
        let gone = marksInVault ? unmarkedElsewhere(library, marks: await vault.watchedTimes(p.syncId)) : []
        guard active?.syncId == p.syncId, libraryIsOurs else { return }
        let films = filmsWatched(library, marks: marks, unmarked: gone)
        if films != watchedFilms { watchedFilms = films }
        // Said at the time Stremio says it, so a newer mark from anywhere stays.
        if !gone.isEmpty {
            _ = await vault.keep(p.syncId, gone.map { id in .marks(id: id, episodes: [], on: false, t: library.first { $0.id == id }?.mtimeMs ?? nowMs()) })
        }
    }

    // MARK: Places

    /// One save of a playback, now or, after a crash, of the last one.
    func keepPlace(_ n: PlaceNow, title: TitleRef? = nil, videos: [Video]?, resting: Bool) {
        guard let p = active else { return }
        let point = point(n.id), film = n.type == "movie"
        let progress = OwnProgress.make(id: n.id, type: n.type, name: n.name, poster: n.poster, videoId: n.videoId, offsetMs: n.offsetMs, durationMs: n.durationMs, point: point, now: n.t)
        watching.saved(n, finished: positionFinished(timeOffset: n.offsetMs, duration: n.durationMs, point: point), resting: resting)
        if progress.watched, film, !watchedFilms.contains(n.id) { watchedFilms.insert(n.id); browse?.markedWatched(n.id, true) }
        let edits = VaultEdit.of(progress, now: n.t), before = saving, vault = vault, watching = watching
        if privateWatching {
            // Shown here at once; the vault write follows.
            let ids = names(n.id)
            var cw = home.continueWatching.filter { !ids.contains($0.title.id) || $0.title.isMovie != film }
            if !progress.done {
                var item = ContinueItem(progress.item(now: n.t))
                if let title { item.title = title }
                cw.insert(item, at: 0)
            }
            home.continueWatching = cw
            home.keep(p.syncId)
            saving = Task {
                await before?.value
                // Its mark is written once, not with every save of the credits.
                let marked = progress.watched ? alreadyMarked(await vault.watchedMarks(p.syncId), id: n.id, season: progress.season, episode: progress.episode) : true
                if await !vault.keep(p.syncId, marked ? Array(edits.prefix(1)) : edits) { log.warning("the vault can't be written to") }
                await watching.settled()
            }
            if marksInStremio, progress.watched { tellStremio(StremioEdit(id: n.id, type: n.type, name: n.name, poster: n.poster, t: n.t, what: mark(progress, videos))) }
        } else {
            tellStremio(StremioEdit(id: n.id, type: n.type, name: n.name, poster: n.poster, t: n.t,
                                    what: .progress(videoId: n.videoId, offsetMs: n.offsetMs, durationMs: n.durationMs, videos: videos ?? [], point: point)), visit: watching.visit(for: n.videoId))
            // Each episode's place travels with the account; Stremio has one for the whole show.
            if resting {
                let told = saving
                saving = Task { await told?.value; _ = await vault.keep(p.syncId, Array(edits.prefix(1))); await watching.settled() }
            }
        }
    }

    private func mark(_ p: OwnProgress, _ videos: [Video]?) -> StremioEdit.What {
        guard let s = p.season, let e = p.episode else { return .film(true) }
        return .episodes([.init(season: s, episode: e)], true, videos: videos ?? [])
    }

    /// The change shows in the library here at once, and waits until Stremio has it.
    @discardableResult
    func tellStremio(_ edit: StremioEdit, visit: StremioVisit? = nil, by w: Presser? = nil) -> Task<Bool, Never>? {
        guard let w = w ?? presser, let key = w.key else { return nil }
        let p = w.profile, who = w.holder, waiting = watching.waiting, stremio = stremio, before = saving
        waiting.keep(who, edit)
        tellings += 1
        if isOn(w), activeKey == key { library = edit.over(library) }
        let task = Task { () -> Bool in
            await before?.value
            var there = false
            if waiting.of(who).contains(where: { $0.id == edit.id && $0 != edit }) {
                // Something of the same title is still to be told, which comes first.
                there = await waiting.send(who, key, stremio) && !waiting.of(who).contains(edit)
            } else if waiting.of(who).contains(edit) {
                do {
                    let wrote = try await stremio.write(key, edit, visit: visit)
                    waiting.settle(who, edit)
                    there = true
                    // Another device is further on: its place is the one to show.
                    if !wrote, visit != nil, let read = try? await stremio.library(key), activeKey == key, active?.syncId == p.syncId, libraryIsOurs { library = waiting.over(read, of: who) }
                } catch { log.warning("Stremio was not told, kept for later") }
            } else { there = true }
            await watching.settled()
            return there
        }
        saving = Task { _ = await task.value }
        return task
    }

    /// Where this very film or episode was left, when it is not finished.
    func leftMs(_ title: TitleRef, videoId: String, imdb: String? = nil) -> Int? {
        let ids = names(title.id) + (imdb.map { [$0] } ?? [])
        if let p = watching.left(ids, title.isMovie ? nil : seasonEpisode(title.id, videoId)), p.ms > 5_000, !positionFinished(timeOffset: p.ms, duration: p.duration, point: point(title.id)) { return p.ms }
        // Left there on a tracker.
        guard let item = trackerPlace(ids, title, videoId: videoId), item.offsetMs > 5_000,
              !positionFinished(timeOffset: item.offsetMs, duration: item.durationMs, point: point(title.id)) else { return nil }
        return item.offsetMs
    }

    private func trackerPlace(_ ids: [String], _ title: TitleRef, videoId: String) -> ContinueItem? {
        home.continueWatching.first { ids.contains($0.title.id) && $0.title.isMovie == title.isMovie && $0.videoId == videoId && $0.from != nil }
    }

    /// Trakt and Simkl know a place only as a part of the video, and `ms` is that part of a length that was guessed
    /// (`TrackerPlaces`): the part itself, so that playback begins there. Nil where the time is known.
    func guessedShare(_ r: PlaybackRequest, at ms: Int) -> Double? {
        guard let item = trackerPlace(names(r.title.id) + (r.meta?.imdbId.map { [$0] } ?? []), r.title, videoId: r.videoId), item.from.flatMap(Tracker.init) != nil,
              item.offsetMs == ms, item.durationMs > 0 else { return nil }
        return item.progress
    }

    // MARK: Marks

    /// Ticks or unticks a film, or one episode; a tick also goes to the profile's trackers.
    func setWatched(_ meta: Meta, video: Video?, on: Bool, by w: Presser? = nil) async -> Bool {
        await setWatched(meta, episodes: video.map { [seasonEpisode(meta.id, $0.id) ?? SeasonEpisode(season: $0.season, episode: $0.episode)] } ?? [], on: on, film: video == nil, by: w)
    }

    /// Every episode of a show that is out, or takes those marks back.
    func setShowWatched(_ meta: Meta, on: Bool, by w: Presser? = nil) async -> Bool { await setWatched(meta, episodes: releasedEpisodes(meta.videos, now: nowMs()), on: on, by: w) }

    /// `by`: whoever pressed, where something was asked of the network before this.
    func setWatched(_ meta: Meta, episodes: [SeasonEpisode], on: Bool, film: Bool = false, by w: Presser? = nil) async -> Bool {
        guard film || !episodes.isEmpty, let w = w ?? presser, await keepMarks(meta, episodes, on, w) else { return false }
        if isOn(w) { extras.social.watchedChanged() }
        extras.sites.ticked(meta, episodes, on, w)
        if on {
            tellTrackers(meta, episodes, w.profile)
            extras.lists.tell(meta, episodes, w)
        }
        return true
    }

    /// The marks where the profile keeps them. A film marked watched, and an episode no longer watched, forget their place
    /// (media-context-actions.ts, episode-watched-menu.tsx).
    private func keepMarks(_ meta: Meta, _ episodes: [SeasonEpisode], _ on: Bool, _ w: Presser) async -> Bool {
        guard w.inStremio || w.inVault else { return false }
        let p = w.profile, t = nowMs(), film = episodes.isEmpty, ids = [meta.id] + (meta.imdbId.flatMap { $0 == meta.id ? nil : [$0] } ?? [])
        var edits: [VaultEdit] = []
        if w.inVault {
            edits.append(.marks(id: meta.id, episodes: episodes, on: on, t: t))
            // The mark may be under the title's other id.
            if !on {
                let marks = await vault.watchedMarks(p.syncId)
                for id in ids.dropFirst() {
                    let there = episodes.filter { marks.episodes.contains("\(id)|\($0.season)|\($0.episode)") }
                    if film ? marks.movies.contains(id) : !there.isEmpty { edits.append(.marks(id: id, episodes: there, on: false, t: t)) }
                }
            }
        }
        if film == on {
            for at in film ? [nil] : episodes.map(Optional.some) where w.places.place(idForms(ids), at) != nil {
                edits.append(.forgotten(ids: ids, at: at, t: t))
                watching.forget(ids, at, t: t, of: p.syncId)
            }
        }
        extras.lists.ticked(ids, episodes, on, w)
        let kept = await vault.keep(p.syncId, edits)
        if !kept, !w.inStremio { return false }
        if w.inStremio { tellStremio(StremioEdit(id: meta.id, type: film ? "movie" : "series", name: meta.name, poster: meta.poster, t: t, what: film ? .film(on) : .episodes(episodes, on, videos: meta.videos)), by: w) }
        if film, isOn(w) {
            if on { watchedFilms.insert(meta.id) } else { watchedFilms.subtract(idForms(ids)) }
            browse?.markedWatched(meta.id, on)
            if on, home.continueWatching.contains(where: { ids.contains($0.title.id) }) {
                withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home.continueWatching.removeAll { ids.contains($0.title.id) } }
                home.keep(p.syncId)
            }
        }
        await watching.settled()
        return true
    }

    /// Their histories take what was ticked by hand; a tick taken back leaves them alone.
    private func tellTrackers(_ meta: Meta, _ episodes: [SeasonEpisode], _ p: Profile) {
        let targets: [ScrobbleTarget]
        if episodes.isEmpty { targets = [ScrobbleTarget.of(type: meta.type, id: meta.id, videoId: meta.id, imdb: meta.imdbId)].compactMap { $0 } } else {
            targets = episodes.compactMap { e in
                let v = meta.videos.first { seasonEpisode(meta.id, $0.id) == e || $0.season == e.season && $0.episode == e.episode }
                return ScrobbleTarget.of(type: "series", id: AnimeEntry(meta.id) == nil ? meta.imdbId ?? meta.id : meta.id, videoId: v?.id ?? "\(meta.id):\(e.season):\(e.episode)", imdb: meta.imdbId, aired: v?.aired)
            }
        }
        guard !targets.isEmpty else { return }
        let elsewhere = extras.lists.elsewhere
        Task {
            await trackers.addWatched(p.syncId, targets)
            await elsewhere.changed(p.syncId)
        }
    }

    // MARK: Out of the history

    /// Takes a title out of the profile's history, with every place in it: from Stremio where the history is kept there,
    /// from the account, from this device and from Continue Watching. False where it couldn't be.
    func forgetHistory(_ t: TitleRef, ids: [String] = []) async -> Bool {
        guard let p = active, let b = browse else { return false }
        let vault = vault, own = [t.id] + names(t.id) + ids
        let done = await forgetHistory(t, idForms(own), of: p, inStremio: hasStremioLogin ? { (try? await b.ownLibrary(changing: true).clearHistory($0)) == true } : nil) { await vault.keep(p.syncId, $0) }
        if done { libraryChanged() }
        return done
    }

    /// `inStremio` clears one item there; nil for a profile whose history is its own record.
    func forgetHistory(_ title: TitleRef, _ ids: [String], of p: Profile, inStremio: ((String) async -> Bool)?, keep: ([VaultEdit]) async -> Bool) async -> Bool {
        // As they are now: somebody else may be on by the time it is through.
        let library = library, atTrackers = home.continueWatching.filter { ids.contains($0.title.id) && $0.title.isMovie == title.isMovie }.compactMap(forgetting)
        // A save still under way would put the place back.
        await progressSaved()
        if let inStremio {
            guard await inStremio(title.id) else { return false }
            // It may be there under its other number too.
            for i in library where i.id != title.id && ids.contains(i.id) && (i.type == "movie") == title.isMovie && i.state != nil { guard await inStremio(i.id) else { return false } }
        }
        let t = nowMs()
        // Episodes' places are on the account whichever way the history is kept.
        guard await keep([.cleared(ids: ids, t: t)]) || inStremio != nil else { return false }
        atTrackers.forEach { $0() }
        watching.forget(ids, nil, whole: true, t: t, of: p.syncId)
        guard active?.syncId == p.syncId else { return true }
        if inStremio != nil {
            self.library = self.library.map { i in
                guard ids.contains(i.id), (i.type == "movie") == title.isMovie, let s = i.state else { return i }
                var i = i
                i.state = LibState(duration: s.duration)
                i.mtime = isoOf(t)
                return i
            }
            let seen = watchedFilms
            await readMarks(p)
            for id in seen.subtracting(watchedFilms) { browse?.markedWatched(id, false) }
        }
        let gone = home.continueWatching.filter { ids.contains($0.title.id) && $0.title.isMovie == title.isMovie }
        if !gone.isEmpty {
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home.continueWatching.removeAll { gone.contains($0) } }
            home.keep(p.syncId)
        }
        await watching.settled()
        return true
    }

    // MARK: Off Continue Watching

    /// Takes titles off Continue Watching (cw-dismiss.ts, the TV's dropFromContinue): a profile that keeps its places to
    /// itself notes it there, as every one does for what never reaches the cloud; Stremio's item forgets its place and
    /// keeps its history. `dropped`: the show is given up. Nil when it couldn't be kept, false while Stremio is still to be told.
    func forgetPlace(_ ids: [String], videoId: String? = nil, dropped: Bool = false, by w: Presser? = nil) async -> Bool? {
        guard let w = w ?? presser else { return nil }
        let p = w.profile, t = nowMs(), apart = w.apart, own = apart ? ids : ids.filter { !$0.hasPrefix("tt") && !$0.hasPrefix("tmdb:") }
        await progressSaved()
        if !own.isEmpty, await !vault.keep(p.syncId, [dropped ? .dropped(ids: own, t: t) : .dismissed(ids: own, videoId: videoId, t: t)]), apart { return nil }
        let theirs = ids.filter { !own.contains($0) }
        if dropped { watching.forget(ids, nil, whole: true, t: t, of: p.syncId) } else if let id = theirs.first {
            // What Stremio showed starts over next time (cw-dismiss.ts); a profile's own places stay.
            let film = videoId == nil || videoId == id, at = film ? nil : videoId.flatMap { seasonEpisode(id, $0) }
            if film || at != nil { _ = await vault.keep(p.syncId, [.forgotten(ids: theirs, at: at, t: t)]) }
            watching.forget(theirs, at, whole: !film && at == nil, t: t, of: p.syncId)
        }
        await watching.settled()
        guard !apart, let key = w.key else { return true }
        var there = isOn(w) && libraryIsOurs ? library : w.library
        // Pressed on a Home whose library was still on its way.
        if there == nil { there = try? await stremio.library(key) }
        var told: [Task<Bool, Never>] = []
        for i in there ?? [] where ids.contains(i.id) && (i.state?.timeOffset ?? 0) > 0 {
            if let task = tellStremio(StremioEdit(id: i.id, type: i.type, name: i.name, poster: i.poster, t: t, what: .cleared), by: w) { told.append(task) }
        }
        var all = true
        for t in told where await !t.value { all = false }
        return all
    }
}
