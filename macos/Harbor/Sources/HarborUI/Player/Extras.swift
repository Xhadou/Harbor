import Foundation
import HarborEngine
import HarborKit
import Observation

/// What goes on around playback and outlives one film. Everything here starts when it is first
/// needed: a launch that plays nothing pays for none of it.
@MainActor
@Observable
final class Extras {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored private(set) lazy var opener = SourceOpener(extras: self)
    /// The list of downloads is read when something first asks about it.
    @ObservationIgnored private(set) lazy var downloads = DownloadCenter(extras: self)
    @ObservationIgnored private(set) lazy var autoDownloads = AutoDownloadDesk(app: app)
    @ObservationIgnored private(set) lazy var lineup = QueueDesk(app: app)
    @ObservationIgnored private(set) lazy var continued = ContinueFacts(app: app)
    @ObservationIgnored private(set) lazy var taste = TasteDesk(app: app)
    @ObservationIgnored private(set) lazy var later = LaterHome(app: app)
    @ObservationIgnored private(set) lazy var homeMore = HomeMore(app: app)
    @ObservationIgnored private(set) lazy var hero = HeroDesk(app: app)
    @ObservationIgnored private(set) lazy var voyage = VoyageDesk(app: app)
    @ObservationIgnored private(set) lazy var ahead = NextAheadDesk(app: app)
    @ObservationIgnored private(set) lazy var debrids = DebridCenter(app: app)
    @ObservationIgnored private(set) lazy var advisories = AdvisoryDesk(app: app)
    @ObservationIgnored private(set) lazy var trailers = TrailerDesk(app: app)
    @ObservationIgnored private(set) lazy var reminders = ReminderDesk(app: app)
    @ObservationIgnored private(set) lazy var alerts = AlertDesk(app: app)
    @ObservationIgnored private(set) lazy var notices = NoticeDesk(app: app)
    @ObservationIgnored private(set) lazy var greetings = GreetingDesk(app: app)
    @ObservationIgnored private(set) lazy var identity = IdentityDesk(app: app)
    @ObservationIgnored private(set) lazy var recoveryKeys = RecoveryKeys(store: app.store) { [unowned app] in app.harbor.accountId }
    @ObservationIgnored private(set) lazy var discord = DiscordDesk(app: app)
    @ObservationIgnored private(set) lazy var party = Party(app: app)
    @ObservationIgnored private(set) lazy var shaders = ShaderDesk(app: app)
    /// Live TV of the profile that is in, read when something first asks about it.
    var live: LiveModel? { liveDesk.model }
    @ObservationIgnored private(set) lazy var liveDesk = LiveDesk(app: app)
    @ObservationIgnored private(set) lazy var sports = SportsDesk(app: app)
    @ObservationIgnored private(set) lazy var addons = AddonDesk(app: app)
    @ObservationIgnored private(set) lazy var catalogues = CatalogueDesk(app: app)
    @ObservationIgnored private(set) lazy var groups = GroupDesk(app: app)
    @ObservationIgnored private(set) lazy var social = SocialDesk(app: app)
    /// PublicMetaDB and Letterboxd.
    @ObservationIgnored private(set) lazy var sites = SiteDesk(app: app)
    /// What the trackers have as watched, and the anime lists kept at what is watched here.
    @ObservationIgnored private(set) lazy var lists = ListsDesk(app: app)
    @ObservationIgnored private(set) lazy var trackerRows = TrackerRows(app: app)
    /// What was fetched and sent, and what takes room.
    @ObservationIgnored lazy var usage = UsageDesk(app: app)
    @ObservationIgnored lazy var storage = StorageDesk(app: app)
    let sleep = SleepDesk()
    /// Bumped when the player's layout was changed outside the player.
    var layoutChanged = 0
    /// The layout editor out of Settings, and what it grew from.
    var layoutStage: LayoutStage.Opened?
    @ObservationIgnored private var torrentsOn: Bool?
    @ObservationIgnored private var warmed = false

    init(app: AppModel) { self.app = app }

    /// Who takes the seek bar's pictures of this film.
    func camera(for source: OpenedSource, use: Meter.Use?) -> (any FilmCamera)? {
        // The engine starts only for a film that needs it: the first one's pictures mostly don't.
        KeyCamera(source.url, headers: source.headers, for: use) { [weak self] in await self?.engineCamera(source) }
    }

    private func engineCamera(_ source: OpenedSource) -> (any FilmCamera)? { engine().map { EngineCamera(source, engine: $0) } }

