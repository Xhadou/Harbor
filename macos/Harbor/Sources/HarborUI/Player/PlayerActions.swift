import AppKit
import HarborKit
import HarborPlayer
import UniformTypeIdentifiers

/// What the bars, panels and keys ask of the player.
extension PlayerModel {
    func remember(_ key: String, _ value: JSON?) { app?.change(key, value) }

    func open(bar: PlayerTools.Bar) { tools.set { tools.closePanel(); tools.bar = bar } }

    // MARK: Tracks

    func pickAudio(_ t: Track) {
        if cast.holdsSound(trKey("video.cast.settings")) { return }
        player.select(.audio, number: t.number)
        noteChoice { $0.audio = langKey(t.lang) }
    }

    func pickSubtitle(_ t: Track?) {
        chosenByHand = true
        if t?.second == true { player.set("secondary-sid", "no") }
        player.select(.sub, number: t?.number)
        noteChoice { $0.text = t.map { langKey($0.lang) } ?? offKey }
    }

    func pickSecond(_ t: Track?) { player.set("secondary-sid", t.map { String($0.number) } ?? "no") }

    /// Next time this show starts in the same languages.
    private func noteChoice(_ change: (inout ShowTracks) -> Void) {
        guard let app, let id = app.active?.syncId, !request.title.isMovie else { return }
        TrackMemory(app.store).put(profile: id, show: request.title.id) { var t = $0; change(&t); return t }
    }

    func use(_ s: FoundSubtitle, byHand: Bool = true) {
        if byHand { chosenByHand = true }
        let film = request.id
        Task {
            let file = await subtitles.fetch(s)
            guard request.id == film else { return }
            guard let file else {
                if byHand { tools.tell(tr("Couldn't load that subtitle file. Try another."), for: 3) }
                return
            }
            if let t = state.subtitleTracks.first(where: { $0.externalFilename == file }) {
                player.select(.sub, number: t.number)
            } else {
                player.addSubtitle(file, select: true, title: s.release ?? s.from, lang: s.lang)
            }
            if byHand { noteChoice { $0.text = s.lang } }
        }
    }

