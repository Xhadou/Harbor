import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// What the bars, panels and keys ask of the player.
extension PlayerModel {
    func remember(_ key: String, _ value: JSON?) { app?.change(key, value) }

    func open(bar: PlayerTools.Bar) { tools.set { tools.closePanel(); tools.bar = bar } }

    // MARK: Tracks

    func pickAudio(_ t: Track) {
        if cast.holdsSound(trKey("video.cast.settings")) { return }
        player.select(.audio, number: t.number)
        tracks.picked(sound: t)
        let l = langKey(TrackChoice.lang(t.facts))
        if l != "und" { noteChoice { $0.audio = l } }
    }

    /// Next time this title starts the same way.
    func noteChoice(_ change: (inout ShowTracks) -> Void) {
        guard let app, let id = app.active?.syncId, !request.isLive else { return }
        TrackMemory(app.store).put(profile: id, show: request.title.id) { var t = $0; change(&t); return t }
    }

    func moveAudio(to: Double) {
        let to = min(max(to, -60), 60)
        player.set("audio-delay", String(format: "%.3f", to))
        tracks.moved(sound: to)
    }

    // MARK: Picture

    func toggleHDR() {
        remember("playerHdrToSdr", .bool(!extras.hdrToSdr))
        for (k, v) in extras.toneMapping { player.set(k, v) }
        showColors(again: true)
        tools.say("sun.max.fill", tr("HDR tone-mapping"), extras.hdrToSdr ? tr("On") : tr("Off"))
    }

    /// An HDR film goes to the display as HDR where that is asked for and the display can; else it
    /// is mapped down. `again` when mpv was just given the ordinary targets.
    func showColors(again: Bool = false) {
        guard let gamma = state.gamma else { return }
        let screen = player.videoScreen ?? NSScreen.main
        let headroom = screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1
        let wanted: HDRSpace? = state.isHDR && headroom > 1 && extras.showsHDR && !picture.shaders.mapsHDR
            ? (state.primaries == "bt.2020" ? .bt2020 : .displayP3) : nil
        guard wanted != player.hdr || (again && wanted != nil) else { return }
        // macOS shows 100 nits as white. How far past it the display goes right now follows its
        // brightness, and is only known once something bright is on it.
        if wanted != player.hdr { peak = Int(headroom * 100) }
        log.info("\(gamma, privacy: .public) film shown as \(wanted == nil ? "SDR" : "HDR", privacy: .public)")
        player.showHDR(wanted, peak: peak)
        settlePeak()
        if wanted == nil { for (k, v) in extras.toneMapping { player.set(k, v) } }
    }