    /// The Rust helpers, started on first use; nil in a build without them.
    func engine() -> Engine? {
        let engine = Engine.shared
        if engine.isRunning { return engine }
        guard Engine.isBuilt else { return nil }
        let rules = TorrentRules(settings: app.settings)
        var c = Engine.Configuration(
            dataDirectory: AppPaths.support.appending(path: "engine"),
            cacheDirectory: AppPaths.caches.appending(path: "engine"),
            downloadDirectory: AppPaths.downloads)
        c.torrentsEnabled = rules.local
        c.deferTorrents = true
        // Test runs stay on this Mac: no tracker, DHT, port mapping or fetch of the engine's own.
        c.isolated = app.environment["HARBOR_DEV_ISOLATED"] != nil
        do {
            try engine.start(c)
            torrentsOn = rules.local
            log.info("engine started")
            Self.clearLeftovers()
            return engine
        } catch {
            log.error("engine did not start: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Preview players whose Loaf crashed or was ended by force wait for it for ever. Their parent
    /// is launchd by then: one that belongs to a running Loaf is left alone.
    private nonisolated static func clearLeftovers() {
        DispatchQueue.global(qos: .utility).async {
            let sweep = Process()
            sweep.executableURL = URL(filePath: "/usr/bin/pkill")
            sweep.arguments = ["-P", "1", "-U", String(getuid()), "-f", "input-ipc-server=.*/harbor-thumbs-"]
            sweep.standardOutput = nil
            sweep.standardError = nil
            try? sweep.run()
        }
    }

    /// The engine up a moment after launch, so the first film from peers finds them sooner; only for
    /// a profile that has them on and didn't ask for it to wait (deferTorrentEngine).
    func warmTorrents() {
        guard !warmed else { return }
        warmed = true
        Task {
            try? await Task.sleep(for: .seconds(8))
            guard app.phase == .main, TorrentRules(settings: app.settings).local, !app.flag("deferTorrentEngine"),
                  let torrents = try? await torrents(), (try? await torrents.status())?.ready == false else { return }
            _ = try? await torrents.restart()
        }
    }

    /// The torrent engine set as the profile's settings have it now.
    func torrents(evenIfOff: Bool = false) async throws -> TorrentEngine {
        guard let engine = engine() else { throw EngineError.notBuilt }
        if evenIfOff, torrentsOn != true { return engine.torrents }
        if torrentsOn != true {
            _ = try await engine.torrents.setEnabled(true)
            torrentsOn = true
        }
        let options = TorrentStore(settings: app.settings)
        _ = try? await engine.torrents.setOptions(.init(directory: options.folder, retentionHours: options.hours, maxGigabytes: options.gigabytes))
        return engine.torrents
    }

    /// The phone remembers these for the search of its Settings.
    func changedByHand(_ keys: Set<String>) {}

    /// What a changed setting means for an engine that is already up; one that isn't reads it when it starts.
    func settingsChanged(_ keys: Set<String>) {
        liveDesk.settingsChanged(keys)
        sports.leave()
        guard Engine.shared.isRunning, torrentsOn != nil else { return }
        if keys.contains("torrentFullDownload"), !app.flag("torrentFullDownload") { opener.stopReadingWhole() }
        let on = TorrentRules(settings: app.settings).local
        if !keys.isDisjoint(with: ["torrentsDisabled", "directTorrentStream", "remoteStreamServerUrl", "remoteStreamServerStrict"]), on != torrentsOn {
            torrentsOn = on
            Task { _ = try? await Engine.shared.torrents.setEnabled(on) }
        }
        guard on, !keys.isDisjoint(with: ["streamCacheDir", "streamCacheRetentionHours", "streamCacheMaxGb"]) else { return }
        let s = TorrentStore(settings: app.settings), moved = keys.contains("streamCacheDir")
        Task {
            // The sweep and the folder follow a moment later, so a slip of the hand costs nothing.
            try? await Task.sleep(for: .milliseconds(600))
            guard s == TorrentStore(settings: app.settings) else { return }
            _ = try? await Engine.shared.torrents.setOptions(.init(directory: s.folder, retentionHours: s.hours, maxGigabytes: s.gigabytes, restart: moved))
        }
    }

    /// A download still fetches from this torrent.
    func keepsTorrent(_ infoHash: String) -> Bool { downloads.keeps(infoHash) }

    /// What each torrent has moved since the program started, without starting an engine for it.
    func traffic() async -> [TorrentEngine.Traffic] { Engine.shared.isRunning ? (try? await Engine.shared.torrents.traffic()) ?? [] : [] }

    /// What is kept of torrents, but for those the player or a download reads from. False: something of it couldn't go.
    func clearStreams() async -> Bool {
        guard let engine = try? await torrents(evenIfOff: true), let all = try? await engine.list() else { return false }
        guard all.contains(where: { opener.holds($0.infoHash) || keepsTorrent($0.infoHash) }) else {
            guard (try? await engine.reset()) != nil else { return false }
            // What came before another folder was chosen.
            if TorrentStore(settings: app.settings).folder != nil { try? FileManager.default.removeItem(at: StorageDesk.streams) }
            return true
        }
        var ok = true
        for t in all where !opener.holds(t.infoHash) && !keepsTorrent(t.infoHash) { do { try await engine.remove(t.infoHash, deleteFiles: true) } catch { ok = false } }
        return ok
    }

    /// Before the app quits: nothing the engine started may outlive it.
    func stop() async {
        guard Engine.shared.isRunning else { return }
        await downloads.stopAll()
        try? await Engine.shared.casting.stop()
        await opener.releaseAll()
        // Nobody can ask it afterwards.
        await usage.gather()
        await Engine.shared.stop()
    }
}

extension AppPaths {
    /// What can't be fetched again.
    static var support: URL {
        let base = (testFolder?.appending(path: "Support") ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]).appendingPathComponent(bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Where downloads go unless the profile's settings name a folder.
    static var downloads: URL {
        named("Loaf", before: "Harbor", in: testFolder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
    }

    /// A folder of files people know by its name: the one from when the app was called Harbor goes on being used.
    static func named(_ name: String, before old: String, in base: URL) -> URL {
        let new = base.appending(path: name, directoryHint: .isDirectory), kept = base.appending(path: old, directoryHint: .isDirectory)
        let there = { (u: URL) in FileManager.default.fileExists(atPath: u.path(percentEncoded: false)) }
        return !there(new) && there(kept) ? kept : new
    }
}