    func chooseSubtitleFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sub"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard let window = Self.window else { return }
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.load(subtitle: url) }
        }
    }

    func load(subtitle url: URL) {
        chosenByHand = true
        Task {
            if await player.run(["sub-add", url.path, "select", url.deletingPathExtension().lastPathComponent]) == nil {
                tools.tell(tr("Imported and now playing"), for: 3)
            } else {
                tools.tell(tr("Couldn't load that subtitle file. Try another."), for: 3)
            }
        }
    }

    func moveSubtitles(by: Double) { moveSubtitles(to: state.subtitleDelay + by) }

    func moveSubtitles(to: Double) {
        player.set("sub-delay", String(format: "%.3f", min(max(to, -600), 600)))
        if tools.bar != .sync { tools.sayDelay() }
    }

    func moveAudio(to: Double) { player.set("audio-delay", String(format: "%.3f", min(max(to, -60), 60))) }

    var ownFonts: [(id: String, name: String)] {
        (app?.settings?["customFonts"]?.array ?? []).compactMap { f in
            guard let id = f["id"]?.string, let name = f["name"]?.string ?? f["family"]?.string else { return nil }
            return (id, name)
        }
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
            tools.tell(refused == nil ? tr("Screenshot saved to {path}", ["path": "Pictures/Harbor"]) : tr("Frame grab failed"))
        }
    }

    // MARK: Layout

    private static func layoutKey(_ app: AppModel) -> String { "player.layout.\(app.active?.syncId ?? "")" }

    static func keptLayout(_ app: AppModel) -> PlayerLayout {
        app.store.string(layoutKey(app)).flatMap { try? JSON(parsing: $0) }.flatMap { PlayerLayout(json: $0) } ?? .standard
    }

    func keepLayout() { if let app { Self.keep(layout, in: app) } }

    static func keep(_ layout: PlayerLayout, in app: AppModel) {
        if layout == .standard { app.store.remove(layoutKey(app)) } else { app.store.set(layout.json.serialized, for: layoutKey(app)) }
    }

    func editLayout() {
        tools.closePanel()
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

    /// What comes after this: the queue when the viewer lets it lead and it holds something, else
    /// the show's next episode.
    var upcoming: Upcoming? {
        if follows { return nil }
        if !kid, extras.queueLeads, let q = queued.first(where: { $0.id != request.videoId }) { return Upcoming(title: TitleRef(q), video: q.video, queued: q) }
        return app?.nextEpisode(after: request).map { Upcoming(title: request.title, video: $0) }
    }

    var hasNext: Bool { upcoming != nil }

    private var previousVideo: Video? {
        let ordered = videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        guard let i = ordered.firstIndex(where: { $0.id == request.videoId }), i > 0 else { return nil }
        return ordered[i - 1]
    }

    var hasPrevious: Bool { !follows && previousVideo != nil }

    func playPrevious() { if !follows, let v = previousVideo { play(episode: v) } }

    /// The next or last episode; of a channel, the one after or before it in its list.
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
        starting = video?.id ?? title.id
        save()
        let now = request
        Task {
            if var next = await app.find(title, video, meta: title.id == now.title.id ? now.meta : nil, like: now) {
                if let item { changeQueue { $0.remove(item.id) } }
                if title.id == now.title.id { next.roomId = now.roomId }
                app.noteSource(next)
                load(next)
            } else {
                tools.tell(tr("Could not find a source for the next episode."))
                if state.ended { close() }
            }
            starting = nil
        }
    }

    /// A source picked by hand for an episode.
    func play(_ s: ScoredStream, episode v: Video) {
        if v.id == request.videoId { swap(to: s); return }
        guard let app else { return }
        save()
        sleep.startedAnother()
        var next = PlaybackRequest(title: request.title, meta: request.meta, videoId: v.id, source: s.parsed, startMs: app.resumeMs(request.title, videoId: v.id))
        next.roomId = request.roomId
        app.noteSource(next)
        load(next)
    }

    var sourcesRequest: SourcesRequest { SourcesRequest(title: request.title, videoId: request.videoId, episode: request.episode, startMs: request.startMs, roomId: request.roomId) }

    /// The same film from somewhere else, at the place it is at.
    func swap(to s: ScoredStream) {
        guard s.parsed.stream.sourceKey != request.url else { return }
        let at = at > 5 ? atMs : request.startMs
        var next = PlaybackRequest(title: request.title, meta: request.meta, videoId: request.videoId, source: s.parsed, startMs: at)
        next.roomId = request.roomId
        app?.noteSource(next)
        tools.closePanel()
        load(next)
    }

    func enqueue(_ v: Video) {
        let t = request.title
        changeQueue { $0.add(.init(type: t.type, titleId: t.id, name: t.name, poster: t.poster, background: t.backdrop, genres: t.genres, video: v)) }
        tools.tell(tr("In your queue"), for: 2.5)
    }

    func changeQueue(_ change: (WatchQueue) -> Void) {
        guard let q = app?.queue else { return }
        change(q)
        queued = q.items
    }
}

extension TitleRef {
    init(_ q: WatchQueue.Item) { self.init(id: q.titleId, type: q.type, name: q.name, poster: q.poster, background: q.background, genres: q.genres) }
}

extension AppModel {
    /// The active profile's queue.
    var queue: WatchQueue? { active.map { WatchQueue(store: store, profile: $0.syncId) } }

    /// A video ready to play: from the release that plays now when its addon has it, else the best source.
    func find(_ title: TitleRef, _ video: Video?, meta: Meta?, like now: PlaybackRequest) async -> PlaybackRequest? {
        if let v = video, title.id.hasPrefix("vod:") { return extras.live?.films.episode(title.id, v.id) }
        let details: Meta? = if let meta { meta } else { try? await self.meta(title) }
        let id = video?.id ?? title.id
        if let saved = extras.downloads.saved(title: title.id, video: id) { return await extras.downloads.request(saved, meta: details) }
        var ranked = await sources(SourcesRequest(title: title, videoId: id, episode: video))
        // Peers were agreed to for what plays now, or not at all.
        if now.source.flatMap({ TorrentSource($0.stream) }) == nil { ranked.removeAll { !mayStart($0.parsed) } }
        let same = title.id == now.title.id
        let keeps = !same || flag("keepSourceNextEpisode") || flag("seasonSourceLock")
        let last = same ? LastSource(videoId: now.videoId, url: now.url, addon: now.addon, bingeGroup: now.bingeGroup) : lastSource(title)
        guard let pick = (keeps ? carryOn(ranked, last: last) : nil) ?? ranked.first else { return nil }
        return PlaybackRequest(title: title, meta: details, videoId: id, source: pick.parsed, startMs: resumeMs(title, videoId: id), others: ranked.filter { $0 != pick })
    }
}