    /// Brings the film's brightest parts down to what the display reaches at its brightness of now.
    func settlePeak() {
        settling?.cancel()
        guard player.hdr != nil else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled, player.hdr != nil, let screen = player.videoScreen else { return }
            let now = Int((screen.maximumExtendedDynamicRangeColorComponentValue * 10).rounded()) * 10
            guard now != peak, now >= 100 else { return }
            peak = now
            player.set("target-peak", String(now))
            log.info("the display reaches \(now) nits")
        }
    }

    func screenshot() {
        let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appending(path: "Harbor", directoryHint: .isDirectory)
        let n = request.numbers
        let name = captureName(title: request.title.name, season: n?.season, episode: n?.episode, at: state.position)
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let refused = await player.run(["screenshot-to-file", folder.appending(path: name).path, "video"])
            tools.tell(refused == nil ? tr("Screenshot saved to {path}", ["path": "Pictures/Harbor"]) : tr("Frame grab failed"), file: refused == nil ? folder.appending(path: name) : nil)
        }
    }

    // MARK: Layout

    /// Into the layout that is on.
    @discardableResult func keepLayout() -> Bool {
        guard let app, app.playerLayout != layout else { return true }
        guard let why = app.changeLayouts({ l throws(LayoutProfiles.Fault) in try l.keep(layout, first: tr("My layout")) }) else { return true }
        tools.tell(why, for: 5)
        return false
    }

    var layoutUnsaved: Bool { app.map { $0.playerLayout != layout } ?? false }

    /// What was moved since the last save goes back.
    func discardLayout() {
        guard let app else { return }
        withAnimation(Motion.quick) {
            layout = app.playerLayout
            tools.askUnsaved = false
        }
    }

    /// How a button is being looked at in the editor.
    func pose(_ c: PlayerLayout.Control) -> String? { tools.editing ? tools.poses[c] : nil }

    func editLayout() {
        tools.closePanel()
        tools.editedControl = nil
        tools.editedPanel = nil
        tools.scene = request.isLive ? .live : party?.joined == true ? .together : .film
        tools.poses = [:]
        tools.askUnsaved = false
        tools.unsaved = { [weak self] in self?.layoutUnsaved ?? false }
        tools.endEditing = { [weak self] in self?.tools.set { self?.tools.editing = false } }
        tools.set { tools.editing = true; tools.episodes = false }
        activity()
    }

    /// Keys that do nothing here are not listed.
    var missingActions: Set<PlayerAction> {
        var out: Set<PlayerAction> = extras.lockButton ? [] : [.lock]
        if kid { out.formUnion([.editLayout, .episodes, .console]) }
        if live == nil { out.formUnion([.previousChannel, .guide, .record]) }
        return out
    }

    // MARK: Episodes and the queue

    struct Upcoming { var title: TitleRef; var video: Video?; var queued: WatchQueue.Item? }

    var videos: [Video] { request.title.isMovie ? [] : request.meta?.videos ?? [] }
    /// Seasons in order, specials last.
    var seasons: [Int] { Set(videos.map(\.season)).sorted { ($0 == 0 ? .max : $0) < ($1 == 0 ? .max : $1) } }
    var hasShow: Bool { videos.count > 1 }
    var hasEpisodes: Bool { !kid && !follows && !request.isLive && (hasShow || !queued.isEmpty) }

    var showsEpisodeTab: Bool {
        hasEpisodes && controlsShown && tools.clear && !tools.locked && !tools.drawing && !layout[.episodes].hidden && !awaitingFrame && failure == nil && !inLobby
            && upNextLeftMs == nil && !cast.onScreen && !pip.on
    }

    var lineup: QueueDesk? { app?.extras.lineup }
    /// What was lined up by hand, for the list.
    var queued: [WatchQueue.Item] { lineup?.state.items ?? [] }
    /// It was started from the queue and is still in it, and the viewer lets that lead (queue-session.ts).
    private var inQueue: String? { extras.queueLeads ? request.queueId.flatMap { lineup?.has($0) == true ? $0 : nil } : nil }

    /// What comes after this: the queue's next when it plays from there, else the show's next episode.
    var upcoming: Upcoming? {
        if follows { return nil }
        if let id = inQueue { return lineup?.state.after(id).map { Upcoming(title: TitleRef($0), video: $0.video, queued: $0) } }
        return app?.nextEpisode(after: request).map { Upcoming(title: request.title, video: $0) }
    }

    var hasNext: Bool { upcoming != nil }

    private var previousVideo: Video? {
        let ordered = videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        guard let i = ordered.firstIndex(where: { $0.id == request.videoId }), i > 0 else { return nil }
        return ordered[i - 1]
    }

    private var previousQueued: WatchQueue.Item? { lineup?.state.before(inQueue) }
    var hasPrevious: Bool { !follows && (inQueue != nil ? previousQueued != nil : previousVideo != nil) }

    func playPrevious() {
        guard !follows else { return }
        if inQueue != nil { if let q = previousQueued { play(queued: q) } } else if let v = previousVideo { play(episode: v) }
    }

    /// Seen to its end, it goes from the queue to what was finished (use-queue-advance.ts).
    func finishQueued() {
        guard let id = request.queueId, cameUp, let dur = state.durationMs, dur > 150_000 else { return }
        guard state.ended && !cast.active || positionFinished(timeOffset: atMs, duration: dur, point: app?.point(request.title.id)) else { return }
        lineup?.change { $0.finish(id, now: nowMs()) }
    }

    /// The next or last episode; of a channel, the one after or before it in its list.
    /// What the button for the next one says: from the queue a film can follow too.
    var nextWord: String {
        if live != nil { return tr("Channel down") }
        return hasNext && upcoming?.video == nil ? tr("Next") : tr("Next episode")
    }
    func canStep(_ by: Int) -> Bool { live?.canStep ?? (by > 0 ? hasNext : hasPrevious) }
    func step(_ by: Int) {
        if let live { live.step(by) } else if by < 0 { playPrevious() } else if hasNext { playNext() }
    }

    func play(episode v: Video) {
        if v.id == request.videoId { go(to: 0); run(); return }
        sleep.startedAnother()
        start(request.title, v, queued: nil)
    }

    func play(queued item: WatchQueue.Item) {
        sleep.startedAnother()
        start(TitleRef(item), item.video, queued: item)
    }

    /// Finds the same release of another video, else its best source, and goes on with that.
    func start(_ title: TitleRef, _ video: Video?, queued item: WatchQueue.Item?) {
        guard starting == nil, let app else { return }
        connecting.cancel()
        starting = video?.id ?? title.id; startingVideo = video
        save()
        let now = request
        startWork = Task {
            let found = await app.find(title, video, meta: title.id == now.title.id ? now.meta : nil, like: now)
            guard !Task.isCancelled else { return }
            if var next = found {
                finishQueued()
                next.queueId = item?.id
                if title.id == now.title.id { next.roomId = now.roomId }
                app.noteSource(next)
                load(next)
            } else {
                tools.tell(tr("Could not find a source for the next episode."))
                if state.ended { close() }
            }
            starting = nil; startingVideo = nil
        }
    }

    /// A source picked by hand for an episode.
    func play(_ s: ScoredStream, episode v: Video, of title: TitleRef? = nil, meta: Meta? = nil, key: String? = nil) {
        if v.id == request.videoId { swap(to: s, key: key); return }
        guard let app else { return }
        let title = title ?? request.title, same = title.id == request.title.id
        var next = PlaybackRequest(title: title, meta: same ? request.meta : meta, videoId: v.id, source: s.parsed, startMs: app.resumeMs(title, videoId: v.id))
        if same { next.roomId = request.roomId }
        cancelStart()
        connect(next, key: key, video: v) { [weak self] in
            guard let self else { return }
            save()
            sleep.startedAnother()
            app.noteSource(next)
            load(next)
        }
    }

    var sourcesRequest: SourcesRequest { SourcesRequest(title: request.title, videoId: request.videoId, episode: request.episode, startMs: request.startMs, roomId: request.roomId) }

    /// The same film from somewhere else, at the place it is at.
    func swap(to s: ScoredStream, key: String? = nil) {
        guard s.parsed.stream.sourceKey != request.url else { return }
        var next = PlaybackRequest(title: request.title, meta: request.meta, videoId: request.videoId, source: s.parsed, startMs: request.startMs)
        next.roomId = request.roomId
        next.queueId = request.queueId
        connect(next, key: key, video: request.episode) { [weak self] in
            guard let self else { return }
            if at > 5 { next.startMs = atMs }
            app?.noteSource(next)
            tools.closePanel()
            load(next)
        }
    }

    func enqueue(_ v: Video, of title: TitleRef? = nil) {
        let t = title ?? request.title
        changeQueue { $0.add(.init(type: t.type, titleId: t.id, name: t.name, poster: t.poster, background: t.backdrop, genres: t.genres, video: v)) }
        tools.tell(tr("In your queue"), for: 2.5)
    }

    func changeQueue(_ change: (WatchQueue) -> Void) {
        lineup?.change(change)
    }
}

