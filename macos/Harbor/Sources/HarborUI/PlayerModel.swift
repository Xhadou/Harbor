import AppKit
import HarborEngine
import HarborKit
import HarborPlayer
import Observation

/// One playback on screen: the mpv player and the rules around it, ticked four times a second
/// (Player.kt and the React player's hooks): skips from HarborKit, the Up Next card, resume,
/// tracks by the profile's languages, and saves on pause, close and every minute.
@MainActor
@Observable
final class PlayerModel {
    let player: Player
    private(set) var request: PlaybackRequest
    @ObservationIgnored private(set) weak var app: AppModel?

    let tools = PlayerTools()
    let picture: PictureModel
    let subtitles: SubtitleFinder
    let sourceList: SourceList
    let seekPictures = SeekPictures()
    let console = ConsoleLog()
    @ObservationIgnored private var nowPlaying: NowPlaying?
    @ObservationIgnored private let keys = KeyWatch()
    @ObservationIgnored private(set) lazy var pip = PictureInPicture(model: self)
    @ObservationIgnored private(set) lazy var cast = CastSession(model: self)
    /// Where the bar is being dragged to.
    var scrubbing: Double?
    var layout: PlayerLayout { didSet { keepLayout() } }
    var sleep = SleepTimer.off
    /// The episode or queued title that is being started, by its id.
    var starting: String?
    /// What was lined up by hand, for the list; kept by `changeQueue`.
    var queued: [WatchQueue.Item] = []

    var controlsShown = true { didSet { if controlsShown != oldValue { placeSubtitles() } } }
    private(set) var segments: [SkipSegment] = []
    private(set) var activeSkip: SkipSegment?
    private(set) var undo: SkipUndo?
    private(set) var plan: UpNextPlan?
    private(set) var upNextLeftMs: Int?
    private(set) var upNextDismissed = false
    /// The film stays as it is until what comes next has a source.
    var startingNext: Bool { starting != nil }
    var notice: String?

    @ObservationIgnored private var skipped = SkippedSegments()
    @ObservationIgnored private var undoUntil = Date.distantPast
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var lastSave = Date()
    @ObservationIgnored private var wasPaused = false
    @ObservationIgnored private var tracksApplied = false
    @ObservationIgnored private var skipLookup: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var holdSpeed: (base: Double, task: Task<Void, Never>?)?
    @ObservationIgnored private var closed = false
    /// The watch party this film is watched in.
    var room: RoomPlayback?
    @ObservationIgnored var roomClient: RoomClient?
    /// What the viewer, or the room, set. mpv's own may be a little off it while a gap closes.
    var speed = 1.0
    @ObservationIgnored var nudge = 1.0
    @ObservationIgnored private static let skipCache = SkipCache()

    var state: PlayerState { player.state }
    var seekBack: Double { app?.seekBackSec ?? 10 }
    var seekForward: Double { app?.seekForwardSec ?? 10 }
    var seekShort: Double { app?.seekShortSec ?? 3 }
    var kid: Bool { app?.active?.kid == true }
    var hotkeys: Hotkeys { Hotkeys(settings: app?.settings) }
    var extras: PlayerExtras { PlayerExtras(settings: app?.settings) }
    var appModel: AppModel? { app }

    init(request: PlaybackRequest, app: AppModel) {
        var start = MpvTuning(settings: app.settings).atStart
        start.append(("volume-max", String(Int(PlayerExtras(settings: app.settings).volumeMax))))
        if let fonts = Bundle.main.resourceURL?.appending(path: "Fonts").path { start.append(("sub-fonts-dir", fonts)) }
        player = Player(PlayerConfiguration(extra: start))
        self.request = request
        self.app = app
        picture = PictureModel(player: player, app: app)
        subtitles = SubtitleFinder(app: app)
        sourceList = SourceList(app: app)
        layout = Self.keptLayout(app)
        queued = app.queue?.items ?? []
    }

