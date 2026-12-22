import AppKit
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
    /// mpv options typed under Settings › mpv.conf: nothing else sets these.
    @ObservationIgnored private let ownOptions: Set<String>
    private(set) var request: PlaybackRequest
    @ObservationIgnored private(set) weak var app: AppModel?

    var controlsShown = true { didSet { if controlsShown != oldValue { placeSubtitles() } } }
    private(set) var segments: [SkipSegment] = []
    private(set) var activeSkip: SkipSegment?
    private(set) var undo: SkipUndo?
    private(set) var plan: UpNextPlan?
    private(set) var upNextLeftMs: Int?
    private(set) var upNextDismissed = false
    private(set) var nextVideo: Video?
    private(set) var startingNext = false
    private(set) var notice: String?
    /// A question over the picture.
    private(set) var prompt: PlayerPrompt?
    /// The gamma mpv reads from the picture, for the HDR badge.
    private(set) var gamma: String?

    @ObservationIgnored private var skipped = SkippedSegments()
    @ObservationIgnored private var undoUntil = Date.distantPast
    /// The skip button that is up, since when, and whether it was put away or ran out of time.
    @ObservationIgnored private var offered: (key: String, since: Date, away: Bool)?
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var lastSave = Date()
    @ObservationIgnored private var wasPaused = false
    @ObservationIgnored private var tracksApplied = false
    @ObservationIgnored private var skipLookup: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var holdSpeed: (base: Double, task: Task<Void, Never>?)?
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var loadedAt = Date()
    /// The remembered subtitle that was fetched again.
    @ObservationIgnored private var brought: String?
    /// A picture came up for the file now loaded.
    private(set) var cameUp = false
    /// Episodes that followed one another with nobody at the controls.
    @ObservationIgnored private var unattended = 0
    /// Paused because the window was put away, so it goes on when it is back.
    @ObservationIgnored private var pausedAway = false
    @ObservationIgnored private var watchers: [NSObjectProtocol] = []
    @ObservationIgnored private var scrobblers: [Scrobbler] = []
    @ObservationIgnored private static let skipCache = SkipCache()
    @ObservationIgnored private(set) lazy var sync = SyncSession(self, app: app)
    let shelf = SubtitleShelf()

    var state: PlayerState { player.state }
    var seekBack: Double { app?.seekBackSec ?? 10 }
    var seekForward: Double { app?.seekForwardSec ?? 10 }

    init(request: PlaybackRequest, app: AppModel) {
        self.request = request
        self.app = app
        let tuning = VideoTuning(settings: app.settings)
        let fonts = Bundle.main.resourceURL?.appending(path: "Fonts").path
        ownOptions = Set(VideoTuning.lines(app.setting(VideoTuning.linesField)?.string ?? "").map(\.0))
        player = Player(PlayerConfiguration(hwdec: tuning.hwdec, extra: (fonts.map { [("sub-fonts-dir", $0)] } ?? []) + tuning.options))
        nextVideo = app.nextEpisode(after: request)
    }

    func start() {
        app?.leavePlayer = { [weak self] in self?.close() }
        look = SubtitleLook(settings: app?.settings)
        rules = TrackRules(settings: app?.settings)
        for (name, value) in look.properties + SoundLook(settings: app?.settings).properties where !ownOptions.contains(name) { player.set(name, value) }
        let asks = app?.flag("resumePrompt") == true && (request.startMs ?? 0) > 30_000
        load(request, paused: asks)
        if asks, let at = request.startMs { prompt = .resume(at) }
        watchWindow()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    private func load(_ req: PlaybackRequest, paused: Bool = false) {
        request = req
        cameUp = false
        brought = nil
        gamma = nil
        wasPaused = paused
        scrobblers = app?.scrobblers(for: req) ?? []
        segments = []
        skipped = SkippedSegments()
        activeSkip = nil
        plan = nil
        upNextLeftMs = nil
        upNextDismissed = false
        tracksApplied = false
        nextVideo = app?.nextEpisode(after: req)
        skipLookup?.cancel()
        skipLookup = nil
        loadedAt = Date()
        player.load(req.url, start: req.startMs.map { Double($0) / 1000 }, paused: paused)
        if let speed = app?.defaultSpeed, speed != 1 { player.setSpeed(speed) }
        lastSave = Date()
        log.info("playing \(req.videoId, privacy: .public) from \(req.startMs ?? 0)")
    }

    // MARK: The tick

    private func tick() {
        guard !closed else { return }
        let pos = state.positionMs
        let dur = state.durationMs ?? 0
        if !cameUp { watchStart() }
        sync.tick()
        findSubtitles()
        if !tracksApplied, !state.tracks.isEmpty { applyTracks(); placeSubtitles() }
        if styledSubtitle != placedStyled { placedStyled = styledSubtitle; placeSubtitles() }
        if skipLookup == nil, dur > 0, !state.loading { lookUpSkips(durationMs: dur) }

        // Skips: the button while a segment plays, or the skip itself when the profile asks for it.
        let settings = app?.skipSettings ?? SkipSettings()
        let current = activeSegment(segments, positionMs: pos)
        if let s = current, !cardStandsFor(s, plan: plan) {
            if prompt == nil, autoSkips(s, settings: settings, plan: plan), skipped.first(s) {
                perform(s, from: pos)
            } else {
                offer(skipButtonWanted(s, settings: settings, skipped: skipped) ? s : nil, hideAfter: settings.hideAfterSec)
            }
        } else {
            offer(nil, hideAfter: 0)
        }
        if undo != nil, Date() > undoUntil { undo = nil }

        // Up Next.
        if dur > 0 {
            if plan == nil || state.duration != nil {
                plan = upNextPlan(
                    segments: segments, durationMs: dur,
                    leadMs: nextEpisodeLeadMs(settingSec: app?.nextEpisodeLeadSec ?? -1, durationMs: dur),
                    hasNext: nextVideo != nil, autoPlay: app?.autoPlayNext ?? true, autoSkipOutro: settings.autoOutro)
            }
            if let plan, upNextDue(plan, positionMs: pos, durationMs: dur), !upNextDismissed {
                upNextLeftMs = HarborKit.upNextLeftMs(plan, positionMs: pos, durationMs: dur) ?? -1
                if let left = upNextLeftMs, left == 0, !state.paused { goOn() }
            } else {
                upNextLeftMs = nil
                if let plan, pos < plan.showAtMs { upNextDismissed = false }
            }
        }

        // Saves: on pause, and every minute while playing.
        if state.paused != wasPaused {
            wasPaused = state.paused
            if state.paused { save() }
        }
        if cameUp, dur > 0, !state.loading {
            for i in scrobblers.indices { if state.paused { scrobblers[i].paused(pos, dur) } else { scrobblers[i].playing(pos, dur) } }
        }
        if !state.paused, Date().timeIntervalSince(lastSave) >= 60 { save() }

        // A new file's start clears `ended`; until mpv says it has started, the old end still shows.
        if state.ended, prompt == nil, Date().timeIntervalSince(loadedAt) > 1.5, !startingNext {
            if nextVideo != nil, app?.autoPlayNext ?? true { goOn() } else { close() }
        }

        // The controls go away by themselves only while the film runs.
        if controlsShown, !state.paused, Date().timeIntervalSince(lastActivity) > 3, upNextLeftMs == nil {
            controlsShown = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// The button for a segment, until it is put away or its time is over.
    private func offer(_ s: SkipSegment?, hideAfter: Int) {
        if let s {
            if offered?.key != s.key { offered = (s.key, Date(), false) }
            if hideAfter > 0, let since = offered?.since, Date().timeIntervalSince(since) >= Double(hideAfter) { offered?.away = true }
        } else {
            offered = nil
        }
        let wanted = offered?.away == true ? nil : s
        if activeSkip != wanted { activeSkip = wanted }
    }

    /// The X on the skip button.
    func dismissSkip() {
        offered?.away = true
        activeSkip = nil
    }

    func activity() {
        lastActivity = Date()
        unattended = 0
        if !controlsShown { controlsShown = true }
    }

    // MARK: Subtitles

    @ObservationIgnored private var look = SubtitleLook()
    @ObservationIgnored private var rules = TrackRules()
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
                if !ownOptions.contains("sub-pos") { player.set("sub-pos", String(format: "%.2f", now)) }
                player.set("secondary-sub-pos", String(format: "%.2f", rules.secondPosition(main: now)))
                if t >= 1 { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// It keeps a layout of its own, which "Use my style" puts aside.
    private var styledSubtitle: Bool {
        !["force", "strip"].contains(look.own) && ["ass", "ssa"].contains(state.subtitleTracks.first(where: \.selected)?.codec ?? "")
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
        let introDbKey = app?.key("theIntroDbKey")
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
                if let kitsu = target.kitsu, let episode = target.episode {
                    asks[.aniSkip] = {
                        let maps = try await http.send(HTTPRequest("GET", SkipTimes.kitsuMappingsURL(kitsu: kitsu)))
                        guard maps.ok else { return .failed }
                        guard let mal = SkipTimes.malId(inKitsuMappings: maps.json) else { return SourceAnswer() }
                        let r = try await http.send(HTTPRequest("GET", SkipTimes.aniSkipURL(mal: mal, episode: episode, durationSec: durationMs / 1000)))
                        return r.ok ? SkipTimes.aniSkipAnswer(r.json) : (r.status == 404 ? SourceAnswer() : .failed)
                    }
                }
                if let imdb = target.imdb {
                    asks[.skipDb] = {
                        let r = try await http.send(HTTPRequest("GET", SkipTimes.skipDbURL(imdb: imdb, season: target.season, episode: target.episode, durationSec: durationMs / 1000)))
                        return r.ok ? SkipTimes.skipDbAnswer(r.json) : (r.status == 404 ? SourceAnswer() : .failed)
                    }
                    asks[.theIntroDb] = {
                        let r = try await http.send(HTTPRequest("GET", SkipTimes.theIntroDbURL(imdb: imdb, season: target.season, episode: target.episode, durationMs: durationMs),
                                                                headers: introDbKey.map { ["Authorization": "Bearer \($0)"] } ?? [:]))
                        return r.ok ? SkipTimes.theIntroDbAnswer(r.json, durationMs: durationMs) : (r.status == 404 ? SourceAnswer() : .failed)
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
        guard let s = activeSkip ?? activeSegment(segments, positionMs: state.positionMs) else { return }
        _ = skipped.first(s)
        perform(s, from: state.positionMs)
    }

    private func perform(_ s: SkipSegment, from: Int) {
        let dur = state.durationMs ?? 0
        if skipsToNext(s, durationMs: dur, hasNext: nextVideo != nil) {
            playNext()
            return
        }
        undo = undoAfter(s, fromMs: from, showing: undo)
        undoUntil = Date().addingTimeInterval(Double(undoSkipMs) / 1000)
        activeSkip = nil
        player.seek(to: Double(s.endMs) / 1000)
    }

    /// Shift+K: back to before the skip; the segment then only offers its button.
    func undoSkip() {
        guard let u = undo else { return }
        for s in u.segments { skipped.undo(s) }
        undo = nil
        player.seek(to: Double(u.backToMs) / 1000)
    }

    // MARK: Episodes

    func playNext() {
        guard !startingNext, let app else { return }
        startingNext = true
        save()
        endScrobbles()
        let current = request
        Task {
            if let next = await app.playNext(after: current) {
                load(next)
            } else {
                notice = tr("Could not find a source for the next episode.")
                try? await Task.sleep(for: .seconds(4))
                notice = nil
                if state.ended { close() }
            }
            startingNext = false
        }
    }

    /// The next episode by itself, unless nobody has touched a thing for as many as the profile allows.
    private func goOn() {
        guard prompt == nil, !startingNext, let app else { return }
        if app.flag("stillWatching"), unattended + 1 >= max(app.setting("stillWatchingAfter")?.looseInt ?? 3, 1) {
            player.pause()
            prompt = .stillWatching(until: Date().addingTimeInterval(45))
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(45))
                if case .stillWatching = self?.prompt { self?.close() }
            }
            return
        }
        unattended += 1
        playNext()
    }

    // MARK: Questions

    /// The way out by key: out of full screen first, then a question, as the profile has it.
    func leave() {
        let window = NSApp.keyWindow
        if app?.flag("playerEscExitsFullscreen") ?? true, window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) }
        else if app?.flag("playerConfirmLeave") ?? true { prompt = .leave }
        else { close() }
    }

    /// The first choice of a question, or its other one.
    func answer(_ yes: Bool, dontAsk: Bool = false) {
        guard let asked = prompt else { return }
        prompt = nil
        activity()
        switch asked {
        case .resume:
            if !yes { player.seek(to: 0) }
            player.play()
        case .leave:
            if yes {
                if dontAsk { app?.change("playerConfirmLeave", false) }
                close()
            }
        case .stillWatching:
            if yes { playNext(); player.play() } else { close() }
        }
    }

    // MARK: Sources that don't come up

    private func watchStart() {
        let waited = Date().timeIntervalSince(loadedAt)
        guard waited > 0.5 else { return }
        if state.error == nil, !state.loading, state.duration != nil {
            cameUp = true
            Task { gamma = await player.property("video-params/gamma") }
            return
        }
        guard request.auto, !request.others.isEmpty, let app else { return }
        let limit = Double(min(max(app.setting("autoNextStreamOnStallSec")?.looseInt ?? 10, 5), 120))
        guard state.error != nil || (app.flag("autoNextStreamOnStall") && waited > limit) else { return }
        var next = request
        let s = next.others.removeFirst()
        guard let url = s.parsed.stream.url else { return }
        log.info("source didn't come up; trying the next")
        next.url = url
        next.addon = s.parsed.stream.addonName
        next.bingeGroup = s.parsed.stream.behaviorHints?.bingeGroup
        next.sourceLabel = SourceDescription.facts(s.parsed).quality
        next.hdr = s.parsed.hdrFormat?.rawValue
        next.take(file: s.parsed)
        app.remember(next)
        load(next, paused: prompt != nil)
    }

    // MARK: The window put away

    private func watchWindow() {
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (PlayerModel) -> Void) {
            watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            })
        }
        on(NSWindow.didMiniaturizeNotification) { $0.away("pauseMinimized") }
        on(NSApplication.didResignActiveNotification) { $0.away("pauseUnfocused") }
        on(NSWindow.didDeminiaturizeNotification) { $0.back() }
        on(NSApplication.didBecomeActiveNotification) { if NSApp.windows.allSatisfy({ !$0.isMiniaturized }) { $0.back() } }
    }

    private func away(_ setting: String) {
        guard app?.flag(setting) == true, !state.paused, !closed else { return }
        pausedAway = true
        player.pause()
    }

    private func back() {
        guard pausedAway else { return }
        pausedAway = false
        player.play()
    }

    private func endScrobbles() {
        let pos = state.ended ? state.durationMs ?? 0 : state.positionMs, dur = state.durationMs ?? 0
        for i in scrobblers.indices { scrobblers[i].finished(pos, dur) }
        scrobblers = []
    }

    // MARK: The badges

    /// "4K", "HDR", "Dolby Digital+ 5.1", when the profile wants them under the title.
    var badges: [String] {
        guard cameUp, app?.flag("showQualityInfo") == true else { return [] }
        let sound = state.audioTracks.first(where: \.selected)
        return [PictureLabel.resolution(width: state.videoWidth ?? 0, height: state.videoHeight ?? 0),
                PictureLabel.hdr(gamma: gamma, format: request.hdr), PictureLabel.audio(codec: sound?.codec, channels: sound?.channels)].compactMap { $0 }
    }

    func dismissUpNext() { upNextDismissed = true }

    // MARK: Tracks

    /// The profile's languages, as the Mac picks them: audio first, then subtitles unless they start off.
    private func applyTracks() {
        tracksApplied = true
        guard let app else { return }
        let plan = trackPlan(app.trackDefaults, show: nil, anime: isAnime(id: request.title.id, genres: request.title.genres))
        let audio = state.audioTracks
        var heard = audio.first(where: \.selected)
        if audio.count > 1, let pick = first(plan.audio, in: rules.allowed(audio, name: \.title)) {
            if !pick.selected { player.select(.audio, number: pick.number) }
            heard = pick
        }
        let subs = state.subtitleTracks
        var shown: Track?
        if !plan.textOff {
            let native = rules.forcedWithNativeAudio && heard.map { plan.text.contains(langKey($0.lang)) } ?? false
            shown = first(plan.text, in: native ? subs.filter(\.forced) : rules.allowed(subs.filter { !$0.forced }, name: \.title))
            if let shown { player.select(.sub, number: shown.number) }
        }
        if let second = rules.secondLanguage,
           let pick = subs.first(where: { $0 != shown && langKey($0.lang) == second && !$0.forced && !TrackRules.isPicture(codec: $0.codec) }) {
            player.set("secondary-sid", String(pick.number))
        }
    }

    private func first(_ langs: [String], in tracks: [Track]) -> Track? {
        langs.lazy.compactMap { lang in tracks.first { langKey($0.lang) == lang } }.first
    }

    /// A subtitle by the viewer's own hand; nil for none.
    func pickSubtitle(_ t: Track?) {
        player.select(.sub, number: t?.number)
        sync.picked(t)
    }

    func pickSubtitle(_ s: OnlineSubtitle) {
        Task {
            guard let app, let film = syncFilm, let file = await shelf.file(s, app: app), syncFilm == film else { return }
            if let have = state.subtitleTracks.first(where: { $0.externalFilename == file }) { player.select(.sub, number: have.number) }
            else { player.addSubtitle(file, title: s.releaseName ?? s.from, lang: s.lang) }
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(100))
                if let t = state.subtitleTracks.first(where: \.selected), t.externalFilename == file { sync.picked(t, link: s.url); return }
            }
        }
    }

    private func findSubtitles() {
        guard cameUp, let app, let film = syncFilm else { return }
        shelf.begin(film, app: app)
        if let link = sync.remembered, brought != link, let s = shelf.found.first(where: { $0.url == link }) { brought = link; pickSubtitle(s) }
    }

    func cycle(_ kind: Track.Kind, back: Bool = false) {
        let list = kind == .audio ? state.audioTracks : state.subtitleTracks
        guard !list.isEmpty else { return }
        var options: [Int?] = list.map(\.number)
        if kind == .sub { options.insert(nil, at: 0) }
        let now = list.first(where: \.selected)?.number
        let i = options.firstIndex(of: now) ?? 0
        let next = options[(i + (back ? -1 : 1) + options.count) % options.count]
        if kind == .sub { pickSubtitle(list.first { $0.number == next }) } else { player.select(kind, number: next) }
    }

    // MARK: Keys and controls

    func seek(by seconds: Double) {
        activity()
        player.seek(by: seconds)
    }

    func setSpeed(_ s: Double) { player.setSpeed(min(max(s, 0.25), 3)) }

    /// Space held past 350 ms plays at double speed until let go (hold-speed.ts).
    func spaceDown() {
        guard holdSpeed == nil else { return }
        let base = state.speed
        holdSpeed = (base, Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, !self.state.paused else { return }
            self.player.setSpeed(max(2, base))
            self.holdSpeed?.task = nil
        })
    }

    func spaceUp() {
        guard let hold = holdSpeed else { player.togglePause(); return }
        holdSpeed = nil
        if let task = hold.task {
            task.cancel()
            player.togglePause()
        } else {
            player.setSpeed(hold.base)
        }
    }

    /// How far past 100 the profile lets the volume go.
    var volumeMax: Double { (app?.prefs.volumeBoostMax ?? 2) * 100 }

    func volume(by delta: Double) {
        player.setVolume(min(max(state.volume + delta, 0), volumeMax))
        if state.muted { player.setMuted(false) }
    }

    func save() {
        guard let app, let dur = state.durationMs, dur > 0 else { return }
        lastSave = Date()
        let ended = state.ended
        app.saveProgress(request, offsetMs: ended ? dur : state.positionMs, durationMs: dur)
    }

    func close() {
        guard !closed else { return }
        save()
        endScrobbles()
        closed = true
        watchers.forEach { NotificationCenter.default.removeObserver($0) }
        ticking?.cancel()
        skipLookup?.cancel()
        sync.close()
        shelf.close()
        let player = player
        Task { await player.shutdown() }
        app?.leavePlayer = nil
        app?.closePlayer()
    }
}

extension PlayerModel: SyncPlayer {
    var syncFilm: SyncFilm? {
        // The first tracks are this file's, not the one's before.
        guard cameUp else { return nil }
        let r = request, now = r.meta?.videos.first { $0.id == r.videoId }
        return SyncFilm(url: r.url, title: r.title, videoId: r.videoId, season: r.title.isMovie ? nil : now?.season, episode: r.title.isMovie ? nil : now?.episode,
                        addon: r.addon, release: r.release, size: r.fileSize, hash: r.fileHash)
    }
}

/// What the player asks over the picture.
enum PlayerPrompt: Equatable {
    /// Where the video was left, in milliseconds.
    case resume(Int)
    case stillWatching(until: Date)
    case leave
}
