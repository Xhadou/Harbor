import Foundation
import HarborKit
import Observation
import OSLog
import SwiftUI

let log = Logger(subsystem: AppPaths.bundleId, category: "app")

/// The app's state and what changes it (the TV's AppModel.kt, in the order it does things): the
/// Loaf account and its profiles, the profile that is on, its Home, the pages laid over it, and
/// what is playing. Screens read it and call into it; nothing else talks to the account.
@MainActor
@Observable
public final class AppModel {
    public enum Phase: Equatable {
        case signIn
        /// After sign-up: the recovery key, shown once.
        case who
        case pin(Profile)
        case main
    }

    /// Told of twice, the second time with the new value in place: SwiftUI at times draws a page on the
    /// first, which comes before it, and that page then stayed on the screen it was to leave.
    public private(set) var phase: Phase { didSet { if phase != oldValue { withMutation(keyPath: \.phase) {} } } }
    public private(set) var profiles: [Profile] = []
    public internal(set) var active: Profile?
    public private(set) var vaultStatus: VaultStatus = .off
    /// The sign-in page, while nobody is signed in.
    private(set) var gate: GateDesk?

    public var place: Place = .home
    /// Goes up when the place is asked for anew.
    private(set) var placeBuilt = 0
    public private(set) var pages: [PageEntry] = []
    public internal(set) var playback: PlaybackRequest?
    /// Asked before a source comes from peers.
    var peerQuestion: PeerQuestion?
    /// The trailer screen, over everything.
    var trailer: TrailerRequest?
    /// The film plays in a window of its own and Loaf is there to browse.
    var playingAside = false
    let sideDock = PlayerDock()
    /// The player covers the window.
    public var playerCovers: Bool { playback != nil && !playingAside }
    /// The player or a trailer covers the window: nothing under it goes elsewhere.
    public var covered: Bool { playerCovers || trailer != nil || choosingSubtitles != nil || adding != nil || picturing != nil || viewing != nil || extras.layoutStage != nil || TroubleDesk.shared.crash != nil }
    /// A source was picked, and its subtitles are being chosen before it starts.
    var choosingSubtitles: PlaybackRequest?
    /// Brings the window forward, or back when it was closed.
    @ObservationIgnored public var showWindow: () -> Void = {}
    public internal(set) var home = HomeContent()
    public private(set) var homeLoading = false
    /// Somebody came in, and the account is read before Home is.
    private(set) var homeAwaited = false
    /// Home is on the page. What follows (languages, names, new episodes) can take long, and changes only its own part.
    @ObservationIgnored private(set) var homeStands = false
    @ObservationIgnored private(set) var homeLoads = 0
    /// The page is still being put together: its end would undo what changes meanwhile.
    var homeFills: Bool { homeLoading && !homeStands }
    /// The catalogues as they came, before the profile's arrangement.
    @ObservationIgnored var allRows: [ShelfRow] = []
    /// Whose they are. Until a profile's own have come, Home stays as it was kept for it.
    @ObservationIgnored private(set) var rowsOf: String?
    /// The addon catalogues Home was last loaded with, the empty ones too.
    @ObservationIgnored private var askedRows: Set<String> = []
    /// What Settings' choice for the big picture gave.
    @ObservationIgnored private var heroPool: [[TitleRef]] = []

    /// What the profile browses with: made when its Home loads, gone when it leaves.
    var browse: BrowseSession?
    @ObservationIgnored private var browseStale = false
    /// A short word on what just happened.
    public internal(set) var saying: Saying?
    /// The collection about to be deleted.
    public var deleting: TitleCollection?
    /// The search box has the keyboard.
    public var searching = false

    /// Films the profile has seen, for the "Watched" words under their posters.
    public internal(set) var watchedFilms: Set<String> = []

    /// The active profile's addons, as its shelf holds them.
    public internal(set) var addons: [Addon] = []

    // MARK: Services

    @ObservationIgnored let store: Store
    /// A page asked for the whole window.
    var wide = false
    @ObservationIgnored let secrets: Store
    @ObservationIgnored let harbor: HarborAccount
    @ObservationIgnored let vault: Vault
    @ObservationIgnored let sessions: Sessions
    @ObservationIgnored let edits: AccountEdits
    @ObservationIgnored let profileSettings: VaultProfileSettings
    @ObservationIgnored let pins: PinStore
    @ObservationIgnored let pinGuard: PinGuard
    @ObservationIgnored let client = AddonClient()
    /// Addons asked before Play was pressed.
    @ObservationIgnored let ahead = AnswersAhead()
    @ObservationIgnored private(set) lazy var mind = SourceMind(http: outside)
    @ObservationIgnored let stremio: StremioAPI
    @ObservationIgnored let carry: StremioCarry
    @ObservationIgnored let trackers: Trackers
    @ObservationIgnored let device: DeviceSettings
    @ObservationIgnored let settingsWriter: SettingsWriter
    /// Settings: what is open in it, and what it is saving.
    let center: SettingsCenter
    @ObservationIgnored let sourceMemory: SourceMemory
    @ObservationIgnored let environment: [String: String]
    /// Everything around playback that outlives one film: the engine, downloads, casting, parties.
    @ObservationIgnored private(set) lazy var extras = Extras(app: self)
    @ObservationIgnored private(set) lazy var notices = Notices(app: self)
    @ObservationIgnored public private(set) lazy var dock = DockDesk(app: self)
    @ObservationIgnored public private(set) lazy var menuBar = MenuBarDesk(app: self)
    @ObservationIgnored let signins: SigninSync
    @ObservationIgnored let outside: OutsideHTTP
    /// The profile's Plex, Jellyfin and Emby.
    let servers: HomeServers
    let local: LocalFiles
    let awardIcons: AwardIcons
    let streamBadges: StreamBadgeDesk
    @ObservationIgnored let frames = FrameDesk()
    @ObservationIgnored private(set) lazy var watching = WatchingDesk(app: self)
    /// When the account's documents were last read.
    @ObservationIgnored var accountRead = 0
    /// The phone's: what follows when the connection is back, how still Home is to stay (asked with whether a whole
    /// row would come or go), and whether something is still to be shown there for it.
    @ObservationIgnored var whenOnline: (() -> Void)?
    @ObservationIgnored var keepsStill: ((_ row: Bool) -> Stillness)?
    @ObservationIgnored var owesHome = false
    /// The same of its rows, its big picture and New Episodes, where nobody asked for them (`arrangeRows`).
    @ObservationIgnored var owesRows = false
    @ObservationIgnored var owesHero = false
    @ObservationIgnored var owedEpisodes: [NewEpisode]?
    /// The big picture is a film's trailer just now.
    @ObservationIgnored var heroPlays = false { didSet { if oldValue, !heroPlays { settleHome() } } }
    /// When Home's rows were last read and something answered; what reads them again by itself, and after how long.
    @ObservationIgnored var rowsRead = 0
    @ObservationIgnored private(set) var rowsTask: Task<Void, Never>?
    @ObservationIgnored private(set) lazy var rowsLast = environment["HARBOR_DEV_ROWS_LAST"].flatMap(Int.init).map { $0 * 1000 } ?? 4 * 3_600_000
    /// How often Stremio was told something.
    @ObservationIgnored var tellings = 0
    /// How often a title was put into a library or taken out, or a history cleared; and how often it had been when
    /// `library` was asked for.
    @ObservationIgnored var libraryChanges = 0
    @ObservationIgnored var libraryAsOf = 0
    /// Home is asked for again without a word of it: there was nothing on it, and that may still be so.
    var loadsQuietly = false
    /// Whose library `library` is.
    @ObservationIgnored var libraryOf: String?
    @ObservationIgnored var libraryUnread = false
    /// Out since a show was last watched, and whether Home's rows are being arranged (Home/).
    var newEpisodes: [NewEpisode] = []
    var arranging = false
    var framesTurn = 0
    @ObservationIgnored var wearsIcon = false
    /// What the trackers last had part-way, and shows' pages for the next episodes (Home/ContinueDesk.swift).
    @ObservationIgnored var keptPlaces: [Tracker?: [TrackerPlace]] = [:]
    /// Where the trackers' rows stand among Home's.
    @ObservationIgnored var trackedAt = 0
    @ObservationIgnored var keptShows: [String: (at: Int, meta: Meta)] = [:]
    /// Questions over the whole window: which copy to play, what a title is.
    let desk = HomeDesk()

    /// The profile's history is kept in a Stremio account.
    var hasStremioLogin: Bool { !privateWatching }
    /// The active profile's Stremio key, when it (or the profile it shares with) has one.
    @ObservationIgnored private(set) var activeKey: String?
    /// Its progress goes to its own vault, not to a Stremio library it doesn't hold.
    @ObservationIgnored private(set) var privateWatching = true
    @ObservationIgnored var library: [LibItem] = [] { didSet { extras.social.watchedChanged() } }
    public private(set) var language: String
    /// The language last asked for: the screens follow it after the turn, when the direction changes.
    @ObservationIgnored private var spoken: String
    /// The window is covered while it is built the other way round.
    var turning = false
    /// The profile the light is bringing in.
    var entering: String?
    /// The form for a new profile over the app, and the pictures to choose from over whatever asked for them.
    var adding: AddingProfile?
    var picturing: PictureRequest?
    /// A picture looked at closely, over everything.
    var viewing: ZoomedPicture?
    /// The active profile's settings, with this Mac's own beside them.
    var settings: JSON.Object? { didSet { SoundDesk.shared.follow(settings); SoundOutputs.shared.follow(settings) } }
    @ObservationIgnored private var homeTask: Task<Void, Never>?

