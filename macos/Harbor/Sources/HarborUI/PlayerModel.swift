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
    @ObservationIgnored private weak var app: AppModel?

    var controlsShown = true { didSet { if controlsShown != oldValue { placeSubtitles() } } }
    private(set) var segments: [SkipSegment] = []
    private(set) var activeSkip: SkipSegment?
    private(set) var undo: SkipUndo?
    private(set) var plan: UpNextPlan?
    private(set) var upNextLeftMs: Int?
    private(set) var upNextDismissed = false
    private(set) var nextVideo: Video?
    private(set) var startingNext = false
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
    @ObservationIgnored private static let skipCache = SkipCache()

    var state: PlayerState { player.state }
    var seekBack: Double { app?.seekBackSec ?? 10 }
    var seekForward: Double { app?.seekForwardSec ?? 10 }

    init(request: PlaybackRequest, app: AppModel) {
        player = Player(PlayerConfiguration(extra: MpvTuning(settings: app.settings).atStart))
        self.request = request
        self.app = app
        nextVideo = app.nextEpisode(after: request)
    }

    func start() {
        app?.leavePlayer = { [weak self] in self?.close() }
        look = SubtitleLook(settings: app?.settings)
        for (name, value) in look.properties { player.set(name, value) }
        load(request)
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    private func load(_ req: PlaybackRequest) {
        request = req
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
        mended = false
        askedAt = Date()
        open(attempt: .first, startMs: req.startMs)
        if let speed = app?.defaultSpeed, speed != 1 { player.setSpeed(speed) }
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
        let tuning = MpvTuning(settings: app?.settings)
        for (k, v) in tuning.perFile { player.set(k, v) }
        if let cache = tuning.diskCache, !source.live, let folder = DiskCacheFolder.ready(cache) {
            for (k, v) in MpvTuning.options(cache, folder: folder) { player.set(k, v) }
        } else {
            player.set("cache-on-disk", "no")
        }
        player.load(source.url, start: startMs.map { Double($0) / 1000 })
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
        guard current else {
            giveUpIfSilent()
            return
        }
        giveUpIfSilent()
        if state.error != nil, failure == nil {
            failed(status: state.error?.httpStatus)
            return
        }
        let pos = state.positionMs
        let dur = state.durationMs ?? 0
        if !tracksApplied, !state.tracks.isEmpty { applyTracks(); placeSubtitles() }
        if styledSubtitle != placedStyled { placedStyled = styledSubtitle; placeSubtitles() }
        if skipLookup == nil, dur > 0, !state.loading { lookUpSkips(durationMs: dur) }

        // Skips: the button while a segment plays, or the skip itself when the profile asks for it.
        let settings = app?.skipSettings ?? SkipSettings()
        let current = activeSegment(segments, positionMs: pos)
        if let s = current, !cardStandsFor(s, plan: plan) {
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
                    hasNext: nextVideo != nil, autoPlay: app?.autoPlayNext ?? true, autoSkipOutro: settings.autoOutro)
            }
            if let plan, upNextDue(plan, positionMs: pos, durationMs: dur), !upNextDismissed {
                upNextLeftMs = HarborKit.upNextLeftMs(plan, positionMs: pos, durationMs: dur) ?? -1
                if let left = upNextLeftMs, left == 0, !state.paused { playNext() }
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
        if !state.paused, Date().timeIntervalSince(lastSave) >= 60 { save() }

        if state.ended, !startingNext {
            // Well before the end the connection broke: picked up again where it stopped, once.
            if request.source != nil, !request.isLive, !mended, endedEarly(positionSec: state.position, durationSec: state.duration) {
                mended = true
                open(attempt: .again, startMs: pos)
                return
            }
            if nextVideo != nil, app?.autoPlayNext ?? true { playNext() } else { close() }
        }

        // The controls go away by themselves only while the film runs.
        if controlsShown, !state.paused, Date().timeIntervalSince(lastActivity) > 3, upNextLeftMs == nil {
            controlsShown = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    func activity() {
        lastActivity = Date()
        if !controlsShown { controlsShown = true }
    }

    // MARK: Subtitles

    @ObservationIgnored private var look = SubtitleLook()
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
        let current = request
        Task {
            if let next = await app.playNext(after: current) {
                load(next)
            } else {
                notice = tr("Could not find a source for the next episode.")
                if state.ended { close() }
            }
            startingNext = false
        }
    }

    func dismissUpNext() { upNextDismissed = true }

    // MARK: Tracks

    /// The profile's languages, as the Mac picks them: audio first, then subtitles unless they start off.
    private func applyTracks() {
        tracksApplied = true
        guard let app else { return }
        let plan = trackPlan(app.trackDefaults, show: nil, anime: isAnime(id: request.title.id, genres: request.title.genres))
        let audio = state.audioTracks
        if audio.count > 1, let pick = plan.audio.lazy.compactMap({ lang in audio.first { langKey($0.lang) == lang } }).first, !pick.selected {
            player.select(.audio, number: pick.number)
        }
        let subs = state.subtitleTracks
        if !plan.textOff, let pick = plan.text.lazy.compactMap({ lang in subs.first { langKey($0.lang) == lang && !$0.forced } }).first {
            player.select(.sub, number: pick.number)
        }
    }

    func cycle(_ kind: Track.Kind, back: Bool = false) {
        let list = kind == .audio ? state.audioTracks : state.subtitleTracks
        guard !list.isEmpty else { return }
        var options: [Int?] = list.map(\.number)
        if kind == .sub { options.insert(nil, at: 0) }
        let now = list.first(where: \.selected)?.number
        let i = options.firstIndex(of: now) ?? 0
        let next = options[(i + (back ? -1 : 1) + options.count) % options.count]
        player.select(kind, number: next)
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

    func volume(by delta: Double) {
        player.setVolume(min(max(state.volume + delta, 0), 200))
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
        closed = true
        ticking?.cancel()
        skipLookup?.cancel()
        opening?.cancel()
        watchingSwarm?.cancel()
        let player = player, opener = app?.extras.opener, source = opened
        Task {
            await player.shutdown()
            if let source { opener?.release(source) }
        }
        app?.leavePlayer = nil
        app?.closePlayer()
    }
}
