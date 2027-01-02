import HarborEngine
import HarborKit
import HarborPlayer
import Observation
import SwiftUI

/// What goes on around playback and outlives one film (HarborUI/Player/Extras.swift on the Mac): the same
/// parts where the phone has them, each started when it is first needed.
@MainActor
@Observable
final class Extras {
    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored lazy var downloads = DownloadCenter(extras: self)
    @ObservationIgnored private(set) lazy var opener = SourceOpener(extras: self)
    @ObservationIgnored private(set) lazy var autoDownloads = AutoDownloadDesk(app: app)
    @ObservationIgnored private(set) lazy var lineup = QueueDesk(app: app)
    @ObservationIgnored private(set) lazy var continued = ContinueFacts(app: app)
    @ObservationIgnored private(set) lazy var taste = TasteDesk(app: app)
    @ObservationIgnored private(set) lazy var later = LaterHome(app: app)
    @ObservationIgnored private(set) lazy var homeMore = HomeMore(app: app)
    @ObservationIgnored private(set) lazy var hero = HeroDesk(app: app)
    @ObservationIgnored private(set) lazy var debrids = DebridCenter(app: app)
    @ObservationIgnored private(set) lazy var reminders = {
        let d = ReminderDesk(app: app)
        d.changed = { [weak self] in self?.ahead.plan() }
        return d
    }()
    @ObservationIgnored private(set) lazy var ahead = RemindersAhead(app: app, box: SystemNotices())
    @ObservationIgnored private(set) lazy var alerts = AlertDesk(app: app)
    @ObservationIgnored private(set) lazy var notices = NoticeDesk(app: app)
    @ObservationIgnored private(set) lazy var greetings = GreetingDesk()
    @ObservationIgnored private(set) lazy var identity = IdentityDesk(app: app)
    @ObservationIgnored private(set) lazy var recoveryKeys = RecoveryKeys(store: app.store) { [unowned app] in app.harbor.accountId }
    @ObservationIgnored private(set) lazy var addons = AddonDesk(app: app)
    @ObservationIgnored private(set) lazy var catalogues = CatalogueDesk(app: app)
    @ObservationIgnored private(set) lazy var groups = GroupDesk(app: app)
    @ObservationIgnored private(set) lazy var social = SocialDesk(app: app)
    @ObservationIgnored private(set) lazy var sites = SiteDesk(app: app)
    @ObservationIgnored private(set) lazy var lists = ListsDesk(app: app)
    @ObservationIgnored private(set) lazy var trackerRows = TrackerRows(app: app)
    /// What was fetched and sent, and what takes room.
    @ObservationIgnored lazy var usage = UsageDesk(app: app)
    @ObservationIgnored lazy var storage = StorageDesk(app: app)
    let discord = DiscordDesk(), party = Party(), sports = SportsDesk(), liveDesk = LiveDesk()
    let live: LiveModel? = nil
    let sleep = SleepDesk(), shaders = ShaderDesk()
    let layoutStage: LayoutStage.Opened? = nil

    init(app: AppModel, debrids: DebridCenter? = nil) { self.app = app; if let debrids { self.debrids = debrids } }

    /// Torrents play through a debrid service: a phone has no engine of its own.
    func warmTorrents() {}
    func settingsChanged(_ keys: Set<String>) {}
    /// Remembered for the search of Settings.
    func changedByHand(_ keys: Set<String>) {
        guard let p = app.active else { return }
        RecentChanges(app.store, profile: p.syncId).record(keys.sorted().filter { SettingsCatalog.row($0) != nil })
    }
    func engine() -> Engine? { nil }
    /// Who takes the pictures over the player's line.
    func camera(for source: OpenedSource, use: Meter.Use?) -> (any FilmCamera)? {
        PhoneCamera(KeyCamera(source.url, headers: source.headers, limits: PhoneCamera.limits, for: use) { FilmPictures(source.url, headers: source.headers) }, local: !source.url.hasPrefix("http"))
    }
    func torrents() async throws -> TorrentEngine { throw OpenFailure.failed("no-debrid-configured") }
    func keepsTorrent(_ infoHash: String) -> Bool { false }
    func traffic() async -> [TorrentEngine.Traffic] { [] }
    func clearStreams() async -> Bool { true }
    func stop() async {}
}

@MainActor final class DiscordDesk {
    func start() {}
    func follow(_ model: PlayerModel) {}
    func stopped() {}
}

/// A word on coming in, which the Mac says over Home.
@MainActor final class GreetingDesk {
    func greet(_ p: Profile) {}
    func leave() {}
}

/// Watching together comes in the second round.
@MainActor final class Party {
    let joined = false, shared = false, isMovingOn = false, people: [String] = []
    weak var player: PlayerModel?
    var panelOpen = false
    func join(_ link: String) -> Bool { false }
    func hostSource(for title: TitleRef, video: String, roomId: String?) -> RoomSource? { nil }
    func stepOut() {}
    func closed() {}
    func offerRejoin() {}
    func quit() async {}
    func movingOn(_ go: () -> Void) { go() }
}

extension AppPaths {
    /// What can't be fetched again.
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleId, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// iOS keeps no large values in an app's settings, so pictures chosen for collections are files.
    static var collectionPictures: CollectionPictures { CollectionPictures(support.appending(path: "collection-pictures", directoryHint: .isDirectory)) }
}