    public init(environment: [String: String] = HarborEnvironment.current, store: any Store = DefaultsStore(), secrets: any Store = KeychainStore(service: AppPaths.bundleId)) {
        self.environment = environment
        OmdbBudget.shared.keep(in: store)
        let language = Words.normalize(environment["HARBOR_DEV_LANGUAGE"] ?? store.string("uiLanguage"))
        self.language = language
        spoken = language
        Words.current = Self.words(language)
        let service = HarborEnvironment.serviceURL(environment)
        let harbor = HarborAccount(store: store, secrets: secrets, api: service,
                                   shared: SharedSession(bundleId: AppPaths.bundleId, environment: environment, store: store, secrets: secrets))
        let vault = Vault(store: store, secrets: secrets, harbor: harbor)
        let main: @Sendable () -> String? = { harbor.cachedRoster().first(where: \.isPrimary)?.syncId }
        let settings = VaultProfileSettings(vault: vault, primary: main, local: store)
        let http = OutsideHTTP(environment)
        let device = DeviceSettings(store: store)
        let signins = SigninSync(vault: vault)
        let trackers = Trackers(store: store, secrets: secrets, version: Self.version, primary: main, http: http, malApp: BrowserSignIn.malClientId) { signins.send($0) }
        signins.trackers = trackers
        self.store = store
        self.secrets = secrets
        self.harbor = harbor
        self.vault = vault
        stremio = StremioAPI(http: http)
        carry = StremioCarry(vault: vault, stremio: stremio, store: store)
        outside = http
        self.trackers = trackers
        self.signins = signins
        self.device = device
        settingsWriter = SettingsWriter(vault: vault, profiles: settings, device: device)
        center = SettingsCenter()
        profileSettings = settings
        sessions = Sessions(store: store, harbor: harbor, device: System.device(app: Self.version))
        edits = AccountEdits(harbor: harbor, vault: vault, settings: settings, store: store)
        pins = PinStore(store: store)
        pinGuard = PinGuard(store: store)
        sourceMemory = SourceMemory(store)
        servers = HomeServers(store: store, secrets: secrets)
        local = LocalFiles(store: store, file: AppPaths.support.appending(path: "local-library.json"))
        awardIcons = AwardIcons(http: http)
        streamBadges = StreamBadgeDesk(http: http)
        var straightIn: Profile?
        let arrived = Handover.takeArrived()
        if harbor.signedIn && !harbor.ended && !arrived {
            profiles = harbor.cachedRoster()
            phase = .who
            straightIn = WhoPrompt(store).straightTo(profiles) { pins.has($0.syncId) }
        } else {
            phase = .signIn
        }
        if service != harborService { log.notice("using the Loaf service at \(service, privacy: .public)") }
        let reading = Task {
            await harbor.finishSignOut()
            await readVault()
            if harbor.signedIn, await refreshAccount() { openedAt = nowMs() }
            self.reading = nil
        }
        self.reading = reading
        Task {
            await reading.value
            if gate?.step == .checking { return gate?.proceed() ?? () }
            // The session it was thought to have lost still holds.
            if phase == .signIn, harbor.signedIn, !harbor.ended, !profiles.isEmpty { arrive() }
        }
        Task.detached(priority: .background) { ImageCache.shared.trimDisk() }
        Task.detached(priority: .utility) { EntryLight.prepare() }
        Timing.mark("model ready")
        if phase == .signIn { gate = GateDesk(app: self, arriving: arrived && harbor.signedIn) }
        _ = notices
        dock.start()
        watching.start()
        extras.discord.start()
        extras.usage.start()
        extras.storage.start()
        DevRun.begin(self)
        if let p = straightIn, environment["HARBOR_DEV_OPEN"] == nil { enter(p) }
        SoundDesk.shared.inPlayer = { [weak self] in self?.playerCovers ?? false }
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }

    public var username: String? { harbor.username }

    // MARK: Account

    /// How this Mac stands with the vault, after anything that may have changed it.
    func readVault() async {
        vaultStatus = await vault.status()
        extras.recoveryKeys.seal = await vault.recoverySeal
    }

    /// The account being read because Loaf was opened; nil once that is over.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// When that one was read, until somebody has come in on it.
    @ObservationIgnored private var openedAt = 0

    /// `pullAccount` for who comes in. For the first after Loaf was opened that is being done already, or just was;
    /// a change of profile always asks, since another device may have changed things.
    private func pullUnlessOpening() async {
        defer { openedAt = 0 }
        // Waited for and not asked again, also where nobody answered: that would be the same wait twice.
        if let reading { await reading.value } else if !(0..<20_000).contains(nowMs() - openedAt) { try? await pullAccount(); return }
        // These two are the profile's own, and it may not have been on yet.
        extras.liveDesk.accountRead()
        extras.sports.check()
    }

    /// Profiles and the vault's sealed documents, from one pull.
    func pullAccount() async throws {
        let account = harbor.accountId, asked = await vault.asks()
        let docs = try await harbor.state()
        if harbor.accountId != account { return }
        accountRead = nowMs()
        profiles = harbor.roster(docs)
        if let a = active { active = profiles.first { $0.syncId == a.syncId } ?? a }
        await vault.ingest(docs, asked: asked)
        do { try await vault.settlePassword(docs) } catch { log.warning("vault key not locked with the password: \(String(describing: error), privacy: .public)") }
        await readVault()
        for p in profiles {
            if let shared = await vault.pin(p.syncId) { pins.take(p.syncId, shared) }
            if let shared = await vault.sharedParentPin(p.syncId) { pins.take(PinStore.parent(p.syncId), shared) }
        }
        center.pinsChanged += 1
        // Set while the vault was locked, or off.
        if await !pinsWaiting().isEmpty { watching.send() }
        await signins.merge(profiles)
        await readConnections()
        extras.liveDesk.accountRead()
        extras.sports.check()
        if (try? await sessions.settle(docs)) == true { return await turnedAway(.elsewhere) }
        // Only where the account says so: an answer without anybody, or one that can't be read, says nothing.
        let gone = profiles.isEmpty ? [] : harbor.removed(docs).subtracting(profiles.map(\.syncId))
        removedElsewhere = active.flatMap { !$0.isPrimary && gone.contains($0.syncId) ? $0.syncId : nil }
        leaveRemoved()
    }

    /// The profile that is on, once another device deleted it. The account's primary never is.
    @ObservationIgnored private var removedElsewhere: String?
    private var isRemoved: Bool { active != nil && active?.syncId == removedElsewhere }

    /// To who is watching, without the parent's PIN: the child it held is gone. A film is seen to its end first.
    private func leaveRemoved() {
        guard isRemoved, phase == .main, playback == nil else { return }
        adding = nil; picturing = nil; viewing = nil; trailer = nil; choosingSubtitles = nil
        stepOut()
        go(.who)
    }

    /// The profiles as a change here left them.
    func takeProfiles(_ list: [Profile]) {
        profiles = list
        if let a = active { active = list.first { $0.syncId == a.syncId } ?? a }
        extras.identity.turn(to: active)
    }

    @discardableResult
    func refreshAccount() async -> Bool {
        do {
            try await pullAccount()
            if profiles.isEmpty, harbor.signedIn, case .done(let list, _) = await edits.firstProfile() { profiles = list }
            return true
        } catch {
            log.warning("account pull failed: \(String(describing: error), privacy: .public)")
            if harbor.ended { await turnedAway(.ended) }
            return false
        }
    }

    func signIn(username: String, password: String) async -> GateAnswer {
        do {
            let a = Arrival(api: harbor.api)
            let key = try await a.harbor.signIn(username: username, password: password)
            await land(a.signed(key))
            return .signedIn(code: nil)
        } catch {
            return .refused(Self.said(error), about: (error as? HarborError).flatMap { typedPart($0.message) })
        }
    }

    func signUp(username: String, password: String, again: String) async -> GateAnswer {
        let a = Arrival(api: harbor.api)
        switch await a.edits.createAccount(username: username, password: password, again: again) {
        case .made(let code, let list):
            if let list, !owner.belongsToAnother(a.harbor.accountId) { profiles = list }
            await land(a.signed(await a.vault.passwordKey))
            return .signedIn(code: code.isEmpty ? nil : code)
        case .refused(let why): return .refused(tr(why), about: typedPart(why))
        case .ignored: return .ignored
        }
    }

    /// A new password for a forgotten one; the answer brings the account's next recovery key.
    func recover(username: String, key: String, password: String) async -> GateAnswer {
        do {
            let a = Arrival(api: harbor.api)
            let made = try await a.harbor.recover(username: username, recoveryKey: key, password: password)
            await land(a.signed(made.wrapKey))
            return .signedIn(code: made.recoveryCode)
        } catch {
            return .refused(Self.said(error), about: (error as? HarborError).flatMap { typedPart($0.message) })
        }
    }

