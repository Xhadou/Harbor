import Foundation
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
    let connecting = ConnectDesk()
    let end = EndDesk()
    /// The arrow keys on the bars, and in the panel over them, where Settings has them there.
    @ObservationIgnored let spots = SpotKeys()
    @ObservationIgnored let panelSpots = SpotKeys()
    @ObservationIgnored var restarting = false
    @ObservationIgnored private var nowPlaying: NowPlaying?
    /// The keys, the pointer and the window on a Mac; calls, headphones and the app's coming and going on a phone.
    @ObservationIgnored let input = PlayerInput()
    @ObservationIgnored private(set) lazy var pip = PictureInPicture(model: self)
    @ObservationIgnored private(set) lazy var capture = CaptureDesk(model: self)
    @ObservationIgnored private(set) lazy var rate = RateDesk(model: self)
    @ObservationIgnored private(set) lazy var cast = CastSession(model: self)
    /// Where the bar is being dragged to.
    var scrubbing: Double?
    /// Jumps that add up while they follow one another, and where they lead for as long as that is shown.
    @ObservationIgnored var steps = SeekRun()
    var stepping: Double?
    @ObservationIgnored var stepWork: Task<Void, Never>?
    @ObservationIgnored var stepShown: Task<Void, Never>?
    /// A tap on the time is kept at once; in the editor it is a draft until it is saved.
    var layout: PlayerLayout { didSet { if !tools.editing { keepLayout() } } }
    /// The app's own: it outlives this film, and is set beside Downloads too.
    var sleep: SleepTimer {
        get { app?.extras.sleep.timer ?? .off }
        set { app?.extras.sleep.timer = newValue }
    }
    /// The episode or queued title that is being started, by its id.
    var starting: String?
    var startingVideo: Video?
    @ObservationIgnored var startWork: Task<Void, Never>?
    @ObservationIgnored var ahead: Ahead?
    @ObservationIgnored var unseen: () -> Bool = { System.sleepsUnseen }

    var controlsShown = true { didSet { if controlsShown != oldValue { placeSubtitles() } } }
    private(set) var segments: [SkipSegment] = []
    private(set) var activeSkip: SkipSegment?
    private(set) var undo: SkipUndo?
    private(set) var plan: UpNextPlan?
    private(set) var upNextLeftMs: Int?
    private(set) var upNextDismissed = false
    /// The film stays as it is until what comes next has a source.
    var startingNext: Bool { starting != nil }
    /// A question over the picture.
    private(set) var prompt: PlayerPrompt?
    /// The file now loaded has shown a picture.
    private(set) var cameUp = false

    @ObservationIgnored private var skipped = SkippedSegments()
    /// The segments offered or skipped so far: their times stay as they are.
    @ObservationIgnored private var met: [SkipSegment] = []
    @ObservationIgnored private var undoUntil = Date.distantPast
    /// The skip button that is up, since when, and whether it was put away or ran out of time.
    @ObservationIgnored private var offered: (key: String, away: Bool)?
    /// The time the button has left, where it doesn't stay for the whole segment.
    private(set) var skipClock: HideClock?
    /// Episodes that followed one another with nobody at the controls.
    @ObservationIgnored private var unattended = 0
    @ObservationIgnored private var scrobblers: [Scrobbler] = []
    @ObservationIgnored private(set) var rules = TrackRules()
    /// mpv options typed under Settings › mpv.conf: nothing else sets these.
    @ObservationIgnored private(set) var ownOptions: Set<String> = []
    @ObservationIgnored var lastActivity = Date()
    @ObservationIgnored private var lastSave = Date()
    @ObservationIgnored private var wasPaused = false
    @ObservationIgnored private(set) var tracksApplied = false
    @ObservationIgnored private(set) lazy var tracks = TrackKeeper(model: self)
    @ObservationIgnored private var skipLookup: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var heldFrom: Double?
    @ObservationIgnored private var spaceHeld: Task<Void, Never>?
    @ObservationIgnored private var spaceFast = false
    @ObservationIgnored private(set) var closed = false
    /// The watch party this film is watched in.
    var room: RoomPlayback?
    /// What a channel of a playlist needs besides.
    private(set) var live: LiveSeat?
    @ObservationIgnored var roomClient: RoomClient?
    /// What the viewer, or the room, set. mpv's own may be a little off it while a gap closes.
    var speed = 1.0
    @ObservationIgnored var nudge = 1.0
    /// The title whose own speed was last looked up: its next episode goes on as it is.
    @ObservationIgnored private var speedFor: String?
    @ObservationIgnored private(set) var home: HomeReporter?
    /// mpv's count of files when this one was given its own subtitles.
    @ObservationIgnored private var sidecarsFor = -1
    @ObservationIgnored private var skipTimes: SkipLookup?
    @ObservationIgnored private(set) lazy var sync = SyncSession(self, app: app)

    var state: PlayerState { player.state }
    var seekBack: Double { app?.seekBackSec ?? 10 }
    var seekForward: Double { app?.seekForwardSec ?? 10 }
    var seekShort: Double { app?.prefs.seekShortSec ?? 3 }
    var seekShortForward: Double { app?.prefs.seekShortForwardSec ?? 3 }
    var kid: Bool { app?.active?.kid == true }
    var hotkeys: Keymap { Keymap(settings: app?.settings) }
    var extras: PlayerExtras { PlayerExtras(settings: app?.settings) }
    var appModel: AppModel? { app }

    init(request: PlaybackRequest, app: AppModel) {
        let tuning = MpvTuning(settings: app.settings)
        let kept = PlayerVolume(app.store, most: app.active?.kid == true ? 100 : PlayerExtras(settings: app.settings).volumeMax)
        // What mpv.conf says about them comes after, and stands.
        var start = [("volume", String(Int(kept.percent.rounded()))), ("mute", kept.muted ? "yes" : "no")] + tuning.atStart
        start.append(("volume-max", String(Int(PlayerExtras(settings: app.settings).volumeMax))))
        if let fonts = Bundle.main.resourceURL?.appending(path: "Fonts").path { start.append(("sub-fonts-dir", fonts)) }
        player = Player(PlayerConfiguration(extra: start, asksForTracks: true))
        ownOptions = tuning.ownKeys
        self.request = request
        self.app = app
        picture = PictureModel(player: player, app: app)
        subtitles = SubtitleFinder(app: app)
        sourceList = SourceList(app: app)
        layout = app.playerLayout
    }

    /// Nothing plays: the bars, for the layout editor out of Settings.
    init(posingFor app: AppModel) {
        player = Player(.headless)
        player.state.pose(position: 1342, duration: 6420, chapters: [0, 900, 2400, 5400].map { Chapter($0 * 1000, "") })
        let film = app.home.hero.first
        request = PlaybackRequest(atHome: film ?? TitleRef(id: "", type: "movie", name: "Harbor"), meta: nil, videoId: "")
        self.app = app
        picture = PictureModel(player: player, app: app)
        subtitles = SubtitleFinder(app: app)
        sourceList = SourceList(app: app)
        layout = app.playerLayout
    }

    func start() {
        player.keep(TroubleDesk.shared.playerLog())
        app?.leavePlayer = { [weak self] in self?.close() }
        app?.playerBack = { [weak self] in if self?.tools.closeTop() == false { self?.askToLeave() } }
        app?.restPlayer = { [weak self] in self?.putAway() }
        picture.lighter = { [weak self] in self?.tools.say("sparkles", tr("Smart picture"), tr("Running lighter")) }
        look = SubtitleLook(settings: app?.settings)
        // mpv asks the system for a font by its name.
        if look.font.hasPrefix("custom:") { app?.subtitleFonts.register() }
        rules = TrackRules(settings: app?.settings)
        applyLook()
        player.state.heard = { [console] level, from, text in console.add(level, from, text) }
        player.state.colorsChanged = { [weak self] in self?.showColors() }
        player.state.startsWith = { [weak self] in self?.startTracks($0) }
        seekPictures.model = self
        #if HARBOR_DRIVE
        DevDrive.film = self
        #endif
        party?.player = self
        nowPlaying = NowPlaying(model: self)
        nowPlaying?.start()
        input.start(self)
        if let at = request.startMs, at > 30_000, app?.flag("resumePrompt") == true, party?.joined != true { prompt = .resume(at) }
        live = LiveSeat(self, request)
        load(request)
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.tick()
            }
        }
    }

    /// The brightness HDR is mapped to, in nits, and the wait for the display to settle on it.
    var peak = 0
    var settling: Task<Void, Never>?

    /// `paused`: the film stays as it stood, where only its quality changes.
    func load(_ req: PlaybackRequest, paused: Bool = false) {
        connecting.cancel(); dropAhead()
        let another = req.videoId != request.videoId || req.title.id != request.title.id
        if another { watch.another(); gaveWay = 0; tried = 1; seenOut = false } else { watch.anotherSource() }
        clipChecked = false
        pillGone = false; brokeDown = false; slowPeers = false; reloading = false
        kept = nil
        if another {
            for delay in ["sub-delay", "audio-delay"] { player.set(delay, "0") }
            player.set("ab-loop-a", "no")
            player.set("ab-loop-b", "no")
        }
        cast.anotherFilm()
        endScrobbles()
        request = req
        if let id = req.queueId { lineup?.change { $0.began(id) } }
        cameUp = false
        scrobblers = app?.scrobblers(for: req) ?? []
        home = app?.homeReporter(for: req)
        staysPaused = paused
        seatInRoom()
        // The room must not take the last film's place and length for this one's.
        filesBefore = state.files
        room?.look()
        picturesAsked = false
        folderAsked = false
        seekPictures.close()
        picture.begin(anime: isAnime(id: req.title.id, genres: req.title.genres))
        subtitles.begin(req.isLive || req.fromPlaylist ? nil : req.subtitleFilm, langs: askedLanguages) { [weak self] in self?.wantsOnline = true }
        wantsOnline = false
        segments = []
        met = []
        skipped = SkippedSegments()
        activeSkip = nil
        offered = nil
        plan = nil
        upNextLeftMs = nil
        upNextDismissed = false
        tracksApplied = false; secondByHand = false; secondAsked = nil
        chosenByHand = false
        pickedOnline = nil
        // Settled before the film began: that goes over what was chosen for it another time.
        if let first = req.firstSubtitle {
            chosenByHand = true
            if let app { SubtitleMemory(app.store).forget(req.subtitleFilm.memoryKey) }
            if case .online(let s) = first { use(s) }
        }
        tracks.begin()
        sleptAtEnd = false
        skipLookup?.cancel()
        skipLookup = nil
        if another || skipTimes == nil { skipTimes = req.isLive ? nil : app.flatMap { SkipLookup(SourcesRequest(title: req.title, videoId: req.videoId, episode: req.meta?.videos.first { $0.id == req.videoId }), app: $0) } }
        mended = false; cameBack = false
        askedAt = Date()
        open(attempt: .first, startMs: req.startMs)
        if speedFor != req.title.id {
            speedFor = req.title.id
            let wanted = req.isLive ? 1 : keptSpeed ?? app?.defaultSpeed ?? 1
            if wanted != speed { speed = wanted; applySpeed() }
        }
        lastSave = Date()
        log.info("playing \(req.videoId, privacy: .public) from \(req.startMs ?? 0)")
    }

    // MARK: Opening the source

    /// What mpv was given last; nil while that is still being found out.
    private(set) var opened: OpenedSource?
    var failure: SourceError?
    /// How often this source was asked for again because of its services' own trouble.
    @ObservationIgnored var refusals = 0
    /// How the torrent is doing, while one plays.
    private(set) var swarm: Swarm?
    /// mpv's count of files when this one was asked for: until it goes up, what mpv says is about
    /// the file before.
    private var filesBefore = 0
    @ObservationIgnored private var attempt = SourceAttempt.first
    /// Where it was to go on from the last time it was opened: a try that shows nothing leaves that as the place.
    @ObservationIgnored private var askedFrom: Int?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var watchingSwarm: Task<Void, Never>?
    /// A broken connection has been picked up again once.
    @ObservationIgnored var mended = false
    /// It was stopped for a while, and hasn't broken off since.
    @ObservationIgnored var cameBack = false
    @ObservationIgnored var askedAt = Date()
    @ObservationIgnored private var staysPaused = false
    /// The viewer said yes to mobile data over the month's limit, for as long as the player is open.
    @ObservationIgnored private var mayMobile = false
    /// This film was on the mobile network already when the limit was reached: it is seen to its end.
    @ObservationIgnored private var seenOut = false
    @ObservationIgnored private var wasMobile = false
    /// What was to be asked besides.
    @ObservationIgnored private var askedNext: PlayerPrompt?
    /// Loaded once more because the viewer asked for it.
    @ObservationIgnored private var reloading = false

    @ObservationIgnored private var watch = SteadyWatch()
    /// How many sources that started by themselves were given up for this video.
    private(set) var gaveWay = 0
    /// Sources this film was opened from, the one now included.
    @ObservationIgnored private(set) var tried = 1
    var pill: StreamPill?
    /// The peers have given nothing for a while.
    var slowPeers = false
    @ObservationIgnored var pillGone = false
    /// It failed, and is being tried some other way.
    @ObservationIgnored private(set) var brokeDown = false
    @ObservationIgnored private var clipChecked = false
    /// mpv's count of files when this one was given the larger read-ahead.
    @ObservationIgnored private var steadyFor = -1
    /// What was on when the same file is opened again.
    @ObservationIgnored private var kept: (tracks: StartTracks, text: Track?)?

    /// This file is the one mpv talks about.
    var current: Bool { opened != nil && state.files > filesBefore }
    /// Nothing of this file has been seen yet.
    var awaitingFrame: Bool { !(current && state.started) }

    func open(attempt: SourceAttempt, startMs: Int?) {
        self.attempt = attempt
        askedFrom = startMs
        failure = nil
        opening?.cancel()
        if tracksApplied, current {
            let text = state.subtitleTracks.first(where: \.selected)
            kept = (StartTracks(audio: state.audioTracks.first(where: \.selected)?.number, text: text?.external == true ? nil : text?.number), text?.external == true ? text : nil)
        }
        let before = opened
        opened = nil
        filesBefore = state.files
        guard let opener = app?.extras.opener else { return }
        if asksForMobile {
            // Nothing is fetched before the answer.
            player.stop()
            if let before { opener.release(before) }
            if prompt != .mobile { askedNext = prompt; prompt = .mobile }
            return
        }
        wasMobile = app?.extras.usage.meter.mobile == true
        if let now = connecting.take(request) ?? opener.immediate(request, attempt: attempt) {
            hand(now, startMs: startMs)
            if let before { opener.release(before) }
            return
        }
        // The film before must not play on under the loader.
        player.stop()
        let request = request
        opening = Task { [weak self] in
            do {
                let source = try await opener.open(request, attempt: attempt) { [weak self] in self?.awaitPeers($0) }
                guard let self, !Task.isCancelled else { opener.release(source); return }
                self.hand(source, startMs: startMs)
            } catch is CancellationError {
            } catch {
                guard let self, !Task.isCancelled else { return }
                log.warning("source not opened: \(error.localizedDescription, privacy: .public)")
                if let r = error as? DebridDesk.Refused { self.refused(r, startMs: startMs); return }
                // Nobody had it: the loader says so, with a way to try again.
                if self.swarm != nil, error as? OpenFailure == nil { self.swarm?.phase = .none; return }
                self.failed(status: nil, code: (error as? OpenFailure)?.code)
            }
            if let before { opener.release(before) }
        }
    }

    /// At the month's limit for mobile data the viewer is asked before a film comes over it.
    private var asksForMobile: Bool {
        guard !mayMobile, !seenOut, request.isRemote, let usage = app?.extras.usage, usage.stops == .ask else { return false }
        // A torrent is only known by its hash.
        guard let at = URL(string: request.url), at.host() != nil else { return true }
        return usage.meter.takes(at)
    }

    /// The question about mobile data is answered, or Wi-Fi is back.
    private func goOnAsked() {
        prompt = askedNext; askedNext = nil
        askedAt = Date()
        open(attempt: attempt, startMs: askedFrom)
    }

    /// From Wi-Fi to the mobile network in the middle of a film: asked as at its beginning.
    private func watchMobile() {
        guard prompt == nil, opened != nil, failure == nil, let mobile = app?.extras.usage.meter.mobile else { return }
        let came = mobile && !wasMobile
        wasMobile = mobile
        guard asksForMobile else { return }
        guard came else { seenOut = true; return }
        let place = state.position > 5 && current ? state.positionMs : askedFrom
        if current { save() }
        open(attempt: attempt, startMs: place)
    }

    private func awaitPeers(_ on: Bool) {
        watchingSwarm?.cancel()
        swarm = on ? Swarm() : nil
        guard on else { return }
        // Its files are not even known until a peer says them.
        watchingSwarm = Task { [weak self] in
            try? await Task.sleep(for: .seconds(75))
            guard !Task.isCancelled, let self, self.opened == nil else { return }
            self.swarm?.phase = .none
        }
    }

    func waitForService(_ time: Duration, then: @escaping () -> Void) {
        opening = Task {
            try? await Task.sleep(for: time)
            if !Task.isCancelled { then() }
        }
    }

    private func hand(_ source: OpenedSource, startMs: Int?) {
        opened = source
        refusals = 0
        for (k, v) in StreamSetup.options(source.opening) { player.set(k, v) }
        for (k, v) in extras.toneMapping { player.set(k, v) }
        showColors(again: true)
        // mpv would take every subtitle of the folder, other films' too: a file on the disk is given its own.
        player.set("sub-auto", request.file == nil ? "all" : "no")
        SoundOutputs.shared.lead(player)
        player.command(["af", "set", extras.audioFilters])
        let tuning = MpvTuning(settings: app?.settings)
        for (k, v) in tuning.perFile { player.set(k, v) }
        if let cache = tuning.diskCache, !source.live, let folder = DiskCacheFolder.ready(cache) {
            for (k, v) in MpvTuning.options(cache, folder: folder) { player.set(k, v) }
        } else {
            player.set("cache-on-disk", "no")
        }
        smoothMotion()
        let page = source.live && WebPageChannel.isPage(source.url) ? WebPageChannel.tool() : nil
        if let page { player.command(["change-list", "script-opts", "append", "ytdl_hook-ytdl_path=\(page)"]) }
        if source.live { player.set("ytdl", page == nil ? "no" : "yes") }
        player.count(as: app?.extras.usage.label(request, source))
        player.load(page == nil ? source.url : "ytdl://\(source.url)", start: startMs.map { Double($0) / 1000 }, share: startMs.flatMap { app?.guessedShare(request, at: $0) }, paused: cast.follows || room?.inLobby == true || prompt != nil || staysPaused)
        staysPaused = false
        app?.extras.opener.readWhole(source)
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
                    if self.current, let dur = self.state.durationMs, dur > 0 {
                        opener.reached(torrent, end: self.state.ended || Double(self.atMs) / Double(dur) >= self.app?.point(self.request.title.id) ?? 0.9)
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// A channel again, as it was.
    func reopen() { open(attempt: .again, startMs: nil) }

    /// How much of a torrent is on this Mac, 0 to 1.
    var hereAlready: Double { swarm.map { $0.length > 0 ? min(1, Double($0.downloaded) / Double($0.length)) : 0 } ?? 0 }

    /// The same again some other way, or the card that says what happened.
    private func failed(status: Int?, code: String? = nil) {
        if live?.failed(status) == true { return }
        let place = state.position > 5 && current ? state.positionMs : askedFrom
        let next = attempt.next(local: !request.isRemote, torrent: opened?.torrent != nil || swarm != nil,
                                live: request.isLive, hasEngine: Engine.isBuilt, refused: status)
        if let next {
            log.notice("source failed (\(status ?? -1)), trying once more: \(next.rawValue)")
            brokeDown = true
            open(attempt: next, startMs: place)
        } else if request.auto, !cameUp, giveUp("load-failed") {
        } else {
            askedFrom = place
            failure = SourceError(status: status, host: sourceHost, exhausted: request.auto && !cameUp && gaveWay > 0)
            failure?.said = state.error?.message
            if reloading { tools.tell(tr("Couldn't reload the stream. Try picking another source.")) }
            reloading = false
            if let code, failure?.exhausted == false { failure?.detail = tr(PickTrouble.key(code)) }
            FailedSources.shared.add(request.source?.stream)
            player.stop()
        }
    }

    /// A source the app picked itself, and that doesn't come up, gives way to the next best one.
    func tryAnother() -> Bool {
        guard !request.others.isEmpty else { return false }
        var next = request
        next.take(next.others.removeFirst().parsed)
        log.info("source didn't come up; trying the next")
        app?.noteSource(next)
        tried += 1
        load(next)
        return true
    }

    /// The source is passed over for a while, and the next one tried: five at most, as each may take its time.
    private func giveUp(_ why: String) -> Bool {
        if let s = request.source?.stream { app?.deadSources.mark(s, reason: why) }
        guard gaveWay < 5 else { return false }
        gaveWay += 1
        return tryAnother()
    }

    /// The same for one that only takes long, when the profile asks for it.
    private func giveWayIfSlow() {
        guard request.auto, !cameUp, !request.others.isEmpty, gaveWay < 5, app?.flag("autoNextStreamOnStall") == true else { return }
        let limit = min(max(app?.setting("autoNextStreamOnStallSec")?.looseDouble ?? 10, 5), 120)
        if Date().timeIntervalSince(askedAt) > limit { _ = giveUp("load-failed") }
    }

    /// A clip that stands in for the film, where the app picked the source itself: the next one.
    private func passOverPlaceholder() {
        guard !clipChecked, request.auto, !request.fromPlaylist, !request.isLive, state.started, !state.paused, let dur = state.duration, dur > 0 else { return }
        clipChecked = true
        guard URL(string: request.url)?.pathExtension.lowercased() != "m3u8",
              PlaceholderClip.standsIn(durationSec: dur, runtimeMinutes: request.meta?.runtimeMinutes, anime: request.title.id.hasPrefix("kitsu:") || request.title.id.hasPrefix("mal:"),
                                       bytes: request.source?.size) else { return }
        log.notice("a clip of \(Int(dur)) s in place of the film")
        app?.dropHistory(request)
        let next = giveUp("stub_\(Int(dur.rounded()))s")
        if next { return tools.tell(tr("Last source wasn't actually cached on your debrid yet. Trying another.")) }
        failure = SourceError(placeholder: true)
        player.stop()
    }

    /// Sound and no picture, where the app picked the source itself: the next one.
    private func passOverDark() {
        guard request.auto, !request.isLive, request.isRemote, !cast.active, state.started else { return }
        // Nobody sees it: judged from when somebody does.
        guard !soundAlone else { return watch.anotherSource() }
        let dark = watch.isDark(picture: (state.videoWidth ?? 0) > 0 && (state.videoHeight ?? 0) > 0, playing: !state.paused && !state.ended && !state.buffering, peers: opened?.torrent != nil, now: now())
        if dark, gaveWay < 5, tryAnother() { log.notice("sound without a picture"); gaveWay += 1 }
    }

    /// Goes on while the Mac sleeps.
    private static let begun = ContinuousClock.now
    static var clock: Double { let d = begun.duration(to: .now).components; return Double(d.seconds) + Double(d.attoseconds) / 1e18 }

    @ObservationIgnored var now: () -> Double = { PlayerModel.clock }

    /// The same source once more, where it was.
    func reconnect() {
        guard current, request.isRemote, failure == nil, !state.ended, !cast.active, (state.duration ?? 0) > 0 || state.position > 0 else { return }
        log.notice("the Mac slept; connecting again")
        staysPaused = state.paused
        askedAt = Date()
        let place = !request.isLive && state.position > 1 ? state.positionMs : nil, attempt = attempt == .first ? .again : attempt
        opening?.cancel()
        opening = Task { [weak self] in
            await Online.wait(.seconds(15))
            guard !Task.isCancelled else { return }
            self?.open(attempt: attempt, startMs: place)
        }
    }

    /// Before the file's first sound and picture: in the viewer's languages, or as it stood where the same file is opened again.
    private func startTracks(_ tracks: [Track]) -> StartTracks {
        if let kept {
            func there(_ kind: Track.Kind, _ n: Int?) -> Int? { n.flatMap { n in tracks.contains { $0.kind == kind && $0.number == n } ? n : nil } }
            return StartTracks(audio: there(.audio, kept.tracks.audio), text: there(.sub, kept.tracks.text))
        }
        let pick = firstTracks(tracks)
        return StartTracks(audio: pick.audio?.number, text: pick.text?.number)
    }

    /// The picture is there: more is read ahead from now on, and a subtitle from outside that was on is put back.
    private func settleIn() {
        guard state.started, steadyFor != state.files, let opened else { return }
        steadyFor = state.files
        if !opened.live, !MpvTuning(settings: app?.settings).ownsBuffer {
            for (k, v) in StreamSetup.steady(highBitrate: opened.highBitrate) { player.set(k, v) }
        }
        if let text = kept?.text, let file = text.externalFilename, request.isRemote, home == nil, !state.subtitleTracks.contains(where: { $0.externalFilename == file }) { player.addSubtitle(file, title: text.title, lang: text.lang) }
        kept = nil
    }

    /// 45 seconds without a word from the source: said, though mpv may go on trying under the card.
    private func giveUpIfSilent() {
        guard awaitingFrame, failure == nil, let opened, opened.torrent == nil, !request.isLive, request.isRemote, state.duration == nil,
              !StreamSetup.isLocalNetwork(request.url), Date().timeIntervalSince(askedAt) > 45 else {
            // It came after all. Any other failure stays: a source that was stopped still counts as started.
            if failure?.silent == true, current, state.started { failure = nil }
            return
        }
        var late = SourceError(status: 0, host: sourceHost)
        late.silent = true
        failure = late
    }

    func retry() {
        askedAt = Date()
        pillGone = false; brokeDown = false
        swarm = nil
        open(attempt: .first, startMs: state.position > 5 ? state.positionMs : askedFrom)
    }

    /// The same source once more, at the place it is at; a film that stood still stays so (player.tsx reloadSource).
    func reload() {
        guard current || failure != nil else { return }
        reloading = true
        tools.tell(tr("Reloading the stream…"))
        staysPaused = resting && state.started && failure == nil
        let place = request.isLive ? nil : state.position > 5 ? state.positionMs : failure == nil ? nil : askedFrom
        askedAt = Date()
        pillGone = false; brokeDown = false
        swarm = nil
        open(attempt: request.isLive ? .again : .first, startMs: place)
    }

    /// Whose server the source is on, for the card that says it failed.
    private var sourceHost: String? {
        guard request.isRemote, swarm == nil, opened?.torrent == nil else { return nil }
        return SourceTrouble.host(opened?.proxy == nil ? opened?.url : nil) ?? SourceTrouble.host(request.url)
    }

    /// The list of sources, with the player gone from over it: laid down first, so that it is there to fade to.
    func chooseSource() {
        guard !closed, let app else { return }
        app.chooseSource(for: request)
        Task { try? await Task.sleep(for: .milliseconds(50)); close() }
    }

    // MARK: The tick

    private func tick() {
        guard !closed else { return }
        if prompt == .mobile {
            // However long the question stands, the source isn't slow for it.
            askedAt = Date()
            if !asksForMobile { goOnAsked() }
        }
        watchMobile()
        if watch.slept(now: now()) { woke() }
        seatInRoom()
        room?.look()
        giveWayIfSlow()
        lookAtPill(waited: Date().timeIntervalSince(askedAt))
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
        live?.tick()
        if state.ended, live?.ended() == true { return }
        let pos = atMs
        let dur = state.durationMs ?? 0
        if !cameUp, state.started { cameUp = true }
        if state.started { reloading = false }
        settleIn()
        passOverPlaceholder()
        guard self.current else { return }
        passOverDark()
        guard self.current else { return }
        if state.started, !state.paused { watch.began(at: Double(pos) / 1000, of: state.duration, watched: app?.point(request.title.id)) }
        if state.started, sidecarsFor != state.files {
            sidecarsFor = state.files
            if home?.addSubtitles(to: player) == true { Task { try? await Task.sleep(for: .milliseconds(900)); if !chosenByHand, sync.choice == nil { tracksApplied = false } } }
        }
        if !tracksApplied, !state.tracks.isEmpty { applyTracks(); placeSubtitles() }
        keepSecond()
        sync.tick()
        tracks.tick()
        lookByFile()
        // Not before it is known what the viewer chose for this film; a short one keeps no choice.
        if wantsOnline, tracksApplied, !state.loading, let d = state.duration, sync.hasLooked || d < 60 { wantsOnline = false; pickOnline() }
        picture.draw()
        nowPlaying?.tick()
        if state.started { openPictures(); openFolder() }
        if sleep.due(Date()) {
            sleep = .off
            rest()
            tools.say("moon.fill", tr("Sleep timer"), tr("Paused"))
        }
        if shownCodec != placedCodec { placedCodec = shownCodec; placeSubtitles() }
        if skipLookup == nil, dur > 0, !state.loading { lookUpSkips(durationMs: dur) }

        // Skips: the button while a segment plays, or the skip itself when the profile asks for it.
        let settings = app?.skipSettings ?? SkipSettings()
        let current = activeSegment(segments, positionMs: pos).flatMap { worthSkipping($0, positionMs: pos, offered: offered?.key == $0.key) ? $0 : nil }
        // Who follows a host has its skips too.
        if let s = current, !follows, !cardStandsFor(s, plan: plan) {
            if !met.contains(s) { met.append(s) }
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
                    hasNext: hasNext, autoPlay: app?.autoPlayNext ?? true, autoSkipOutro: settings.autoOutro)
            }
            // The sleep timer ends the evening here: nothing is offered after it.
            if let plan, sleep != .episodes(1), upNextDue(plan, positionMs: pos, durationMs: dur), !upNextDismissed {
                upNextLeftMs = HarborKit.upNextLeftMs(plan, positionMs: pos, durationMs: dur) ?? -1
                if let left = upNextLeftMs, left == 0, !resting { goOn() }
            } else {
                upNextLeftMs = nil
                if let plan, pos < plan.showAtMs { upNextDismissed = false }
            }
        }

        lookAhead(pos, dur)

        // Saves: on pause, and while playing every half minute to Stremio, every minute to the vault.
        if resting != wasPaused {
            wasPaused = resting
            if resting { save() }
        }
        if !resting, dur > 0, !state.loading {
            app?.watching.playing(request, pos, dur)
            if Date().timeIntervalSince(lastSave) >= (app?.privateWatching == false ? 30 : 60) { save() }
        }
        if cameUp, dur > 0, !state.loading {
            home?.tick(pos, dur, paused: resting, ended: state.ended && !cast.active)
            for i in scrobblers.indices { if resting { scrobblers[i].paused(pos, dur) } else { scrobblers[i].playing(pos, dur) } }
        }

        // One that broke off is mended first.
        let broke = state.ended && request.isRemote && !request.isLive && !mended && endedEarly(positionSec: state.position, durationSec: state.duration, cameBack: cameBack)
        if !broke, !sleptAtEnd, end.look(self) { return }
        guard !closed else { return }
        if state.ended, !cast.active, !startingNext, !sleptAtEnd, prompt == nil {
            // Well before the end the connection broke: picked up again where it stopped, once.
            if broke {
                mended = true; cameBack = false
                open(attempt: .again, startMs: pos)
                return
            }
            let then = atEnd
            if then == .stay || sleep.episodeEnded() { sleptAtEnd = true; controlsShown = true; return }
            // The host goes on to something, or out; till then the last picture stays.
            if follows { controlsShown = true; return }
            if then == .next { goOn() } else { close() }
        }

        // The controls go away by themselves only while the film runs, and here: a television's stay.
        if cast.onScreen, !controlsShown { controlsShown = true }
        letControlsGo(at: Date())
    }

    func letControlsGo(at now: Date) {
        input.tick(self, at: now)
        // An open menu hangs from them.
        if PanelDesk.hasKeys { lastActivity = now }
        if controlsShown, controlsMayGo, now.timeIntervalSince(lastActivity) > PlayerInput.controlsStay(paused: state.paused) { controlsShown = false }
    }

    /// A film ended with the sleep timer on, or nothing follows it by itself; it stays on its last picture.
    @ObservationIgnored private var sleptAtEnd = false
    @ObservationIgnored private var picturesAsked = false
    @ObservationIgnored private var folderAsked = false

    /// Pictures for the seek bar, once the film has a lead: they open it a second time.
    private func openPictures() {
        guard !picturesAsked, extras.seekPictures, !request.isLive, let opened, let length = state.duration, length > 0 else { return }
        seekPictures.recall(request, duration: length)
        let local = !opened.url.hasPrefix("http") || opened.torrent != nil
        guard local || state.bufferedAhead >= 5, let app, let camera = app.extras.camera(for: opened, use: app.extras.usage.label(request, opened).use) else { return }
        picturesAsked = true
        seekPictures.open(opened, camera: camera)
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
            let on = wanted && !self.textOff && !self.chosenByHand && self.sync.choice == nil && !(embedded && self.extras.embeddedFirst)
            self.player.addSubtitle(best.path, select: on, title: best.name, lang: best.lang)
            if on { self.tools.tell(tr("Loaded {name}", ["name": best.name]), for: 3) }
        }
    }

    /// The button for a segment, until it is put away or its time is over.
    private func offer(_ s: SkipSegment?, hideAfter: Int) {
        if let s {
            if offered?.key != s.key { offered = (s.key, false); skipClock = HideClock(seconds: hideAfter, now: Date()) }
            if skipClock?.over(Date()) == true { offered?.away = true }
        } else {
            offered = nil
        }
        let wanted = offered?.away == true ? nil : s
        if activeSkip != wanted { activeSkip = wanted }
    }

    /// The pointer is on the button: its time waits.
    func holdSkip(_ on: Bool) { skipClock?.hold(on, now: Date()) }

    /// The X on the skip button.
    func dismissSkip() {
        offered?.away = true
        activeSkip = nil
    }

    func activity() {
        lastActivity = Date()
        unattended = 0
        // The small window has its own.
        if !controlsShown, !end.on, !pip.on { controlsShown = true }
    }

    var controlsMayGo: Bool {
        // The Skip button stands lower without them: it would slip from under the pointer that holds it.
        !inLobby && scrubbing == nil && !tools.holdsControls && !cast.onScreen && !tools.askLeave && upNextLeftMs == nil && !PanelDesk.hasKeys && skipClock?.held != true
    }

    /// The film goes on after a click: the controls are only a second longer up.
    func controlsGoSoon() { lastActivity = Date().addingTimeInterval(-0.8) }

    // MARK: Subtitles

    private var look = SubtitleLook()
    var subtitleLook: SubtitleLook { look }

    /// A change to how the subtitles look, seen at once and kept for every film.
    func changeLook(_ changes: [String: JSON]) {
        app?.change(changes.mapValues { $0 })
        look = SubtitleLook(settings: app?.settings)
        if changes["subFontFamily"] != nil { app?.subtitleFonts.register() }
        applyLook()
        placeSubtitles()
    }

    private func applyLook() {
        for (name, value) in look.properties where !ownOptions.contains(name) { player.set(name, value) }
        if subtitleShrink != 1 { scaleSubtitles() }
        fitNotes(to: state.subtitleTracks.first(where: \.selected))
    }

    /// Smaller than wanted while a phone's controls leave no room for them.
    @ObservationIgnored var subtitleShrink = 1.0 { didSet { if subtitleShrink != oldValue { scaleSubtitles() } } }
    private func scaleSubtitles() { if !ownOptions.contains("sub-scale") { player.set("sub-scale", look.scale(by: subtitleShrink)) } }

    @ObservationIgnored private var subtitlePos: Double? { didSet { if let p = subtitlePos, p != footPos { footPos = p } } }
    private var footPos = 100.0
    @ObservationIgnored private var placedCodec: String?
    private var shownCodec: String? { state.subtitleTracks.first(where: \.selected)?.codec }
    @ObservationIgnored private var gliding: Task<Void, Never>?
    /// How much of the window, from the bottom, the controls cover; the player's view measures it.
    @ObservationIgnored var coverShare = 0.0 { didSet { if coverShare != oldValue { placeSubtitles() } } }

    /// How high they reach at either side, for what stands over them there.
    var bars = BarHeights()

    /// The same for a card that stands without them (the phone's Up Next).
    @ObservationIgnored var cardShare = 0.0 { didSet { if cardShare != oldValue { placeSubtitles() } } }

    /// Moves the subtitles clear of the controls, and back down when those go.
    func placeSubtitles() {
        let share = max(controlsShown ? coverShare : 0, cardShare)
        gliding?.cancel()
        gliding = Task {
            var room = await area()
            let bars = look.usesBars(track: shownCodec)
            guard !Task.isCancelled else { return }
            if bars != subtitlesInBars {
                subtitlesInBars = bars
                for p in ["sub-use-margins", "sub-ass-force-margins"] where !ownOptions.contains(p) { player.set(p, bars ? "yes" : "no") }
            }
            if bars { room?.top = 0; room?.bottom = 0 }
            if let room, room.height > 0 {
                let now = (foot: max(0, room.bottom) / room.height, height: (room.height - max(0, room.top) - max(0, room.bottom)) / room.height)
                if now != subtitleRoom { subtitleRoom = now }
            }
            let to = look.position(coverShare: share, area: room, styled: styledSubtitle)
            guard to != subtitlePos else { return }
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

    @ObservationIgnored private var subtitlesInBars: Bool?
    /// Where subtitles may stand, as shares of the window: what is left free under them, and how high the rest is.
    private var subtitleRoom = (foot: 0.0, height: 1.0)
    /// How far up from the foot of the window the main line stands, 0 to 1.
    var mainLineFoot: Double { let up = max(0, 1 - footPos / 100); return subtitleRoom.foot + up * subtitleRoom.height + (1 - up) * look.marginY / 720 }
    /// The same without the controls.
    var lineFootAtRest: Double { let up = styledSubtitle ? 0 : look.marginY / 100; return subtitleRoom.foot + up * subtitleRoom.height + (1 - up) * look.marginY / 720 }
    var secondOnTop: Bool { rules.secondOnTop }
    var secondScale: Double { rules.secondScale }
    /// mpv draws the second line only where this app can't: in the small window.
    func showSecondByPlayer() {
        guard !ownOptions.contains("secondary-sub-visibility") else { return }
        player.set("secondary-sub-visibility", pip.drawsSecond && (!pip.on || app?.settings?["subShowInPip"]?.bool != false) ? "yes" : "no")
    }

    /// It keeps a layout of its own, which "Use my style" puts aside.
    var styledSubtitle: Bool {
        !["force", "strip"].contains(look.own) && ["ass", "ssa"].contains(shownCodec ?? "")
    }

    private func area() async -> SubtitleLook.Area? {
        guard let h = await player.property("osd-dimensions/h").flatMap(Double.init) else { return nil }
        let top = await player.property("osd-dimensions/mt").flatMap(Double.init) ?? 0
        let bottom = await player.property("osd-dimensions/mb").flatMap(Double.init) ?? 0
        return .init(height: h, top: top, bottom: bottom)
    }

    // MARK: Skips

    private func lookUpSkips(durationMs: Int) {
        let times = SkipLookup.segments(skipTimes, videoId: request.videoId, durationMs: durationMs) { [weak self] in
            // The file's own chapters arrive with it; give mpv a moment to list them.
            let listed = await self?.state.chapters ?? []
            if !listed.isEmpty { return Chapters.skips(listed, durationMs: durationMs) }
            try? await Task.sleep(for: .milliseconds(600))
            return Chapters.skips(await self?.state.chapters ?? [], durationMs: durationMs)
        }
        skipLookup = Task { [weak self] in
            for await merged in times { if let self { segments = keeping(met, in: merged) } }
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

    /// What was to come next is called off: the film stays, also on its last picture.
    func cancelStart() {
        guard starting != nil else { return }
        startWork?.cancel()
        starting = nil; startingVideo = nil
        upNextDismissed = true
        if state.ended { sleptAtEnd = true; controlsShown = true }
    }

    var atEnd: FilmEnd { FilmEnd.of(durationSec: state.duration, hasNext: hasNext, autoPlay: app?.autoPlayNext ?? true, queued: request.queueId != nil, nearEnd: watch.nearEnd ?? false) }

    /// Nobody has touched a thing for as many episodes as the profile allows.
    var asksIfWatched: Bool {
        guard let app, app.flag("stillWatching"), room?.inRoom != true else { return false }
        return unattended + 1 >= max(app.setting("stillWatchingAfter")?.looseInt ?? 3, 1)
    }

    /// The next episode by itself, unless nobody has touched a thing for as many as the profile allows.
    private func goOn() {
        guard prompt == nil, !startingNext else { return }
        if asksIfWatched {
            rest()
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

    /// The first choice of a question, or its other one.
    /// The time to carry on from; nil while the film's length has to be known for it.
    func resumeMs(_ ms: Int) -> Int? {
        guard let share = app?.guessedShare(request, at: ms) else { return ms }
        return (current ? state.durationMs : nil).flatMap { $0 > 0 ? Int(share * Double($0)) : nil }
    }

    func resumeWords(_ ms: Int) -> String {
        resumeMs(ms).map { tr("Resume from {time}", ["time": clockText(Double($0) / 1000)]) } ?? tr("Resume")
    }

    func answer(_ yes: Bool) {
        guard let asked = prompt else { return }
        prompt = nil
        activity()
        switch asked {
        case .resume:
            if !yes { go(to: 0) }
            run()
        case .stillWatching:
            if yes { playNext(); run() } else { close() }
        case .mobile:
            guard yes else { return close() }
            mayMobile = true
            goOnAsked()
        }
    }

    // MARK: The window put away

    /// The window is closed: the film waits in it, unless it is still to be seen elsewhere.
    private func putAway() {
        guard !closed, !pip.on, !cast.active else { return }
        if !resting { rest() }
        save()
    }

    // MARK: Trakt and Simkl

    /// The end of this playback for them: the film ended, or something else begins.
    private func endScrobbles() {
        let dur = state.durationMs ?? 0, pos = state.ended && !cast.active ? dur : atMs
        if dur > 0 { for i in scrobblers.indices { scrobblers[i].finished(pos, dur) } }
        scrobblers = []
        home?.left(pos, dur)
        home = nil
    }

    /// What the picture and the sound are, when the profile wants it under the title.
    var badges: [QualityMark] {
        guard cameUp, app?.flag("showQualityInfo") == true else { return [] }
        let sound = state.audioTracks.first(where: \.selected)
        return QualityMark.playing(width: state.videoWidth ?? 0, height: state.videoHeight ?? 0, gamma: state.gamma, codec: sound?.codec, channels: sound?.channels, source: request.source)
    }

    // MARK: Tracks

    var trackPlan: TrackPlan {
        guard let app else { return HarborKit.trackPlan(.fallback(), show: nil, anime: false) }
        return HarborKit.trackPlan(app.trackDefaults, show: showTracks, anime: isAnime(id: request.title.id, genres: request.title.genres), original: tracks.original)
    }

    /// What was last chosen for this title.
    var showTracks: ShowTracks? {
        guard let app, let id = app.active?.syncId else { return nil }
        return TrackMemory(app.store).get(profile: id, show: request.title.id)
    }

    /// The speed last picked for this title.
    private var keptSpeed: Double? { showTracks?.speed }

    /// The languages subtitles are wanted in, best first.
    var textLanguages: [String] { trackPlan.text }
    var textOff: Bool { trackPlan.textOff }

    /// The sound once more, where more is known of the title than when it began.
    func pickSound() {
        if let pick = firstTracks(state.tracks).audio, !pick.selected { player.select(.audio, number: pick.number) }
    }

    /// The profile's languages, as the Mac picks them: audio first, then subtitles unless they start off.
    private func applyTracks() {
        tracksApplied = true
        let subs = state.subtitleTracks, pick = firstTracks(state.tracks)
        if let audio = pick.audio, !audio.selected { player.select(.audio, number: audio.number) }
        tracks.soundReady()
        if let text = pick.text { if !text.selected { player.select(.sub, number: text.number) } }
        // One settled before the film comes by itself; the film's own must not show till then.
        else if request.firstSubtitle != nil { if let now = subs.first(where: \.selected), !now.external { player.select(.sub, number: nil) } }
        else if textOff || pick.native { if subs.contains(where: \.selected) { player.select(.sub, number: nil) } }
        else { wantsOnline = true }
        onlyForced = pick.native
    }

    /// The second line in the language asked for, which may come later than the film or give way to the main one (use-secondary-sub.ts).
    private func keepSecond() {
        guard tracksApplied, !secondByHand, let lang = rules.secondLanguage else { return }
        let subs = state.subtitleTracks
        let t = subs.first { !$0.selected && langKey($0.lang) == lang && !$0.forced && !TrackRules.isPicture(codec: $0.codec) }
        if t?.number == subs.first(where: \.second)?.number { secondAsked = t?.number }
        guard t?.number != secondAsked else { return }
        secondAsked = t?.number
        second(t)
    }
    @ObservationIgnored var secondByHand = false
    @ObservationIgnored private var secondAsked: Int?

    /// The film is heard in a language subtitles are wanted in: none are looked for.
    @ObservationIgnored private(set) var onlyForced = false
    /// Something online is to be picked, once the film is known well enough.
    @ObservationIgnored private var wantsOnline = false
    @ObservationIgnored var pickingOnline = false

    /// The subtitle that was found online and picked by itself; a file.
    @ObservationIgnored var pickedOnline: String?

    /// Notes for the hard of hearing are only taken out where they can be told from what is said.
    func fitNotes(to t: Track?) {
        guard !ownOptions.contains("sub-filter-sdh") else { return }
        player.set("sub-filter-sdh", look.hidesNotes(lang: t?.lang, forced: t.map { TrackChoice.isForced($0.facts) } ?? false) ? "yes" : "no")
    }

    /// The viewer picked a subtitle, or none, for this film.
    @ObservationIgnored var chosenByHand = false
    /// Counts what the viewer picks: a file that comes later than the next pick stays out.
    @ObservationIgnored var picks = 0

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
        speed = min(max(s, 0.1), 4)
        applySpeed()
        guard let app, let id = app.active?.syncId, !request.isLive else { return }
        TrackMemory(app.store).put(profile: id, show: request.title.id) { [speed] in var t = $0; t.speed = speed; return t }
    }

    /// Whether a button held on the picture is about the film.
    var takesHold: Bool { tools.clear && !tools.drawing && !tools.locked && !pip.on && !end.on && live?.covers != true && prompt == nil && failure == nil }

    /// Double speed for as long as something is held (hold-speed.ts). False when it isn't to be had.
    @discardableResult func hold(_ on: Bool) -> Bool {
        if !on {
            guard let base = tools.held.flatMap({ _ in heldFrom }) else { return false }
            heldFrom = nil
            tools.set { tools.held = nil }
            speed = base
            applySpeed()
            return true
        }
        // In a watch party the speed is the room's.
        guard heldFrom == nil, !state.paused, !awaitingFrame, !cast.active, !follows, room?.inLobby != true else { return false }
        heldFrom = speed
        speed = max(2, speed)
        applySpeed()
        tools.set { tools.held = speed }
        return true
    }

    /// Space held past 350 ms plays at double speed until let go.
    func spaceDown() {
        guard spaceHeld == nil else { return }
        if follows || room?.inLobby == true { pauseByKey(); return }
        spaceHeld = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled, let self, self.hold(true) { self.spaceFast = true }
        }
    }

    func spaceUp() {
        guard let held = spaceHeld else { return }
        spaceHeld = nil
        held.cancel()
        if spaceFast { spaceFast = false; hold(false) } else { pauseByKey() }
    }

    private func pauseByKey() {
        togglePause()
        if app?.flag("keyboardPauseShowsControls") ?? true { activity() } else { controlsShown = false }
    }

    private var store: any Store { app?.store ?? MemoryStore() }

    func setMuted(_ on: Bool) {
        if cast.holdsSound(trKey("video.cast.volume")) { return }
        player.setMuted(on)
        PlayerVolume(percent: state.volume, muted: on).keep(in: store)
    }

    func setVolume(_ v: Double) {
        if cast.holdsSound(trKey("video.cast.volume")) { return }
        let to = min(max(v, 0), extras.volumeMax)
        player.setVolume(to)
        if state.muted, v > 0 { player.setMuted(false) }
        PlayerVolume(percent: to, muted: state.muted && v <= 0).keep(in: store)
    }

    func volume(by delta: Double) {
        setVolume(state.volume + delta)
        sayVolume()
    }

    /// Scrolling over the film is its volume, unless something else is up.
    var takesWheel: Bool { tools.clear && !tools.drawing && !tools.locked && !pip.on && !end.on && live?.covers != true && prompt == nil && failure == nil && !awaitingFrame }

    func sayVolume() { if extras.volumeCard { tools.sayVolume() } }

    func togglePause() {
        _ = resting ? run() : rest()
    }

    func save(closing: Bool = false) {
        // A placeholder clip is not the film: nothing is kept of it.
        guard let app, let dur = state.durationMs, dur > 0, !PlaceholderClip.tooShort(state.duration) else { return }
        lastSave = Date()
        let ended = state.ended
        app.saveProgress(request, offsetMs: ended && !cast.active ? dur : atMs, durationMs: dur, resting: closing || resting || ended)
        if !ended, !cast.active, !closing { Task { [request, atMs, player] in await app.frames.take(request, atMs: atMs, of: dur, model: app, player: player, closing: false) } }
    }

    func close() {
        guard !closed else { return }
        finishQueued()
        save(closing: true)
        let left = state.ended || cast.active || PlaceholderClip.tooShort(state.duration) ? nil : state.durationMs.map { (atMs, $0) }
        endScrobbles()
        live?.end()
        room?.end(movingOn: party?.isMovingOn ?? false)
        party?.closed()
        closed = true
        ticking?.cancel()
        skipLookup?.cancel()
        opening?.cancel()
        connecting.cancel()
        startWork?.cancel(); dropAhead()
        watchingSwarm?.cancel()
        input.stop()
        nowPlaying?.stop()
        pip.end()
        capture.dropGif()
        seekPictures.close()
        subtitles.stop()
        sync.close()
        picture.stop()
        let player = player, opener = app?.extras.opener, source = opened
        // Its picture runs on under the page that comes in, without its sound; what the viewer had set stays.
        player.setMuted(true)
        let gone = ContinuousClock.now + .milliseconds(380)
        Task { [cast, app, request] in
            await cast.end()
            if let left, let app { await app.frames.take(request, atMs: left.0, of: left.1, model: app, player: player, closing: true) }
            try? await Task.sleep(until: gone)
            await player.shutdown()
            if let source { opener?.release(source) }
        }
        app?.leavePlayer = nil
        app?.playerBack = nil
        app?.restPlayer = nil
        app?.watching.ended()
        app?.closePlayer()
    }
}

/// What the player asks over the picture before it goes on.
enum PlayerPrompt: Equatable {
    /// Where the video was left, in milliseconds.
    case resume(Int)
    case stillWatching(until: Date)
    /// The month's limit for mobile data is reached.
    case mobile
}

/// How far up the player's lower bars reach: the title stands at the left, the marks at the right.
struct BarHeights: Equatable {
    var left: CGFloat = 0, right: CGFloat = 0
}