    func start() {
        app?.leavePlayer = { [weak self] in self?.close() }
        look = SubtitleLook(settings: app?.settings)
        for (name, value) in look.properties { player.set(name, value) }
        player.state.heard = { [console] level, from, text in console.add(level, from, text) }
        seekPictures.model = self
        party?.player = self
        keys.start { [weak self] in self?.key($0) ?? false }
        nowPlaying = NowPlaying(model: self)
        nowPlaying?.start()
        load(request)
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    func load(_ req: PlaybackRequest) {
        let another = req.videoId != request.videoId
        if another {
            for delay in ["sub-delay", "audio-delay"] { player.set(delay, "0") }
            player.set("ab-loop-a", "no")
            player.set("ab-loop-b", "no")
        }
        cast.anotherFilm()
        request = req
        seatInRoom()
        room?.look()
        picturesAsked = false
        folderAsked = false
        seekPictures.close()
        picture.begin(anime: isAnime(id: req.title.id, genres: req.title.genres))
        subtitles.begin(req, langs: textLanguages) { [weak self] in self?.pickOnline() }
        segments = []
        skipped = SkippedSegments()
        activeSkip = nil
        plan = nil
        upNextLeftMs = nil
        upNextDismissed = false
        tracksApplied = false
        chosenByHand = false
        sleptAtEnd = false
        skipLookup?.cancel()
        skipLookup = nil
        mended = false
        askedAt = Date()
        open(attempt: .first, startMs: req.startMs)
        if let own = app?.defaultSpeed, own != 1 { speed = own; applySpeed() }
        lastSave = Date()
        log.info("playing \(req.videoId, privacy: .public) from \(req.startMs ?? 0)")
    }

    // MARK: Opening the source

    /// What mpv was given last; nil while that is still being found out.
    private(set) var opened: OpenedSource?
    private(set) var failure: SourceError?
    /// How the torrent is doing, while one plays.
    private(set) var swarm: Swarm?
    /// mpv's count of files when this one was asked for: until it goes up, what mpv says is about
    /// the file before.
    private var filesBefore = 0
    @ObservationIgnored private var attempt = SourceAttempt.first
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var watchingSwarm: Task<Void, Never>?
    /// A broken connection has been picked up again once.
    @ObservationIgnored private var mended = false
    @ObservationIgnored private var askedAt = Date()

    /// This file is the one mpv talks about.
    var current: Bool { opened != nil && state.files > filesBefore }
    /// Nothing of this file has been seen yet.
    var awaitingFrame: Bool { !(current && state.started) }

    private func open(attempt: SourceAttempt, startMs: Int?) {
        self.attempt = attempt
        failure = nil
        opening?.cancel()
        let before = opened
        opened = nil
        filesBefore = state.files
        guard let opener = app?.extras.opener else { return }
        if let now = opener.immediate(request, attempt: attempt) {
            hand(now, startMs: startMs)
            if let before { opener.release(before) }
            return
        }
        if request.source.flatMap({ TorrentSource($0.stream) }) != nil {
            swarm = Swarm()
            // Its files are not even known until a peer says them.
            watchingSwarm?.cancel()
            watchingSwarm = Task { [weak self] in
                try? await Task.sleep(for: .seconds(75))
                guard !Task.isCancelled, let self, self.opened == nil else { return }
                self.swarm?.phase = .none
            }
        }
        // The film before must not play on under the loader.
        player.stop()
        let request = request
        opening = Task { [weak self] in
            do {
                let source = try await opener.open(request, attempt: attempt)
                guard let self, !Task.isCancelled else { opener.release(source); return }
                self.hand(source, startMs: startMs)
            } catch is CancellationError {
            } catch {
                guard let self, !Task.isCancelled else { return }
                log.warning("source not opened: \(error.localizedDescription, privacy: .public)")
                // Nobody had it: the loader says so, with a way to try again.
                if self.swarm != nil, error as? OpenFailure == nil { self.swarm?.phase = .none; return }
                self.failed(status: nil)
            }
            if let before { opener.release(before) }
        }
    }

    private func hand(_ source: OpenedSource, startMs: Int?) {
        opened = source
        for (k, v) in StreamSetup.options(source.opening) { player.set(k, v) }
        for (k, v) in extras.toneMapping { player.set(k, v) }
        player.set("audio-device", extras.audioDevice.isEmpty ? "auto" : extras.audioDevice)
        player.command(["af", "set", extras.audioFilters])
        let tuning = MpvTuning(settings: app?.settings)
        for (k, v) in tuning.perFile { player.set(k, v) }
        if let cache = tuning.diskCache, !source.live, let folder = DiskCacheFolder.ready(cache) {
            for (k, v) in MpvTuning.options(cache, folder: folder) { player.set(k, v) }
        } else {
            player.set("cache-on-disk", "no")
        }
        player.load(source.url, start: startMs.map { Double($0) / 1000 }, paused: cast.follows || room?.inLobby == true)
        watch(source.torrent)
    }

    private func watch(_ torrent: OpenTorrent?) {
        watchingSwarm?.cancel()
        guard let torrent, let opener = app?.extras.opener else { swarm = nil; return }
        let since = Date()
        if swarm == nil { swarm = Swarm() }
        watchingSwarm = Task { [weak self] in
            while !Task.isCancelled {
                if let s = await opener.stats(torrent) {
                    guard let self, !Task.isCancelled else { return }
                    var next = self.swarm ?? Swarm()
                    next.take(s, waited: self.awaitingFrame ? Date().timeIntervalSince(since) : 0)
                    if next != self.swarm { self.swarm = next }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The same again some other way, or the card that says what happened.
    private func failed(status: Int?) {
        let place = state.position > 5 && current ? state.positionMs : request.startMs
        let next = attempt.next(local: request.source == nil, torrent: opened?.torrent != nil || swarm != nil,
                                live: request.isLive, hasEngine: Engine.isBuilt, refused: status)
        if let next {
            log.notice("source failed (\(status ?? -1)), trying once more: \(next.rawValue)")
            open(attempt: next, startMs: place)
        } else {
            failure = SourceError(status: status, host: nil)
            player.stop()
        }
    }

    /// 45 seconds without a word from the source: said, though mpv may go on trying under the card.
    private func giveUpIfSilent() {
        guard awaitingFrame, failure == nil, let opened, opened.torrent == nil, !request.isLive, request.source != nil, state.duration == nil,
              !StreamSetup.isLocalNetwork(request.url), Date().timeIntervalSince(askedAt) > 45 else {
            // It came after all.
            if failure != nil, current, state.started { failure = nil }
            return
        }
        failure = SourceError(status: 0, host: nil)
    }

    func retry() {
        askedAt = Date()
        swarm = nil
        open(attempt: .first, startMs: state.position > 5 ? state.positionMs : request.startMs)
    }

    /// The list of sources, with the player gone from over it.
    func chooseSource() { app?.chooseSource(for: request); close() }

    // MARK: The tick

    private func tick() {
        guard !closed else { return }
        seatInRoom()
        room?.look()
        guard current else {
            giveUpIfSilent()
            return
        }
        giveUpIfSilent()
        if state.error != nil, failure == nil {
            failed(status: state.error?.httpStatus)
            return
        }
        cast.tick()
        let pos = atMs
        let dur = state.durationMs ?? 0
        if !tracksApplied, !state.tracks.isEmpty { applyTracks(); placeSubtitles() }
        picture.draw()
        nowPlaying?.tick()
        if state.started { openPictures(); openFolder() }
        if sleep.due(Date()) {
            sleep = .off
            rest()
            tools.say("moon.fill", tr("Sleep timer"), tr("Paused"))
        }
        if styledSubtitle != placedStyled { placedStyled = styledSubtitle; placeSubtitles() }
        if skipLookup == nil, dur > 0, !state.loading { lookUpSkips(durationMs: dur) }

        // Skips: the button while a segment plays, or the skip itself when the profile asks for it.
        let settings = app?.skipSettings ?? SkipSettings()
        let current = activeSegment(segments, positionMs: pos)
        // Who follows a host has its skips too.
        if let s = current, !follows, !cardStandsFor(s, plan: plan) {
            if autoSkips(s, settings: settings, plan: plan), skipped.first(s) {
                perform(s, from: pos)
            } else {
                activeSkip = skipButtonWanted(s, settings: settings, skipped: skipped) ? s : nil
            }
        } else {
            activeSkip = nil
        }
        if undo != nil, Date() > undoUntil { undo = nil }

        // Up Next.
        if dur > 0 {
            if plan == nil || state.duration != nil {
                plan = upNextPlan(
                    segments: segments, durationMs: dur,
                    leadMs: nextEpisodeLeadMs(settingSec: app?.nextEpisodeLeadSec ?? -1, durationMs: dur),
                    hasNext: hasNext, autoPlay: app?.autoPlayNext ?? true, autoSkipOutro: settings.autoOutro)
            }
            // The sleep timer ends the evening here: nothing is offered after it.
            if let plan, sleep != .episodes(1), upNextDue(plan, positionMs: pos, durationMs: dur), !upNextDismissed {
                upNextLeftMs = HarborKit.upNextLeftMs(plan, positionMs: pos, durationMs: dur) ?? -1
                if let left = upNextLeftMs, left == 0, !resting { playNext() }
            } else {
                upNextLeftMs = nil
                if let plan, pos < plan.showAtMs { upNextDismissed = false }
            }
        }

        // Saves: on pause, and every minute while playing.
        if resting != wasPaused {
            wasPaused = resting
            if resting { save() }
        }
        if !resting, Date().timeIntervalSince(lastSave) >= 60 { save() }

        if state.ended, !cast.active, !startingNext, !sleptAtEnd {
            // Well before the end the connection broke: picked up again where it stopped, once.
            if request.source != nil, !request.isLive, !mended, endedEarly(positionSec: state.position, durationSec: state.duration) {
                mended = true
                open(attempt: .again, startMs: pos)
                return
            }
            if sleep.episodeEnded() { sleptAtEnd = true; controlsShown = true; return }
            // The host goes on to something, or out; till then the last picture stays.
            if follows { controlsShown = true; return }
            if hasNext, app?.autoPlayNext ?? true { playNext() } else { close() }
        }

        // The controls go away by themselves only while the film runs, and here: a television's stay.
        if cast.onScreen, !controlsShown { controlsShown = true }
        if controlsShown, scrubbing == nil, !tools.holdsControls, !cast.onScreen, !tools.askLeave, upNextLeftMs == nil,
           Date().timeIntervalSince(lastActivity) > (state.paused ? 4.5 : 1.8) {
            controlsShown = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// A film ended with the sleep timer on; it stays on its last picture.
    @ObservationIgnored private var sleptAtEnd = false
    @ObservationIgnored private var picturesAsked = false
    @ObservationIgnored private var folderAsked = false

    /// Pictures for the seek bar, once the film has a lead: they open it a second time.
    private func openPictures() {
        guard !picturesAsked, extras.seekPictures, !request.isLive, let opened, !state.paused else { return }
        let local = !opened.url.hasPrefix("http") || opened.torrent != nil
        guard local || state.bufferedAhead >= 5, let engine = app?.extras.engine() else { return }
        picturesAsked = true
        seekPictures.open(opened, engine: engine)
    }

    /// A subtitle of the viewer's own folder that belongs to this film.
    private func openFolder() {
        guard !folderAsked, tracksApplied, !request.isLive else { return }
        folderAsked = true
        let folder = extras.subtitleFolder
        guard !folder.isEmpty else { return }
        let r = request, langs = textLanguages
        let hints = r.source?.stream.behaviorHints
        let film = SubtitleFolder.Film(titles: [r.title.name], year: r.title.releaseInfo.flatMap { Int($0.prefix(4)) }, season: r.numbers?.season, episode: r.numbers?.episode,
                                       isMovie: r.title.isMovie, file: hints?.filename ?? hints?.fileName ?? URL(string: r.url)?.lastPathComponent)
        Task { [weak self] in
            let best = await Task.detached(priority: .utility) { SubtitleFolder.matches(SubtitleFolder.scan(folder), film: film, langs: langs, root: folder).first }.value
            guard let self, let best, self.request.id == r.id, !self.state.subtitleTracks.contains(where: { $0.externalFilename == best.path }) else { return }
            let embedded = self.state.subtitleTracks.contains { $0.selected && !$0.external }
            let wanted = best.lang.map(langs.contains) ?? true
            let on = wanted && !self.textOff && !(embedded && self.extras.embeddedFirst)
            self.player.addSubtitle(best.path, select: on, title: best.name, lang: best.lang)
            if on { self.tools.tell(tr("Loaded {name}", ["name": best.name]), for: 3) }
        }
    }

    func activity() {
        lastActivity = Date()
        if !controlsShown { controlsShown = true }
    }

    // MARK: Subtitles

    private var look = SubtitleLook()
    var subtitleLook: SubtitleLook { look }

    /// A change to how the subtitles look, seen at once and kept for every film.
    func changeLook(_ change: (inout SubtitleLook) -> Void) {
        change(&look)
        for (name, value) in look.properties { player.set(name, value) }
        placeSubtitles()
        keepingLook?.cancel()
        keepingLook = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.app?.remember(["subFontSize": JSON(self.look.size), "subFontColor": .string(self.look.color), "subBold": .bool(self.look.bold),
                                "subStyle": .string(self.look.style), "subFontFamily": .string(self.look.font)])
        }
    }

    @ObservationIgnored private var keepingLook: Task<Void, Never>?
    @ObservationIgnored private var subtitlePos: Double?
    @ObservationIgnored private var placedStyled = false
    @ObservationIgnored private var gliding: Task<Void, Never>?
    /// How much of the window, from the bottom, the controls cover; the player's view measures it.
    @ObservationIgnored var coverShare = 0.0 { didSet { if coverShare != oldValue { placeSubtitles() } } }

    /// Moves the subtitles clear of the controls, and back down when those go.
    private func placeSubtitles() {
        let share = controlsShown ? coverShare : 0
        gliding?.cancel()
        gliding = Task {
            let to = look.position(coverShare: share, area: await area(), styled: styledSubtitle)
            guard !Task.isCancelled, to != subtitlePos else { return }
            let from = subtitlePos ?? to
            let start = Date()
            let still = subtitlePos == nil || app?.reduceMotion ?? false
            while !Task.isCancelled {
                let t = still ? 1 : min(1, Date().timeIntervalSince(start) / 0.26)
                let now = from + (to - from) * (1 - pow(1 - t, 3))
                subtitlePos = now
                player.set("sub-pos", String(format: "%.2f", now))
                if t >= 1 { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private var styledSubtitle: Bool {
        ["ass", "ssa"].contains(state.subtitleTracks.first(where: \.selected)?.codec ?? "")
    }

    private func area() async -> SubtitleLook.Area? {
        guard let h = await player.property("osd-dimensions/h").flatMap(Double.init) else { return nil }
        let top = await player.property("osd-dimensions/mt").flatMap(Double.init) ?? 0
        let bottom = await player.property("osd-dimensions/mb").flatMap(Double.init) ?? 0
        return .init(height: h, top: top, bottom: bottom)
    }

    // MARK: Skips

    private func lookUpSkips(durationMs: Int) {
        let chapters = state.chapters
        let title = request.title, videoId = request.videoId
        let key = SkipTimes.cacheKey(videoId: videoId, durationMs: durationMs)
        let target = SkipTimes.target(titleId: title.id, videoId: title.isMovie ? title.id : videoId)
        let http = URLSessionHTTP()
        skipLookup = Task { [weak self] in
            // The file's own chapters arrive with it; give mpv a moment to list them.
            try? await Task.sleep(for: .milliseconds(600))
            let chapterList = await MainActor.run { self?.state.chapters ?? chapters }
            let stream = lookUp(key: key, cache: Self.skipCache, durationMs: durationMs) {
                let own = Chapters.skips(chapterList, durationMs: durationMs)
                var asks: [SkipSource: @Sendable () async throws -> SourceAnswer] = [
                    .chapters: { own.titled },
                    .chapterShapes: { own.shaped },
                ]
                if let imdb = target.imdb {
                    asks[.skipDb] = {
                        let r = try await http.send(HTTPRequest("GET", SkipTimes.skipDbURL(imdb: imdb, season: target.season, episode: target.episode, durationSec: durationMs / 1000)))
                        return r.ok ? SkipTimes.skipDbAnswer(r.json) : (r.status == 404 ? SourceAnswer() : .failed)
                    }
                    if let s = target.season, let e = target.episode {
                        asks[.introDbApp] = {
                            let r = try await http.send(HTTPRequest("GET", SkipTimes.introDbAppURL(imdb: imdb, season: s, episode: e)))
                            return r.ok ? SkipTimes.introDbAppAnswer(r.json) : (r.status == 404 ? SourceAnswer() : .failed)
                        }
                    }
                }
                return asks
            }
            for await merged in stream {
                await MainActor.run { self?.segments = merged }
            }
        }
    }

    /// k: the segment playing now, skipped.
    func skipNow() {
        guard let s = activeSkip ?? activeSegment(segments, positionMs: atMs) else { return }
        _ = skipped.first(s)
        perform(s, from: atMs)
    }

    private func perform(_ s: SkipSegment, from: Int) {
        let dur = state.durationMs ?? 0
        if skipsToNext(s, durationMs: dur, hasNext: hasNext) {
            playNext()
            return
        }
        undo = undoAfter(s, fromMs: from, showing: undo)
        undoUntil = Date().addingTimeInterval(Double(undoSkipMs) / 1000)
        activeSkip = nil
        go(to: Double(s.endMs) / 1000)
    }

    /// Shift+K: back to before the skip; the segment then only offers its button.
    func undoSkip() {
        guard let u = undo else { return }
        for s in u.segments { skipped.undo(s) }
        undo = nil
        go(to: Double(u.backToMs) / 1000)
    }

    // MARK: Episodes

    func playNext() {
        guard let next = upcoming else { return }
        start(next.title, next.video, queued: next.queued)
    }

    func dismissUpNext() { upNextDismissed = true }

    // MARK: Tracks

    private var trackPlan: TrackPlan {
        guard let app else { return HarborKit.trackPlan(.fallback(), show: nil, anime: false) }
        return HarborKit.trackPlan(app.trackDefaults, show: showTracks, anime: isAnime(id: request.title.id, genres: request.title.genres))
    }

    private var showTracks: ShowTracks? {
        guard let app, let id = app.active?.syncId, !request.title.isMovie else { return nil }
        return TrackMemory(app.store).get(profile: id, show: request.title.id)
    }

    /// The languages subtitles are wanted in, best first.
    var textLanguages: [String] { trackPlan.text }
    var textOff: Bool { trackPlan.textOff }

    /// The profile's languages, as the Mac picks them: audio first, then subtitles unless they start off.
    private func applyTracks() {
        tracksApplied = true
        let plan = trackPlan
        let audio = state.audioTracks
        if audio.count > 1, let pick = plan.audio.lazy.compactMap({ lang in audio.first { langKey($0.lang) == lang } }).first, !pick.selected {
            player.select(.audio, number: pick.number)
        }
        let subs = state.subtitleTracks
        if plan.textOff {
            if subs.contains(where: \.selected) { player.select(.sub, number: nil) }
        } else if let pick = plan.text.lazy.compactMap({ lang in subs.first { langKey($0.lang) == lang && !$0.forced } }).first {
            player.select(.sub, number: pick.number)
        } else {
            pickOnline()
        }
        if let second = extras.secondLanguage.map(langKey), let t = subs.first(where: { langKey($0.lang) == second && !$0.forced }) { pickSecond(t) }
    }

    /// Nothing in the film speaks the viewer's language: the best one found online, once there is one.
    private func pickOnline() {
        guard tracksApplied, !textOff, !state.subtitleTracks.contains(where: \.selected), !chosenByHand, let best = subtitles.best(textLanguages) else { return }
        use(best, byHand: false)
    }

    /// The viewer picked a subtitle, or none, for this film.
    @ObservationIgnored var chosenByHand = false

    struct Picked { var track: Track? }

    /// The next track of a kind; nil when there is none to go to.
    @discardableResult
    func cycle(_ kind: Track.Kind, back: Bool = false) -> Picked? {
        let list = kind == .audio ? state.audioTracks : state.subtitleTracks
        guard !list.isEmpty else { return nil }
        var options: [Track?] = list
        if kind == .sub { options.insert(nil, at: 0) }
        let now = list.first(where: \.selected)
        let i = options.firstIndex { $0?.number == now?.number } ?? 0
        let next = options[(i + (back ? -1 : 1) + options.count) % options.count]
        if kind == .audio, let next { pickAudio(next) } else if kind == .sub { pickSubtitle(next) }
        return Picked(track: next)
    }

    // MARK: Keys and controls

    @discardableResult func seek(by seconds: Double) -> Bool {
        activity()
        return go(by: seconds)
    }

    func setSpeed(_ s: Double) {
        if cast.holdsSound(trKey("video.cast.settings")) { return }
        if follows { room?.refuse(); return }
        speed = min(max(s, 0.25), 3)
        applySpeed()
    }

    /// Space held past 350 ms plays at double speed until let go (hold-speed.ts).
    func spaceDown() {
        guard holdSpeed == nil else { return }
        // Its speed is the room's: Space only plays and pauses.
        if follows || room?.inLobby == true { togglePause(); return }
        let base = speed
        holdSpeed = (base, Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, !self.state.paused, !self.cast.active else { return }
            self.speed = max(2, base)
            self.applySpeed()
            self.tools.say("forward.fill", tr("Speed"), speedText(max(2, base)))
            self.holdSpeed?.task = nil
        })
    }

    func spaceUp() {
        guard let hold = holdSpeed else { return }
        holdSpeed = nil
        if let task = hold.task {
            task.cancel()
            togglePause()
        } else {
            speed = hold.base
            applySpeed()
        }
    }

    func setMuted(_ on: Bool) {
        if cast.holdsSound(trKey("video.cast.volume")) { return }
        player.setMuted(on)
    }

    func setVolume(_ v: Double) {
        if cast.holdsSound(trKey("video.cast.volume")) { return }
        player.setVolume(min(max(v, 0), extras.volumeMax))
        if state.muted, v > 0 { player.setMuted(false) }
    }

    func volume(by delta: Double) {
        setVolume(state.volume + delta)
        sayVolume()
    }

    func sayVolume() { if extras.volumeCard { tools.sayVolume() } }

    func togglePause() {
        let on = !resting
        if on ? rest() : run() { tools.say(on ? "pause.fill" : "play.fill", tr("Playback"), on ? tr("Paused") : tr("Resumed")) }
    }

    func save() {
        guard let app, let dur = state.durationMs, dur > 0 else { return }
        lastSave = Date()
        let ended = state.ended
        app.saveProgress(request, offsetMs: ended && !cast.active ? dur : atMs, durationMs: dur)
    }

    func close() {
        guard !closed else { return }
        save()
        room?.end(movingOn: party?.isMovingOn ?? false)
        party?.closed()
        closed = true
        ticking?.cancel()
        skipLookup?.cancel()
        opening?.cancel()
        watchingSwarm?.cancel()
        keys.stop()
        nowPlaying?.stop()
        pip.end()
        seekPictures.close()
        subtitles.stop()
        picture.stop()
        let player = player, opener = app?.extras.opener, source = opened
        Task { [cast] in
            await cast.end()
            await player.shutdown()
            if let source { opener?.release(source) }
        }
        app?.leavePlayer = nil
        app?.closePlayer()
    }
}