    private static func said(_ e: Error) -> String { (e as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.") }

    /// In from the sign-in page: straight to the only profile, else to who is watching.
    func arrive() {
        guard profiles.count == 1, !pins.has(profiles[0].syncId) else { return go(.who) }
        enter(profiles[0])
    }

    enum Leaving {
        /// By whoever sits here.
        case asked
        /// By another of the account's devices, or for being away too long.
        case elsewhere
        /// The service refused this sign-in.
        case ended
        /// The account is gone.
        case deleted
    }

    /// Kept until the film on screen is closed.
    @ObservationIgnored private var leavesAfterFilm: Leaving?

    /// The sign-in was ended by something other than a press here: what is playing is not cut off.
    private func turnedAway(_ why: Leaving) async {
        guard playback == nil else { return leavesAfterFilm = why }
        await signOut(why)
    }

    func signOut(_ why: Leaving = .asked) async {
        leavesAfterFilm = nil
        if why == .asked {
            await harbor.beginSignOut()
            _ = await withTaskGroup(of: Void.self) { g in
                g.addTask { [sessions] in await sessions.announceSignOut() }
                g.addTask { try? await Task.sleep(for: .seconds(3)) }
                await g.next()
                g.cancelAll()
            }
        }
        leaveSettings()
        await harbor.signOut(asked: why == .asked, deleted: why == .deleted)
        // A sign-in the service ended leaves the key where it is: after a reset password it is what
        // locks the vault with the new one.
        if why != .ended { await vault.forget() }
        await readVault()
        gate = GateDesk(app: self)
        openedAt = 0
        settingUp = false
        homeTask?.cancel()
        extras.party.stepOut()
        active = nil
        dropTheirs()
        extras.reminders.turn(to: nil)
        extras.social.turn(to: nil)
        extras.lineup.turn(to: nil)
        extras.alerts.turn(to: nil)
        extras.notices.turn(on: false)
        extras.greetings.leave()
        extras.identity.stop()
        servers.use(nil)
        local.use(nil)
        watching.turn(to: nil)
        profiles = []
        stremio.forgetLibraries()
        dropRows()
        pages = []
        startsOver?()
        onward = []
        home = HomeContent()
        browse = nil
        guard playback != nil else { return go(.signIn) }
        leavePlayer?()
        playback = nil; choosingSubtitles = nil
        nextFrame { self.go(.signIn) }
    }

    /// Whether the last change of screen went further in (sign-in, picker, Home) or back out.
    public private(set) var forward = true
    /// The main window is being built under the screen before it.
    public private(set) var settingUp = false

    func go(_ next: Phase) {
        let way = Self.depth(next) >= Self.depth(phase)
        guard way != forward else {
            withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { phase = next }
            return
        }
        // The screen going away takes its way out from the render before it leaves: the way is
        // set first, and the change follows on the next turn.
        forward = way
        Task { @MainActor in
            withAnimation(Motion.pick(Motion.screen, reduce: reduceMotion)) { phase = next }
        }
    }

    private static func depth(_ p: Phase) -> Int {
        switch p {
        case .signIn: 0
        case .who: 1
        case .pin: 2
        case .main: 3
        }
    }

    var reduceMotion: Bool { System.reducesMotion }

    // MARK: Who's watching

    public func hasPin(_ p: Profile) -> Bool { pins.has(p.syncId) }

    /// A child's profile a grown-up's PIN holds, on when Loaf was quit: it is still on for whoever opens Loaf again.
    var heldChild: Profile? {
        guard active == nil, let p = WhoPrompt(store).last(profiles), hasParentPin(p) else { return nil }
        return p
    }

    /// "Add profile" at the picker, which goes by who was on last. Never for a child.
    var canAddHere: Bool { (active ?? WhoPrompt(store).last(profiles)).map { Permissions.allows($0, center.privileges, .addProfiles) } ?? true }

    /// Whether the parent PIN stands between who was on and `p`.
    func asksParent(before p: Profile) -> Bool { needsParentPin(from: heldChild, to: p, held: true) }

    /// `from`: where its picture is on screen. `parentAllowed`: the PIN that holds a child's profile was just
    /// given, which says nothing about a PIN of `p`'s own.
    func choose(_ p: Profile, from: CGRect? = nil, parentAllowed: Bool = false) {
        guard parentAllowed || !asksParent(before: p) else { return }
        if pins.has(p.syncId) { go(.pin(p)) } else { comeIn(p, from: from) }
    }

    public func switchProfile() { leaveProfile(for: nil) }

    /// To the picker, or straight to another profile; a child's with a parent PIN asks for that first.
    func leaveProfile(for next: Profile?) {
        if let p = active, hasParentPin(p), !center.asksParent {
            center.leavingFor = next
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.asksParent = true }
            return
        }
        // Straight to another: what is on screen stays until the light has covered it.
        if let next, phase == .main, !pins.has(next.syncId) { return comeIn(next, .change) }
        stepOut()
        if let next { return choose(next) }
        guard playback != nil else { return go(.who) }
        leavePlayer?()
        playback = nil; choosingSubtitles = nil
        searching = false
        nextFrame { self.go(.who) }
    }

    /// What is playing, on screen or aside, goes with the profile it was for.
    func dropFilm() {
        guard playback != nil else { return }
        leavePlayer?()
        playback = nil; choosingSubtitles = nil
    }

    /// `library`, with the key, the places and the marks that came with it, was read for the profile that is on, from the
    /// login it uses now. Until then nothing of it is shown, kept or written on: it could be the last one's.
    var libraryIsOurs: Bool { active.map { libraryOf == Self.owner($0, activeKey) } ?? false }
    static func owner(_ p: Profile, _ key: String?) -> String { "\(p.syncId)|\(key ?? "")" }

    /// What was read for the last profile goes as it does. The next one's comes once the account was asked, which can take long.
    private func dropTheirs() {
        library = []; libraryOf = nil; libraryUnread = false
        activeKey = nil; privateWatching = true
        watchedFilms = []; addons = []
        center.dropTheirs()
        extras.hero.dropTheirs()
        // What was asked or offered of them, too: an "Undo" would put it into the next one's library.
        desk.close(); deleting = nil
    }

    /// One profile's rows are never arranged under another.
    private func dropRows() { rowsTask?.cancel(); rowsTask = nil; rowsRead = 0; allRows = []; rowsOf = nil; heroPool = []; askedRows = []; owesRows = false; owesHero = false; owedEpisodes = nil }

    /// Leaves what the profile that is on was doing.
    func stepOut() {
        leaveSettings()
        extras.taste.flush()
        extras.party.stepOut()
        homeTask?.cancel()
        settingUp = false
        pages = []
        startsOver?()
        onward = []
    }

    public enum PinAnswer: Equatable { case right, wrong, wait(Int) }

    public func pinWaitMs(_ p: Profile) -> Int { pinGuard.waitMs(p.syncId, parent: hasParentPin(p)) }

    public func cancelPin() { go(.who) }

    /// `under`: the light that covers the window meanwhile; the app stands there at once behind it.
    func enter(_ p: Profile, under entry: ProfileEntry? = nil) {
        homeTask?.cancel()
        settings = nil
        owesHome = false
        if libraryOf?.hasPrefix("\(p.syncId)|") != true { dropTheirs() }
        active = p
        keptPlaces = [:]
        newEpisodes = []
        arranging = false
        center.arranging = nil
        extras.debrids.turn()
        extras.reminders.turn(to: p)
        extras.social.turn(to: p)
        extras.lineup.turn(to: p)
        extras.autoDownloads.begin()
        extras.warmTorrents()
        extras.alerts.turn(to: p)
        extras.notices.turn(on: !p.kid)
        extras.identity.turn(to: p)
        dropRows()
        WhoPrompt(store).chose(p.syncId)
        servers.use(p.syncId)
        local.use(p.syncId)
        watching.turn(to: p)
        place = p.kid ? .kids : .home
        pages = []
        startsOver?()
        onward = []
        browse = nil
        home = HomeContent.cached(p.syncId) ?? HomeContent()
        Timing.mark(home.isEmpty ? "home shown (nothing cached)" : "home shown from cache")
        settingUp = entry == nil
        homeAwaited = true
        if entry != nil { forward = true; phase = .main }
        homeTask = Task { [weak self] in
            guard let self else { return }
            await readHomeLook(p)
            await readLogin(p)
            await browseAhead(p)
            if entry == nil {
                // One turn for the main window to be built, out of sight, before anything moves.
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled, active?.syncId == p.syncId else { return }
                Timing.mark("home moves in")
                go(.main)
                settingUp = false
            }
            // What the network brings waits for the movement to finish.
            let settled = ContinuousClock.now + .milliseconds(entry.map { Int($0.endAt - $0.commitAt) } ?? 600)
            aside { [weak self] in
                try? await Task.sleep(until: settled)
                if let self, active?.syncId == p.syncId { openLinked() }
            }
            await readConnections()
            if harbor.signedIn { await pullUnlessOpening() }
            guard active?.syncId == p.syncId, !isRemoved else { return }
            if entry == nil { extras.greetings.greet(p) } else {
                Task {
                    try? await Task.sleep(until: settled)
                    if active?.syncId == p.syncId, phase == .main { extras.greetings.greet(p) }
                }
            }
            if !Task.isCancelled { await loadHome(notBefore: settled) }
        }
    }

    // MARK: Home

    func holder(_ p: Profile) -> String { loginHolder(profiles, p.syncId) }

    func point(_ id: String) -> Double? { WatchedPoints(settings: settings).of(anime: animeId(id)) }

    /// How the profile arranged its Home and Anime pages, as last heard of: the account may not answer, and until it does the last one's would stand.
    func readHomeLook(_ p: Profile) async {
        let home = await vault.home(p.syncId), anime = await vault.anime(p.syncId)
        guard active?.syncId == p.syncId else { return }
        if center.homeDoc != home { center.homeDoc = home }
        if center.animeDoc != anime { center.animeDoc = anime }
    }

    /// The login as it is kept here: what is watched or ticked before the account has answered goes to this profile's own.
    private func readLogin(_ p: Profile) async {
        let key = await vault.stremioKey(holder(p)), settings = await readSettings(p.syncId)
        guard active?.syncId == p.syncId, !libraryIsOurs else { return }
        activeKey = key
        privateWatching = key == nil || watchesApart(p, among: profiles, settings: settings)
    }

    /// The account can take long to answer. Until it has, the library, Discover and Search work from what is kept of this
    /// profile here, by its own settings and limits.
    private func browseAhead(_ p: Profile) async {
        let kept = Self.devSettings(await readSettings(p.syncId), environment)
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        settings = kept
        await startBrowsing(p, descriptors: [], early: true)
    }

    /// `byItself`: nobody asked for it. Its rows then come when they move nothing under a hand.
    func loadHome(notBefore settled: ContinuousClock.Instant = .now, byItself: Bool = false) async {
        guard let p = active else { return }
        homeLoads += 1
        rowsTask?.cancel(); rowsTask = nil
        let mine = homeLoads
        homeLoading = true; homeStands = false; homeAwaited = false
        // One that was cancelled for the next may end after that began.
        defer { if mine == homeLoads { homeLoading = false; loadsQuietly = false } }
        let read = Self.devSettings(await readSettings(p.syncId), environment)
        guard active?.syncId == p.syncId else { return }
        settings = read
        applyWindowLevel()
        wearIcon()
        noteWho()
        // The account may have changed a child's age, or a key.
        if browse?.early ?? true { await startBrowsing(p, descriptors: [], early: true) }
        if let l = setting("uiLanguage")?.string { speak(l) }
        nameRows()
        extras.party.offerRejoin()
        let source = holder(p)
        let key = await vault.stremioKey(source)
        guard active?.syncId == p.syncId else { return }
        activeKey = key
        privateWatching = key == nil || watchesApart(p, among: profiles, settings: settings)
        let shelf: AddonShelf = key.map { StremioShelf(key: $0, api: stremio) } ?? HarborShelf(vault: vault, syncId: source)
        if key == nil { await seedDevAddons(shelf) }
        if let key { await carryIntoStremio(source, key) }
        let switchedOff = AddonSwitches.off(secrets, p.syncId)
        async let readAddons = withThoseHere(shelf, p).filter { !switchedOff.contains(AddonManager.urlOf($0) ?? "") }
        async let readLibrary: [LibItem]? = key != nil ? try? await stremio.library(key!) : await vault.titles(p.syncId).map(\.item)
        let told = tellings, changes = libraryChanges, descriptors = await readAddons, items = await readLibrary
        let found = descriptors.compactMap(Stremio.addonOf)
        guard active?.syncId == p.syncId, activeKey == key else { return }
        addons = found
        takeLibrary(items, p, asOf: changes)
        // Changed here while it was read.
        if let key, told != tellings { await progressSaved(); let changes = libraryChanges; if let now = try? await stremio.library(key), active?.syncId == p.syncId, activeKey == key { takeLibrary(now, p, asOf: changes) } }
        if let key { repairNamesOnce(key, library) }
        await readMarks(p)
        await watching.read()
        await startBrowsing(p, descriptors: descriptors)
        nameRows()
        if p.kid {
            // A child has the Kids page alone; of its own things only what it left part-way.
            var kid = HomeContent()
            kid.continueWatching = await gatherContinue(p)
            try? await Task.sleep(until: settled)
            guard active?.syncId == p.syncId, !Task.isCancelled else { return }
            if byItself { await showWatched(p) } else {
                if kid != home { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home = kid } }
                kid.keep(p.syncId)
            }
            homeStands = true
            browseReady()
            return
        }
        var next = HomeContent()
        // Side by side, and shown together: a slow service doesn't hold back the asking for the rows.
        async let continuing = gatherContinue(p)
        async let picked = heroPicks()
        let (rows, answered) = await catalogueRows(found), pool = await picked, going = await continuing
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        next.continueWatching = browse?.named(going) ?? []
        next.saved = libraryUnread ? home.saved : savedTitles()
        if answered { rowsRead = nowMs() }
        allRows = rows; rowsOf = p.syncId; heroPool = pool
        if byItself {
            await showWatched(p)
            guard active?.syncId == p.syncId, !Task.isCancelled else { return }
            arrangeRows(byItself: true)
            // Only now: whoever waits for Home would otherwise find it without its rows.
            homeStands = true
        } else {
            next.rows = arranged(allRows)
            next.hero = hero(next.rows)
            try? await Task.sleep(until: settled)
            guard active?.syncId == p.syncId, !Task.isCancelled else { return }
            owesRows = false; owesHero = false
            if next != home { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home = next } }
            next.keep(p.syncId)
            homeStands = true
        }
        Timing.mark("home loaded")
        browseReady(byItself)
        await languagesLearnt(p, byItself)
        await animeNamed(p)
        await findNewEpisodes(p, byItself: byItself)
        await extras.later.loadAnime(byItself: byItself)
    }

    /// Home's rows, its big picture and New Episodes once more, where they were last read more than four hours ago. They are
    /// read out of sight: nothing says so, and what doesn't answer stays as it was.
    func rowsAgain() {
        guard let p = active, phase == .main, !p.kid, playback == nil, watching.online, libraryIsOurs, rowsOf == p.syncId, !homeLoading, rowsTask == nil, nowMs() - rowsRead > rowsLast else { return }
        rowsTask = Task {
            await readRows(p)
            if !Task.isCancelled { rowsTask = nil }
        }
    }

    private func readRows(_ p: Profile) async {
        let had = allRows
        async let picked = heroPicks()
        let (rows, answered) = await catalogueRows(addons, had: had), pool = await picked
        guard active?.syncId == p.syncId, !Task.isCancelled, answered else { return }
        // Something of Home was changed by hand meanwhile.
        guard allRows == had else { return refreshHome(byItself: true) }
        allRows = rows; rowsRead = nowMs()
        if !pool.isEmpty { heroPool = pool }
        await languagesLearnt(p, true)
        await findNewEpisodes(p, byItself: true, anew: true)
        await showWatched(p)
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        arrangeRows(byItself: true)
        await extras.later.loadAnime(byItself: true, anew: true)
        await extras.trackerRows.refresh(byItself: true)
    }

    /// `new`, with those of `had` that it lacks where they stood: they didn't answer.
    static func filled(_ new: [ShelfRow], _ had: [ShelfRow]) -> [ShelfRow] {
        var out = new, before: String?
        for r in had {
            if !out.contains(where: { $0.id == r.id }) { out.insert(r, at: before.flatMap { b in out.firstIndex { $0.id == b } }.map { $0 + 1 } ?? 0) }
            before = r.id
        }
        return out
    }

    /// The profile's `BrowseSession`, made again only where what it is made from has changed. `early`: its addons have still to come.
    func startBrowsing(_ p: Profile, descriptors: [JSON.Object], early: Bool = false) async {
        let keys = await browseKeys(p)
        // They are read one after the other: by now another profile's may be on.
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        if !browseStale, let b = browse, b.keys.tmdb == keys.tmdb, b.reads == BrowseSession.reads(settings), b.profile == p {
            // Whoever is on one of its pages stays there.
            if b.early, b.keys == keys { return early ? () : b.take(descriptors, watched: watchedFilms) }
            if !b.early, b.descriptors == descriptors { return }
        }
        browseStale = false
        let b = BrowseSession(profile: p, profiles: profiles, settings: settings, descriptors: descriptors, tmdbKey: keys.tmdb, watched: watchedFilms,
                               model: self, service: HarborEnvironment.serviceURL(environment), keys: keys)
        b.early = early
        browse = b
    }

    private func browseKeys(_ p: Profile) async -> BrowseSession.Keys {
        let main = profiles.first(where: \.isPrimary)?.syncId
        func key(_ field: String) async -> String? { await vault.sealedSetting(await trackers.source(p.syncId, field) == "own" ? p.syncId : main ?? p.syncId, field) }
        return await BrowseSession.Keys(tmdb: key("tmdbKey") ?? environment["HARBOR_DEV_TMDB_KEY"], omdb: key("omdbKey"), mdblist: key("mdblistKey"), torbox: key("tbKey"),
                                        tvdb: key("tvdbKey"), fanart: key("fanartKey"), rpdb: key("rpdbKey"))
    }

    /// The keys or the sign-ins changed: every page is asked for anew with them.
    func browseAgain(byItself: Bool = false) {
        browseStale = true
        refreshHome(byItself: byItself)
    }

    /// Opened from outside, and still to be shown: before there was anyone to open it for, or over a film.
    @ObservationIgnored var linked: OpenedLink?
    @ObservationIgnored var linkedFor: String?
    /// The episode a link was to: its show's page opens on it.
    @ObservationIgnored var asked: (title: String, video: String)?
    /// The episode a show's page was opened at from the history or the calendar, seen or not: for as
    /// long as that page is open and nothing has been played.
    @ObservationIgnored private(set) var pointed: (title: String, at: SeasonEpisode)?
    func pointed(at t: TitleRef) -> SeasonEpisode? { pointed.flatMap { p in names(t.id).contains(p.title) || names(p.title).contains(t.id) ? p.at : nil } }

    /// Goes on by itself; what it is for (`BrowseSession`, the desks) is there until it is through.
    func aside(_ work: @escaping @MainActor () async -> Void) { Task { await work(); withExtendedLifetime(self) {} } }

    private func browseReady(_ byItself: Bool = false) {
        guard let b = browse else { return }
        openLinked()
        extras.sports.check()
        let read = activeKey == nil || libraryUnread ? nil : library, asOf = libraryAsOf
        aside { await b.loadLibrary(read, asOf: asOf) }
        aside { await b.warm() }
        aside { [self] in
            await b.readElsewhere()
            await extras.trackerRows.refresh(byItself: byItself)
        }
    }

    /// What Home is made of where no addon has a catalogue. Its rows are kept by this address.
    static let cinemeta = Addon(base: Stremio.cinemeta, name: "Cinemeta", resources: [], catalogs: [
        Catalog(type: "movie", id: "top", name: "Popular", genres: [], browsable: true),
        Catalog(type: "series", id: "top", name: "Popular", genres: [], browsable: true),
    ])

    /// Each addon's browsable film and show catalogues, in the addons' order; Loaf's own top lists
    /// when none has any, so Home is never bare. `had`: rows that stand there; one that doesn't answer stays.
    /// `answered`: at least one did, where any was asked.
    private func catalogueRows(_ addons: [Addon], had: [ShelfRow] = []) async -> (rows: [ShelfRow], answered: Bool) {
        var wanted: [(Addon, Catalog)] = []
        for a in addons {
            for c in a.catalogs where c.browsable && !CuratedHome.leftOut.contains(c.id) && (c.type == "movie" || c.type == "series") { wanted.append((a, c)) }
        }
        if wanted.isEmpty {
            wanted = Self.cinemeta.catalogs.map { (Self.cinemeta, $0) }
        }
        // Every row is offered in Settings; only the ones that show are asked for.
        let look = homeArrangement
        let own = collectionShelves(), groups = extras.groups.shelves, sources = sourceShelves()
        async let readPins = pinnedShelves()
        async let readFilms = letterboxdShelves()
        let tracked = await extras.trackerRows.shelves()
        async let readTop = extras.later.top()
        var named = wanted.map { a, c in (HomeArrangement.key(addonId: a.id.isEmpty ? a.base : a.id, type: c.type, catalog: c.id), a, c) }
        let foundCurated = await curatedRows(), foundPins = await readPins, foundFilms = await readFilms, top = await readTop, anime = extras.later.anime
        guard !Task.isCancelled else { return ([], false) }
        let pinned = had.isEmpty ? [] : Set(browse.map { PinnedCatalogues(store).rows(.home, $0.browsing).map(\.key) } ?? [])
        let keys = had.isEmpty || !curatesHome ? [] : Set(browse?.browsing.homeRows().map(\.key) ?? [])
        let curated = Self.filled(foundCurated, had.filter { keys.contains($0.id) }), pins = Self.filled(foundPins, had.filter { pinned.contains($0.id) })
        let films = extras.sites.letterboxdOn ? Self.filled(foundFilms, had.filter { $0.addon == "Letterboxd" }) : foundFilms
        if !curated.isEmpty, !flag("homeShowAllAddonRows") {
            let fresh = CuratedHome.fresh(named.map { ($0.0, Self.rowTitle($0.2), $0.2.type) }, beside: curated.map { ($0.title, $0.type) })
            named.removeAll { !fresh.contains($0.0) }
        }
        func offered(_ rows: [ShelfRow], _ from: String?) -> [HomeChoice] { rows.map { HomeChoice(key: $0.key ?? $0.id, name: $0.title, addon: from) } }
        center.homeChoices = groups.map(Self.groupChoice) + offered(sources, nil) + offered(own, tr("Your collections")) + offered(pins, tr("Pinned")) + tracked.map(\.trackedChoice) + offered(top, nil) + offered(films, "Letterboxd") + offered(curated, nil)
            + named.map { HomeChoice(key: $0, name: Self.rowTitle($2), addon: $1.name) } + offered(anime, nil) + extras.later.hiddenChoices
        let order = look.ordered(named.map(\.0)).filter { !look.hidden.contains($0) }.prefix(mostAddonRows)
        let kept = order.compactMap { key in named.first { $0.0 == key } }
        wanted = kept.map { ($0.1, $0.2) }
        let client = client
        askedRows = Set(kept.map(\.0))
        let lists = await withTaskGroup(of: (Int, [Meta]?).self) { group in
            var out = [[Meta]?](repeating: nil, count: wanted.count), rest = wanted.enumerated().makeIterator()
            func ask() { if let (i, (a, c)) = rest.next() { group.addTask { (i, try? await a.id.isEmpty && a.base == Stremio.cinemeta ? client.titles(c.type, c.id) : client.catalog(a.base, type: c.type, id: c.id, name: c.name)) } } }
            // With every catalogue asked for there can be a great many.
            for _ in 0..<16 { ask() }
            for await (i, list) in group { out[i] = list; ask() }
            return out
        }
        guard !Task.isCancelled else { return ([], false) }
        trackedAt = groups.count + sources.count + own.count + pins.count
        let answered = lists.contains { $0 != nil } || foundCurated.contains { !$0.items.isEmpty } || !foundPins.isEmpty || !foundFilms.isEmpty || lists.isEmpty && !curatesHome
        let theirs = wanted.enumerated().compactMap { i, pair -> ShelfRow? in
            let (a, c) = pair, id = "\(a.base)|\(c.type)|\(c.id)"
            guard let list = lists[i] else { return had.first { $0.id == id } }
            var seen = Set<String>()
            let items = list.filter { seen.insert($0.id).inserted }.prefix(40).map(TitleRef.init)
            guard !items.isEmpty else { return nil }
            return ShelfRow(id: id, title: Self.rowTitle(c), addon: a.name, type: c.type, items: Array(items), key: kept[i].0)
        }
        return (groups + sources + own + pins + tracked + top + films + curated + theirs + anime, answered)
    }

    /// How many of the addons' catalogues Home shows (addons.ts).
    private var mostAddonRows: Int { flag("homeShowAllAddonRows") ? 200 : 24 }

    /// The catalogues pinned to Home on the Catalogs page.
    private func pinnedShelves() async -> [ShelfRow] {
        guard let b = browse, !b.isKid else { return [] }
        return await PinnedCatalogues(store).shelves(.home, b.browsing).map { ShelfRow(id: $0.key, title: $0.title, addon: nil, type: "movie", items: $0.items.map(TitleRef.init), key: $0.key) }
    }

    /// The profile's collections that stand on Home, each a row of its own.
    private func collectionShelves() -> [ShelfRow] {
        guard let b = browse, !b.isKid else { return [] }
        return b.collectionRows.ids(.home, of: b.mine.map(\.id)).compactMap { id in b.mine.first { $0.id == id } }.filter { !$0.items.isEmpty }.map { c in
            ShelfRow(id: "collection-\(c.id)", title: c.name, addon: nil, type: "movie", items: c.titles, key: "collection-\(c.id)")
        }
    }

    /// A collection was changed, or put on Home or taken off it.
    func collectionsOnHome() {
        let own = collectionShelves(), before = allRows.filter { $0.id.hasPrefix("collection-") }
        guard own != before else { return }
        allRows = own + allRows.filter { !$0.id.hasPrefix("collection-") }
        center.homeChoices = own.map { HomeChoice(key: $0.key ?? $0.id, name: $0.title, addon: tr("Your collections")) } + center.homeChoices.filter { !$0.key.hasPrefix("collection-") }
        arrangeRows()
    }

    /// Rows of Home's own that came or changed since it was loaded, in place of those `named` alike:
    /// after all others, or over the ones Home is made of.
    func homeTakes(_ rows: [ShelfRow], in named: (String) -> Bool, last: Bool, byItself: Bool = false) {
        allRows.removeAll { named($0.id) }
        let at = last ? allRows.count : allRows.prefix(while: LaterHome.isOver).count
        let before = at > 0 ? allRows[at - 1].key ?? allRows[at - 1].id : nil
        allRows.insert(contentsOf: rows, at: at)
        let choices = rows.map { HomeChoice(key: $0.key ?? $0.id, name: $0.title, addon: nil) }, keys = Set(choices.map(\.key)), hidden = homeArrangement.hidden
        // One that is hidden isn't loaded, and is still offered.
        center.homeChoices.removeAll { named($0.key) && (keys.contains($0.key) || !hidden.contains($0.key)) }
        center.homeChoices.insert(contentsOf: choices, at: last ? center.homeChoices.count : center.homeChoices.firstIndex { $0.key == before }.map { $0 + 1 } ?? 0)
        arrangeRows(byItself: byItself)
    }

    private static func groupChoice(_ r: ShelfRow) -> HomeChoice { HomeChoice(key: r.key ?? r.id, name: r.title, addon: tr("My Groups")) }

    /// A group was changed, or put on Home or taken off it.
    func groupsOnHome() {
        let own = extras.groups.shelves
        guard own != allRows.filter(\.isGroups) else { return }
        let old = Set(allRows.filter(\.isGroups).map(\.id))
        allRows = own + allRows.filter { !$0.isGroups }
        center.homeChoices = own.map(Self.groupChoice) + center.homeChoices.filter { !old.contains($0.key) }
        arrangeRows()
    }

    /// The titles for the big picture, by Settings' choice of where they come from; the addons' own first row otherwise.
    private func heroPicks() async -> [[TitleRef]] {
        guard let b = browse, let feed = HeroFeed(rawValue: setting("heroFeed")?.string ?? "trending"), feed != .classic else { return [] }
        return await extras.hero.lists(feed, b)
    }

    /// Home is kept to some languages: the titles whose own isn't known are asked about, then sorted out together.
    private func languagesLearnt(_ p: Profile, _ byItself: Bool) async {
        guard let b = browse, !b.browsing.options.homeLanguages.isEmpty, await b.learnLanguages(allRows), active?.syncId == p.syncId, !Task.isCancelled else { return }
        arrangeRows(byItself: byItself)
    }

    /// Continue Watching has each anime by the name Settings ask for.
    private func animeNamed(_ p: Profile) async {
        guard let b = browse else { return }
        await b.learnAnimeNames(home.continueWatching.map(\.title.id))
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        let items = b.named(home.continueWatching)
        guard items != home.continueWatching else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home.continueWatching = items }
        home.keep(p.syncId)
    }

    /// Which titles Home's rows may show, by what the profile asked for.
    func rowFilter() -> (TitleRef) -> Bool {
        let languages = browse?.browsing.options.homeLanguages ?? [], released = flag("hideUnreleased"), now = nowMs(), b = browse
        let seen = flag("hideWatchedInCatalogs") ? seenTitles : []
        return { t in
            if seen.contains(t.id) || released && comesLater(released: t.released, year: t.releaseInfo, now: now) { return false }
            guard !languages.isEmpty, let l = b?.language(t.id) else { return true }
            return languages.contains(l)
        }
    }

    /// The rows as the profile arranged them, without what it has seen when it asked for that.
    private func arranged(_ rows: [ShelfRow]) -> [ShelfRow] {
        let look = homeArrangement, fits = rowFilter()
        let byKey = Dictionary(rows.map { ($0.key ?? $0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let out = look.ordered(rows.map { $0.key ?? $0.id }).filter { !look.hidden.contains($0) }.compactMap { key -> ShelfRow? in
            guard var row = byKey[key] else { return nil }
            if let name = look.renamed[key] { row.title = name }
            if !look.addonNames { row.addon = nil }
            row.items = row.items.filter(fits)
            row.ranked = look.numerals.contains(key) && row.items.count >= 10 ? true : nil
            return row.items.isEmpty ? nil : row
        }
        return curatedRowsFinished(out, look)
    }

    /// Films seen, and shows begun.
    private var seenTitles: Set<String> {
        watchedFilms.union(library.filter { $0.type == "series" && ($0.state?.timeOffset ?? 0) > 0 }.map(\.id))
            .union(home.continueWatching.filter { !$0.title.isMovie }.map(\.id))
    }

    private func hero(_ rows: [ShelfRow]) -> [TitleRef] {
        let seen = flag("hideWatchedInHero") ? seenTitles : [], released = flag("hideUnreleased"), now = nowMs()
        func pick(_ lists: [[TitleRef]]) -> [TitleRef] {
            heroTurns(lists, id: \.id) { $0.backdrop != nil && !seen.contains($0.id) && !(released && comesLater(released: $0.released, year: $0.releaseInfo, now: now)) }
        }
        // A row picked on Home itself, before what Settings say.
        if let key = homeArrangement.heroSource, let row = allRows.first(where: { ($0.key ?? $0.id) == key }), case let own = pick([row.items]), !own.isEmpty { return own }
        let pool = pick(heroPool)
        // Fewer slides rather than a row's titles, which nothing says can be watched yet.
        return !pool.isEmpty ? pool : pick([rows.first { $0.isTitles && !$0.isOwnList }?.items ?? rows.first(where: \.isTitles)?.items ?? []])
    }

    /// Home follows a change to its arrangement at once; a row not asked for before is fetched. `byItself`: what came
    /// without anybody asking waits for the hand, and its big picture for the trailer in the one that is there.
    func arrangeRows(byItself: Bool = false) {
        guard rowsOf == active?.syncId else { return }
        let sources = sourceShelves()
        if sources != allRows.filter(\.isFolders) {
            let old = Set(allRows.filter(\.isFolders).map(\.id)), at = allRows.prefix { $0.isGroups }.count
            allRows.removeAll(where: \.isFolders)
            allRows.insert(contentsOf: sources, at: at)
            center.homeChoices.removeAll { old.contains($0.key) }
            center.homeChoices.insert(contentsOf: sources.map { HomeChoice(key: $0.id, name: $0.title, addon: nil) }, at: min(at, center.homeChoices.count))
        }
        owesRows = byItself && rowsHeld
        if owesRows { return }
        let look = homeArrangement, have = Set(allRows.map { $0.key ?? $0.id })
        let rows = arranged(allRows), hero = hero(rows)
        owesHero = byItself && hero != home.hero && heroPlays
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) {
            home.rows = rows
            if !owesHero { home.hero = hero }
        }
        if let p = active { home.keep(p.syncId) }
        if look.ordered(center.homeChoices.map(\.key)).filter({ !look.hidden.contains($0) }).prefix(mostAddonRows).contains(where: { !have.contains($0) && !askedRows.contains($0) }) { refreshHome(byItself: byItself) }
    }

    /// "Popular Movies", "Featured Series": Stremio's catalogue names say only what kind of list it is.
    static func rowTitle(_ c: Catalog, _ words: Words = .current) -> String {
        let name = c.name.isEmpty ? trKey("Popular") : c.name
        let kind = c.type == "movie" ? trKey("Movies") : trKey("Series")
        if name.localizedCaseInsensitiveContains(kind) { return words.text(name) }
        let whole = "\(name) \(kind)"
        _ = [trKey("Popular Movies"), trKey("Popular Series"), trKey("New"), trKey("Featured")]
        let known = words.text(whole)
        // English word order doesn't carry over, so an unknown pair is set side by side.
        return words.language == "en" || known != whole ? known : "\(words.text(kind)) · \(words.text(name))"
    }

    /// For testing without a Settings screen yet: `HARBOR_DEV_ADDONS` (manifest addresses, comma
    /// separated) are added to a profile without a Stremio login, sealed into its vault as Settings would.
    private func seedDevAddons(_ shelf: AddonShelf) async {
        let urls = (environment["HARBOR_DEV_ADDONS"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !urls.isEmpty, vaultStatus == .ready, let before = try? await shelf.read() else { return }
        var next = before
        for url in urls where !before.contains(where: { AddonManager.urlOf($0) == url }) {
            guard let manifest = try? await URLSessionHTTP().send(HTTPRequest("GET", url)).json?.object,
                  let d = AddonManager.descriptor(url: url, manifest: manifest), let added = AddonManager.add(next, d) else { continue }
            next = added
        }
        if next.count != before.count { try? await shelf.write(before: before, next: next) }
    }

    /// `HARBOR_DEV_SETTINGS`, a JSON object laid over the profile's settings for one run.
    static func devSettings(_ s: JSON.Object?, _ environment: [String: String]) -> JSON.Object? {
        guard let raw = environment["HARBOR_DEV_SETTINGS"], let over = (try? JSON(parsing: raw))?.object else { return s }
        var out = s ?? JSON.Object()
        for (k, v) in over { out[k] = v }
        return out
    }

    public func refreshHome() { refreshHome(byItself: false) }
    func refreshHome(byItself: Bool) {
        homeTask?.cancel()
        homeTask = Task { await loadHome(byItself: byItself) }
    }

    /// Command-R and a page's own Refresh: whatever is in front is asked for and built again, and Home behind it.
    public func reload() {
        mind.details.clear()
        guard let p = active, let old = browse, phase == .main, !covered else { return refreshHome() }
        homeTask?.cancel()
        homeTask = Task {
            browseStale = true
            await startBrowsing(p, descriptors: old.descriptors)
            guard !Task.isCancelled, active?.syncId == p.syncId else { return }
            switch place {
            case .live, .vod: extras.live?.reload()
            case .sports: extras.sports.model?.refresh()
            case .addons: Task { await extras.addons.open() }
            default: break
            }
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) {
                if let i = pages.indices.last { pages[i].turn += 1 } else { placeBuilt += 1 }
            }
            await loadHome()
        }
    }

    // MARK: Pages

    public func open(_ title: TitleRef, from rect: CGRect?) { open(title, from: rect.map { PageOrigin(rect: $0, art: title.poster) }) }

    /// A show's page, at this episode of it.
    func open(_ title: TitleRef, at episode: SeasonEpisode?, from origin: PageOrigin? = nil) {
        open(title, from: origin)
        pointed = episode.map { (title.id, $0) }
    }

    public func open(_ title: TitleRef, from origin: PageOrigin? = nil) {
        pointed = nil
        var origin = origin
        // The page grows out of the picture the card shows, which may be the poster in another language.
        if origin?.art == title.poster, let own = browse?.localArt?.known[title.id] ?? nil { origin?.art = own }
        fits(title) { [self, origin] in extras.taste.note(title, .open); open(title.members == nil ? .title(title) : .addonCollection(title), from: origin) }
    }

    /// The sheet over the film takes what is opened from it.
    @ObservationIgnored var aside: ((Page) -> Bool)?

    /// The phone's tabs take the place that is asked for.
    @ObservationIgnored var turnsTo: ((Place) -> Void)?

    /// A kid's profile can search its own age's films and shows: the phone always has the field.
    @ObservationIgnored var childrenSearch = false

    /// A profile comes in or is left: the phone's tabs forget what was open in them.
    @ObservationIgnored var startsOver: (() -> Void)?

    public func open(_ page: Page, from origin: PageOrigin? = nil) {
        // Known by IMDb's list alone: there is no page about them.
        if case .person(let p) = page, p.number < 0 { return }
        if aside?(page) == true { return }
        if case .search = pages.last?.page, !playerCovers, browse?.search.takes(page) == true { return }
        searching = false
        if case .search = pages.last?.page { browse?.search.remember() }
        onward = []
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { pages.append(PageEntry(page: page, origin: origin)) }
    }

    /// The pages left with Back, the last one last: the mouse's other side button opens them again.
    var onward: [PageEntry] = []
    /// Turns when the place that is open is picked again.
    var placeTurn = 0

    @ObservationIgnored private var fitting: Task<Void, Never>?

    /// Somebody pressed, and what decides on it is still being read.
    func saysItLoads() -> Task<Void, Never> { Task { if (try? await Task.sleep(for: .seconds(1))) != nil { say(tr("Loading..."), "hourglass") } } }

    /// Whatever way a title was come by, a child gets only what suits its age.
    func fits(_ title: TitleRef, _ go: @escaping @MainActor () -> Void) {
        guard active?.kid == true else { return go() }
        // Of several presses that wait, the last counts.
        fitting?.cancel()
        if browse?.offered(title) == true { return go() }
        let who = active?.syncId
        fitting = Task {
            // In only just: what says so is being made.
            while browse == nil, isStillIn(who), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            guard let b = browse, !Task.isCancelled else { return }
            let slow = saysItLoads()
            let fits = await b.fits(title)
            slow.cancel()
            guard isStillIn(who), !Task.isCancelled else { return }
            if fits { go() } else { say(tr("That isn't for this profile."), "hand.raised") }
        }
    }

    /// The box in the window's corner: its page goes over whatever is open, once.
    public func openSearch() {
        guard browse != nil, active?.kid == false else { return }
        // Before its page is there, which would take the keyboard from the box otherwise.
        searching = true
        if let i = pages.lastIndex(where: { $0.page == .search }) {
            if i < pages.count - 1 { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { pages.removeSubrange((i + 1)...) } }
        } else {
            onward = []
            withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { pages.append(PageEntry(page: .search)) }
        }
    }

    public func showSources(_ request: SourcesRequest) {
        fits(request.title) { [self] in layOverSources(request) }
    }

    private func layOverSources(_ request: SourcesRequest) {
        _ = aside?(.sources(request))
        onward = []
        withAnimation(Motion.pick(Motion.sources, reduce: reduceMotion)) {
            pages.append(PageEntry(page: .sources(request)))
        }
    }

    /// The sources a playback started from by itself go from under the player, unseen: leaving it
    /// goes back to where Play was pressed.
    func dropSources() {
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard playback != nil, case .sources(let r)? = pages.last?.page, r.auto != nil else { return }
            pages.removeLast()
        }
    }

    public func back() {
        guard var top = pages.last else { return }
        if top.page == .search, browse?.search.stepBack() == true { return }
        if case .editCollection = top.page, holdsLeaving?({ [weak self] in self?.back() }) == true { return }
        if case .title(let t) = top.page, pointed(at: t) != nil { pointed = nil }
        // Opened again, a list of sources is one to pick from: it doesn't start a film by itself.
        if case .sources(var r) = top.page { r.auto = nil; top.page = .sources(r) }
        if top.page != .search { onward.append(top) }
        withAnimation(Motion.pick(top.isSources ? Motion.sources : Motion.close, reduce: reduceMotion)) { _ = pages.removeLast() }
    }

    /// The page just left with Back, as it was opened.
    public func goForward() {
        guard canGoForward, let next = onward.popLast() else { return }
        withAnimation(Motion.pick(next.isSources ? Motion.sources : Motion.open, reduce: reduceMotion)) { pages.append(next) }
    }

    /// A page with something unsaved asks before it goes. Given what was to happen, it says whether that waits.
    @ObservationIgnored var holdsLeaving: ((_ go: @escaping () -> Void) -> Bool)?

    /// The page on top gives its place to this one: the way back is still what lies under it.
    func turn(to page: Page) {
        guard !pages.isEmpty else { return open(page) }
        onward = []
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { pages[pages.count - 1] = PageEntry(page: page, origin: nil) }
    }

    /// The places the sidebar has for this profile.
    public var places: [Place] { sidebar.all.map(\.place) }
    var sidebar: SidebarPlaces { SidebarPlaces(profile: active, locked: locksHold, settings: settings, sports: extras.sports.isOffered) }

    public func backToPlace(_ p: Place) {
        guard places.contains(p) else { return }
        if pages.contains(where: { if case .editCollection = $0.page { true } else { false } }), holdsLeaving?({ [weak self] in self?.backToPlace(p) }) == true { return }
        searching = false
        if p != place { browse?.turns(to: p) }
        onward = []
        withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) {
            pages = []
            place = p
        }
        turnsTo?(p)
    }

    // MARK: Titles

    public func meta(_ ref: TitleRef) async throws -> Meta { try await meta(ref, by: nil) }

    /// `by`: as whoever pressed reads it, who may not be on any more.
    /// `lately`: what was read a little while ago will do, and is kept for the next who asks so (the title page).
    func meta(_ ref: TitleRef, by w: Presser?, lately: Bool = false) async throws -> Meta {
        // A file nobody knows the title of: there is no one to ask.
        if LocalFile.isOwnId(ref.id) || PastedLink.isOwnId(ref.id) { throw CancellationError() }
        let browse = w.map(\.browse) ?? browse, addons = w?.addons ?? addons, settings = w.map(\.settings) ?? settings, cinemeta = w?.cinemeta ?? flag("cinemetaEnabled")
        let ref = await browse?.resolved(ref) ?? ref
        if let b = browse, b.isKid, !b.offered(ref), await !b.fits(ref) { throw CancellationError() }
        let strict = browse?.sources(addons).strict == true
        let from = MetaSources.ordered(addons, settings)
        let question = KeptDetails.Question(profile: active?.syncId, type: ref.type, id: ref.id, addons: from.map(\.base), strict: strict, cinemeta: cinemeta, settings: settings)
        if lately, let had = mind.details.get(question) { return mind.keep(had, for: ref.id) }
        do {
            let m = try await client.meta(from, type: ref.type, id: ref.id, name: ref.name, strict: strict, cinemeta: cinemeta)
            if lately { mind.details.put(m, for: question) }
            return w.map(isOn) == false ? m : mind.keep(m, for: ref.id)
        } catch where strict && ref.isMovie {
            // No installed addon knows the film: what the card said still plays it.
            return Meta(id: ref.id, type: ref.type, name: ref.name, poster: ref.poster, background: ref.background, logo: ref.logo,
                        description: ref.description, releaseInfo: ref.releaseInfo, imdbRating: ref.imdbRating, genres: ref.genres)
        }
    }

    /// What a title is known by, its own id first: it may have been saved under IMDb's number or TMDB's.
    func names(_ id: String) -> [String] { [id, browse?.ids.imdb(id), browse?.ids.tmdb(id)].compactMap { $0 } }

    /// Where the profile left each title: its own places, or the Stremio library's.
    func place(of ref: TitleRef, imdb: String? = nil) async -> LibItem? {
        let ids = idForms(names(ref.id) + (imdb.map { [$0] } ?? []))
        if privateWatching, let p = active {
            return await vault.privatePlaces(p.syncId).first { ids.contains($0.id) }
        }
        // A film's place is the one saved last, whichever id it was under: Continue Watching shows that one.
        if ref.isMovie, let last = library.filter({ $0.type == "movie" && ids.contains($0.id) && ($0.state?.timeOffset ?? 0) > 0 }).max(by: { $0.mtimeMs < $1.mtimeMs }) { return last }
        return findItem(library, type: ref.type, ids: ids)
    }

    /// The episode Play means on a show: `asked`, the one left part-way, or the next to see.
    func opening(_ m: Meta, _ t: TitleRef, place: LibItem?, watched: Set<String>) -> Opening? {
        let special = pointed(at: t)?.season == 0
        let ordered = m.videos.filter { $0.season > 0 || special }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        let partWay = place.flatMap { $0.inProgress(point: point(m.id)) ? $0 : nil }
        return openingEpisode(ordered, watched: watched, asked: asked.flatMap { $0.title == t.id ? $0.video : nil }, pointed: pointed(at: t), place: partWay, last: place, now: nowMs())
    }

    struct Watched { var episodes: Set<String>; var film: Bool }

    /// The open title's watched state, as the Mac decides it (context-watched-state.ts).
    func watched(_ meta: Meta, place: LibItem?) async -> Watched {
        guard let p = active else { return Watched(episodes: [], film: false) }
        let ids = idForms([meta.id] + (meta.imdbId.map { [$0] } ?? []))
        let marks = marksInVault ? await vault.watchedMarks(p.syncId) : WatchedMarks()
        let cloud = marksInStremio ? findItem(library, type: meta.type, ids: ids) : nil
        if meta.type == "movie" {
            let film = ownFilmWatched(ids: ids, marks: marks, place: place, point: point(meta.id))
                || (cloud?.state.map { $0.flaggedWatched > 0 || $0.timesWatched > 0 } ?? false)
            return Watched(episodes: [], film: film)
        }
        return Watched(episodes: episodesWatched(ids: ids, cloud: cloud, videos: meta.videos, marks: marks, place: place, point: point(meta.id)), film: false)
    }

    // MARK: Sources

    func lastSource(_ title: TitleRef) -> LastSource? {
        guard let p = active else { return nil }
        return sourceMemory.get(profile: p.syncId, title: title.id)
    }

    /// `others`: what to try when `s` was started by itself and doesn't come up.
    public func play(_ s: ScoredStream, for request: SourcesRequest, meta: Meta?, others: [ScoredStream]? = nil, standsIn: Bool = false) {
        let startMs = request.startMs ?? resumeMs(request.title, videoId: request.videoId)
        var next = PlaybackRequest(title: request.title, meta: meta, videoId: request.videoId, source: s.parsed, startMs: startMs, others: others)
        next.roomId = request.roomId
        next.standsIn = standsIn
        if asksSubtitles(next) { chooseSubtitles(for: next) } else { start(next) }
    }

    /// The source a title was last played from, so the next time carries on from it.
    func noteSource(_ req: PlaybackRequest) {
        // A saved file is not a source: the one it came from is still the title's last.
        noteHistory(req)
        guard let p = active, req.source != nil || req.home != nil || req.file != nil, !req.isCloudFile, !req.fromPlaylist else { return }
        sourceMemory.put(profile: p.syncId, title: req.title.id,
                         source: LastSource(videoId: req.videoId, url: req.kept, addon: req.addon, bingeGroup: req.bingeGroup))
    }

    /// `docked`: small, over the page it was asked from.
    func start(_ req: PlaybackRequest, docked: Bool = false) {
        pointed = nil
        var req = req
        req.queueId = extras.lineup.claim(req)
        let asked = req
        // Whoever plays something has done with typing.
        searching = false
        noteSource(req)
        extras.continued.played(req)
        if playback == nil { extras.taste.began() }
        // Something else plays in its own window: this takes its place.
        let open = { withAnimation(Motion.pick(Motion.film, reduce: self.reduceMotion)) { self.place(docked: docked); self.playback = asked } }
        guard playback != nil else { return open() }
        extras.party.movingOn { leavePlayer?() }
        nextFrame { if !self.isRemoved { open() } }
    }

    /// Two animated changes that one view reads must not share a turn: the second draws the first as it is
    /// being made, the view reads the old value of its own, and nothing draws the new one.
    func nextFrame(_ work: @escaping () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            work()
        }
    }

    /// Continue Watching: straight back in with the source last played, else as Play does.
    public func resume(_ item: ContinueItem) {
        guard mayPlay(item) else { return open(item.title) }
        launch(SourcesRequest(title: item.title, videoId: item.videoId, startMs: flag("resumePlayback") && item.offsetMs > 5_000 ? item.offsetMs : nil), carriesOn: true)
    }

    /// Where to start a video: the saved place of this very film or episode, when it is not finished.
    func resumeMs(_ title: TitleRef, videoId: String) -> Int? {
        guard flag("resumePlayback") else { return nil }
        return leftMs(title, videoId: videoId)
    }

    public func closePlayer() {
        withAnimation(Motion.pick(Motion.film, reduce: reduceMotion)) { playback = nil }
        FullScreen.shared.playerClosed()
        if let why = leavesAfterFilm {
            Task { await signOut(why) }
            return
        }
        if isRemoved { return nextFrame { self.leaveRemoved() } }
        refreshContinue()
        openLinked()
    }

    /// The sources of what is playing, under the player: there already when it was picked from them.
    func chooseSource(for req: PlaybackRequest) { putList(for: req) }

    /// The list of what plays, under the player, so that leaving it leaves the list. A page that looked by itself
    /// becomes the list; one to pick from stays as it is.
    func putList(for req: PlaybackRequest) {
        let next = SourcesRequest(title: req.title, videoId: req.videoId, episode: req.episode, startMs: req.startMs)
        if case .sources(let r)? = pages.last?.page, r.title.id == req.title.id, r.videoId == req.videoId {
            if r.auto != nil { pages[pages.count - 1] = PageEntry(page: .sources(next)) }
        } else { pages.append(PageEntry(page: .sources(next))) }
    }

    /// The next episode, from the request's own episode list.
    func nextEpisode(after req: PlaybackRequest) -> Video? {
        guard let videos = req.meta?.videos, !videos.isEmpty else { return nil }
        let ordered = videos.filter { $0.season > 0 }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
        guard let i = ordered.firstIndex(where: { $0.id == req.videoId }), i + 1 < ordered.count else { return nil }
        let hidden = flag("episodeHiding") ? active.map { HiddenEpisodes(store, profile: $0.syncId).of(req.meta?.id ?? req.title.id) } ?? [] : []
        return ordered[(i + 1)...].first { !req.holds($0) && !hidden.contains($0.key) }
    }

    // MARK: Progress

    /// Closes what is playing, saving its place. The player sets it while it is up.
    @ObservationIgnored var leavePlayer: (() -> Void)?
    /// The way back out of the player: what is open over the film first.
    @ObservationIgnored var playerBack: (() -> Void)?
    @ObservationIgnored var saving: Task<Void, Never>?
    /// What the trackers are still being told, each in order.
    @ObservationIgnored var telling: [Tracker: Task<Void, Never>] = [:]

    /// Pauses what plays; the player sets it while it is up.
    @ObservationIgnored var restPlayer: (() -> Void)?

    /// The window was closed: nothing plays on unseen.
    public func windowClosed() { leavePlayer?() }

    /// It is only put out of sight while something plays: the film waits in it (window-closed-bridge.tsx).
    public func windowPutAway() -> Bool {
        guard playback != nil, let restPlayer else { return false }
        restPlayer()
        return true
    }

    /// Before quitting: saves the place and gives the write a moment to go out. A slow network
    /// doesn't hold the app open past `limit`.
    public func settle(limit: Duration = .seconds(3)) async {
        // The party first: closing the film would tell it that its host walked out for good.
        await extras.party.quit()
        leavePlayer?()
        await extras.liveDesk.quit()
        if let active, !home.isEmpty { home.write(active.syncId) }
        dock.finish()
        extras.taste.flush()
        async let engineGone: Void = extras.stop()
        defer { log.info("settled") }
        let progress = saving, told = Array(telling.values)
        let saving = Task {
            await flushSettings()
            await progress?.value
            for t in told { await t.value }
            await servers.leaving?.value
            await local.saving?.value
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var waiting: CheckedContinuation<Void, Never>? = done
            let finish = { @MainActor in waiting?.resume(); waiting = nil }
            Task { await saving.value; finish() }
            Task { try? await Task.sleep(for: limit); finish() }
        }
        await engineGone
        extras.usage.flush()
    }

    /// On pause, on close, and every half minute while playing (a minute where the vault keeps it); never
    /// stalls playback. `resting`: paused or closing.
    func saveProgress(_ req: PlaybackRequest, offsetMs: Int, durationMs: Int, resting: Bool = true) {
        guard offsetMs >= 5_000, durationMs > 0, !req.isChannel, active != nil else { return }
        if req.isPlaylistFilm { extras.live?.films.keep(req.videoId, ms: offsetMs, of: durationMs); return }
        if Self.isCloudFile(req.title.id) { return keepCloudPlace(req.title.id, offsetMs: offsetMs, durationMs: durationMs) }
        if let f = req.file { local.place(f.id, offsetMs: offsetMs, durationMs: durationMs) }
        if LocalFile.isOwnId(req.title.id) { return }
        let point = point(req.title.id)
        // A sources list still open under the player starts from here the next time.
        let left = positionFinished(timeOffset: offsetMs, duration: durationMs, point: point) ? nil : offsetMs
        extras.taste.played(req, done: left == nil)
        if left == nil { extras.storage.reachedEnd(req) }
        for i in pages.indices {
            if case .sources(var r) = pages[i].page, r.title.id == req.title.id, r.videoId == req.videoId {
                r.startMs = left
                pages[i].page = .sources(r)
            }
        }
        keepPlace(PlaceNow(req, offsetMs, durationMs, t: nowMs()), title: req.title, videos: req.meta?.videos, resting: resting)
    }

    /// Once the place just left is in the vault, so a page reads it and not the one before.
    func progressSaved() async { await saving?.value }

    /// After the player closes: Continue Watching as the vault now has it.
    func refreshContinue() {
        guard let p = active else { return }
        Task {
            // Read before the save lands, the vault would put the old place back.
            await saving?.value
            guard active?.syncId == p.syncId, libraryIsOurs else { return }
            let items = await gatherContinue(p)
            guard playback == nil, active?.syncId == p.syncId, libraryIsOurs, !items.isEmpty || privateWatching else { return }
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { home.continueWatching = items }
            home.keep(p.syncId)
            browse?.sawMore()
        }
    }

    // MARK: Player settings the profile synced

    var skipSettings: SkipSettings { SkipSettings(settings: settings) }
    /// The language picked in Loaf's settings, kept for the next launch's first screens.
    func speak(_ code: String) {
        let code = Words.normalize(environment["HARBOR_DEV_LANGUAGE"] ?? code)
        guard code != spoken, playback == nil else { return }
        spoken = code
        store.set(code, for: "uiLanguage")
        func write(_ how: Animation?) {
            let old = Words.current
            Words.current = Self.words(code)
            withAnimation(how) { language = code }
            nameRows(after: old)
        }
        guard (code == "ar") != (language == "ar") else { return write(Motion.pick(Motion.quick, reduce: reduceMotion)) }
        // The other way round, the window is built again. Unseen: two split views at once leave the
        // sidebar under the window's buttons.
        guard phase == .main else { return write(nil) }
        Task {
            withAnimation(.easeOut(duration: 0.18)) { turning = true }
            try? await Task.sleep(for: .milliseconds(220))
            if spoken == code { write(nil) }
            refreshHome() // its rows are named as they load
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeOut(duration: 0.3)) { turning = false }
        }
    }

    static func words(_ code: String) -> Words {
        guard let folder = Bundle.main.resourceURL?.appending(path: "Strings") else { return Words(language: "en", table: [:], english: [:]) }
        return Words(language: code, folder: folder)
    }

    var seekShortSec: Double { prefs.seekShortSec }
    var prefs: PlayerPrefs { PlayerPrefs(settings: settings) }
    var autoPlayNext: Bool { prefs.autoPlayNext }
    var nextEpisodeLeadSec: Int { prefs.nextEpisodeLeadSec }
    var seekBackSec: Double { prefs.seekBackSec }
    var seekForwardSec: Double { prefs.seekForwardSec }
    var defaultSpeed: Double { prefs.defaultSpeed }
    var trackDefaults: TrackDefaults { TrackDefaults.from(settings) }
    var playerExtras: PlayerExtras { PlayerExtras(settings: settings) }
}

/// Moments from process start, for the cold-start measurement: printed when HARBOR_TIMING is set.
public enum Timing {
    static let on = HarborEnvironment.current["HARBOR_TIMING"] != nil

    public static func mark(_ what: String) {
        guard on else { return }
        print(String(format: "timing %8.1f ms  %@", sinceStart() * 1000, what))
        fflush(stdout)
    }

    /// Seconds since the process began, from the kernel's start time.
    static func sinceStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_un.__p_starttime
        let began = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return Date().timeIntervalSince1970 - began
    }
}