extension TitleRef {
    init(_ q: WatchQueue.Item) { self.init(id: q.titleId, type: q.type, name: q.name, poster: q.poster, background: q.background, genres: q.genres) }
}

extension AppModel {
    /// A video ready to play: from the release that plays now when its addon has it, else the best source.
    func find(_ title: TitleRef, _ video: Video?, meta: Meta?, like now: PlaybackRequest) async -> PlaybackRequest? {
        if let v = video, title.id.hasPrefix("vod:") { return extras.live?.films.episode(title.id, v.id) }
        let details: Meta? = if let meta { meta } else { try? await self.meta(title) }
        let id = video?.id ?? title.id
        if title.id == now.title.id, let video, let home = await nextAtHome(after: now, video) { return home }
        if let saved = extras.downloads.saved(title: title.id, video: id) { return await extras.downloads.request(saved, meta: details) }
        let asked = SourcesRequest(title: title, videoId: id, episode: video), same = title.id == now.title.id
        // Another title from the queue: at home when the profile plays there, or when this one does.
        if !same, let home = await atHome(asked, any: now.file != nil || now.home != nil, meta: details) { return home }
        // Peers were agreed to for what plays now, or not at all.
        let agreed = now.source.map { !mayStart($0) } ?? false
        let ranked = await automatic(asked).filter { agreed || mayStart($0.parsed) }
        guard let pick = ranked.first else { return await atHome(asked, any: true, meta: details) }
        return PlaybackRequest(title: title, meta: details, videoId: id, source: pick.parsed, startMs: resumeMs(title, videoId: id), others: Array(ranked.dropFirst()))
    }
}
