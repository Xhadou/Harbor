import HarborKit
import SwiftUI

/// Settings while it is open: the page and tab, what is searched for, and the changes on their way
/// to the account. Lives in the model, so a change of language rebuilds the window around it.
@MainActor
@Observable
final class SettingsCenter {
    private(set) var isOpen = false
    /// The button Settings grew out of, in window coordinates: where it shrinks back to.
    var button: CGRect = .zero
    private(set) var page = SettingsCatalog.pages[0].id
    private(set) var tabs: [String: String] = [:]
    /// A page opened from a row (a profile, a filter), over the tab it came from.
    private(set) var inner: [SettingsInner] = []
    /// Whether the last change went further in, or back out: the way the pages slide.
    private(set) var forward = true
    var query = ""
    /// Bumped to put the cursor in the search field.
    var searchAsked = 0
    var showMore: Bool { didSet { store.set(showMore ? "1" : "0", for: "settings.showMore") } }
    /// The row a search result opened, lit for a moment.
    var found: String?
    /// The last thing that went wrong, or right, said under the page.
    private(set) var note: SettingsNote?
    /// The PIN, asked for before Settings opens.
    var asksPin = false
    /// A child's profile is being left, and a grown-up has to say so.
    var asksParent = false
    /// Whom it is left for; nil is the picker.
    @ObservationIgnored var leavingFor: Profile?
    /// The profile whose tab locks its PIN has lifted, until another is chosen.
    var unlocked: String?
    /// What the primary lets the others do.
    var privileges = SecondaryPrivileges.default
    /// How the active profile stands with each tracker.
    var connections: [Tracker: Connection] = [:]
    /// The keys it uses, its own or the primary's, by settings field.
    var keys: [String: KeyState] = [:]
    /// Its Home's arrangement, as synced.
    var homeDoc: JSON.Object?
    /// Its Anime page's, the other pages' as changed since the start, and the page being arranged.
    var animeDoc: JSON.Object?
    var pageLooks: [String: PageRows] = [:]
    var arranging: Place?
    /// Every row Home could show, hidden ones too, by its key and its own name.
    var homeChoices: [HomeChoice] = []
    /// Its Stremio account, as signed in to.
    var stremioUser: JSON.Object?
    /// When the addons on the profile's shelf were last read.
    var shelfRead: Date?
    /// The addon list, as its shelf holds it.
    var shelf: [JSON.Object]?
    /// Addons on this Mac alone, which the Stremio account doesn't hold.
    var here: [JSON.Object] = []
    @ObservationIgnored var shelfTurn: Task<Bool, Never>?

    /// A question over the page.
    var dialog: SettingsDialog?
    /// Bumped when a PIN is set or taken off; the PINs themselves aren't observed.
    var pinsChanged = 0
    @ObservationIgnored var homeSaving: Task<Void, Never>?

    @ObservationIgnored private let store: Store
    @ObservationIgnored fileprivate var waiting: [String: JSON?] = [:]
    @ObservationIgnored fileprivate var waitingFor: String?
    @ObservationIgnored fileprivate var flush: Task<Void, Never>?
    @ObservationIgnored fileprivate var saving: Task<Void, Never>?
    @ObservationIgnored private var noteTask: Task<Void, Never>?

    init(store: Store) {
        self.store = store
        showMore = store.string("settings.showMore") == "1"
    }

    /// Another profile comes in: what is shown of the last one's connections, keys, login and addons goes with it.
    func dropTheirs() {
        connections = [:]; keys = [:]; stremioUser = nil
        homeDoc = nil; animeDoc = nil; homeChoices = []
        shelf = nil; shelfRead = nil; here = []
    }

    fileprivate func set(open: Bool) {
        isOpen = open
        query = ""
        if !open { inner = []; found = nil; note = nil; dialog = nil }
    }

    func tab(of page: SettingsPage) -> SettingsTab {
        page.tabs.first { $0.id == tabs[page.id] } ?? page.tabs[0]
    }

    private func animate(_ change: () -> Void) {
        withAnimation(Motion.pick(Motion.open, reduce: System.reducesMotion), change)
    }

    func show(page id: String, tab: String? = nil, row: String? = nil) {
        let order = SettingsCatalog.pages.map(\.id)
        forward = (order.firstIndex(of: id) ?? 0) >= (order.firstIndex(of: page) ?? 0)
        if SettingsCatalog.page(id)?.more == true { showMore = true }
        animate {
            inner = []
            page = id
            if let tab { tabs[id] = tab } else if row == nil { tabs[id] = nil }
        }
        found = row
    }

    func show(tab: String) {
        guard let p = SettingsCatalog.page(page) else { return }
        let ids = p.tabs.map(\.id)
        forward = (ids.firstIndex(of: tab) ?? 0) >= (ids.firstIndex(of: self.tab(of: p).id) ?? 0)
        animate { inner = []; tabs[page] = tab }
    }

    func push(_ next: SettingsInner) {
        forward = true
        // The way is set a turn before the change, so what leaves takes it too.
        Task { animate { inner.append(next) } }
    }

    func pop() {
        guard !inner.isEmpty else { return }
        forward = false
        Task { animate { _ = inner.popLast() } }
    }

    func say(_ text: String, bad: Bool = false) {
        noteTask?.cancel()
        withAnimation(Motion.quick) { note = SettingsNote(text: text, bad: bad) }
        noteTask = Task {
            try? await Task.sleep(for: .seconds(bad ? 6 : 3))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { note = nil }
        }
    }
}

struct SettingsNote: Equatable {
    var text: String
    var bad: Bool
}

/// A page inside a tab.
enum SettingsInner: Hashable {
    case profile(String)
    case filter(String)
    case plugin(String)
}

/// A key as Settings shows it: whether it is the profile's own choice, and what it holds.
struct KeyState: Equatable {
    var own: Bool
    var value: String?
    var primaryHas: Bool
}

struct HomeChoice: Hashable, Identifiable {
    var key: String
    var name: String
    var addon: String?
    var id: String { key }
}

// MARK: What Settings does to the app

extension AppModel {
    /// Opens Settings, after the PIN when it keeps tabs locked, or closes it when it is open.
    public func toggleSettings() { center.isOpen ? closeSettings() : openSettings() }

    /// A child's profile has no Settings; the primary sets it up from its own.
    public var canOpenSettings: Bool { active?.kid == false && !covered && phase == .main }

    public var canSearch: Bool { active?.kid == false && !covered && phase == .main && !center.isOpen }

    public func openSettings(page: String? = nil, tab: String? = nil) {
        guard canOpenSettings, !center.isOpen else { return }
        if locksHold {
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.asksPin = true }
            return
        }
        if let page { center.show(page: page, tab: tab) }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { center.set(open: true) }
    }

    public func closeSettings() {
        guard center.isOpen else { return }
        withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { center.set(open: false) }
        Task { await flushSettings() }
    }

    /// Settings goes with the profile: closed at once, its changes sent.
    func leaveSettings() {
        center.set(open: false)
        center.asksPin = false
        center.asksParent = false
        center.unlocked = nil
        Task { await flushSettings() }
    }

    func cancelSettingsPin() {
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { center.asksPin = false; center.asksParent = false }
    }

    func settingsPinProved() {
        center.unlocked = active?.syncId
        cancelSettingsPin()
        openSettings()
    }

    /// The profile's tab locks are in force: it has a PIN, and it hasn't been typed for Settings.
    var locksHold: Bool {
        guard let p = active, !p.lockedTabs.isEmpty, pins.has(p.syncId) else { return false }
        return center.unlocked != p.syncId
    }

    /// The button that opens Settings: a lock where that asks for the PIN first.
    var settingsSign: String { locksHold ? "lock" : "gearshape" }

    // MARK: Values

    /// A setting as the profile (or this Mac) has it, else the current app's default.
    func setting(_ key: String) -> JSON? {
        // On, it only counts when it was switched on on a Mac: a title page opens at its top (mac-chrome.ts).
        if key == "resumeDetailScroll", settings?["_macDetailTopV1"]?.looseBool != true { return false }
        // Off is only what the setting began as, unless it was picked here: a picture doesn't pop in by itself.
        if key == "posterEffect", settings?["_macPosterEffectV1"]?.looseBool != true, settings?[key]?.string ?? "off" == "off" { return "fade" }
        // The film's own lettering and its marks stand over it until somebody switches them off here.
        if let picked = Self.onHere[key], settings?[picked]?.looseBool != true { return true }
        return settings?[key] ?? macDefaultSettings[key] ?? deviceDefaults[key]
    }

    /// What the other apps begin with switched off, and what says it was picked here.
    private static let onHere = ["playerTitleLogo": "_macPlayerTitleLogoV1", "showQualityInfo": "_macShowQualityInfoV1"]

    func flag(_ key: String) -> Bool { setting(key)?.looseBool ?? false }

    func change(_ key: String, _ value: JSON?) { change([key: value]) }

    /// Shows a change at once and saves it a moment later, so a slider isn't a hundred writes.
    func change(_ changes: [String: JSON?]) {
        guard let p = active, !changes.isEmpty else { return }
        var changes = changes
        if changes["resumeDetailScroll"] != nil { changes["_macDetailTopV1"] = true }
        if changes["posterEffect"] != nil { changes["_macPosterEffectV1"] = true }
        for (key, picked) in Self.onHere where changes[key] != nil { changes[picked] = true }
        if center.waitingFor != p.syncId, center.waitingFor != nil { Task { await flushSettings() } }
        settings = applied(settings ?? macDefaultSettings, changes)
        center.waiting.merge(changes) { $1 }
        center.waitingFor = p.syncId
        settingsChanged(Set(changes.keys))
        center.flush?.cancel()
        center.flush = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await flushSettings()
        }
    }

    /// Sends what is waiting; done when it is through.
    func flushSettings() async {
        center.flush?.cancel()
        guard let id = center.waitingFor, !center.waiting.isEmpty else { await center.saving?.value; return }
        let changes = center.waiting
        center.waiting = [:]
        center.waitingFor = nil
        let before = center.saving, list = profiles, writer = settingsWriter, center = center
        let task = Task {
            await before?.value
            if !(await writer.write(changes, for: id, among: list)) {
                center.say(tr("Couldn't reach Harbor. Check your connection and try again."), bad: true)
            }
        }
        center.saving = task
        await task.value
    }

    func settingsSaved() async { await center.saving?.value }

    /// The profile's settings with this Mac's beside them, and what hasn't been sent yet over both.
    func readSettings(_ syncId: String) async -> JSON.Object {
        // Without a document of its own a profile uses the primary's, which its first change starts from.
        let main = profiles.first(where: \.isPrimary)?.syncId
        var doc = await profileSettings.read(syncId)
        if doc == nil, let main, main != syncId { doc = await profileSettings.read(main) }
        var stored = await vault.withServices(syncId, primary: main, effectiveSettings(profile: doc, device: device.document(deviceSettingsOwner(profiles, of: syncId))))
        // The one sealed field the screens read as a setting: where the profile's watch parties meet.
        stored["togetherRelayUrl"] = await vault.sealedSetting(syncId, "togetherRelayUrl").map(JSON.string)
        return center.waitingFor == syncId ? applied(stored, center.waiting) : stored
    }

    /// What a change does right away.
    /// `byItself`: on another device.
    func settingsChanged(_ keys: Set<String>, byItself: Bool = false) {
        if keys.contains("uiLanguage"), let l = setting("uiLanguage")?.string { speak(l); refreshHome(byItself: byItself) }
        if keys.contains("trayAlwaysOnTop") { applyWindowLevel() }
        // After the write, so what is read again has it.
        if !keys.isDisjoint(with: BrowseSession.fields) { Task { await flushSettings(); refreshHome(byItself: byItself) } }
        if !keys.isDisjoint(with: Self.homeSettings) { refreshHome(byItself: byItself) }
        if !keys.isDisjoint(with: SimklShelves.fields) { Task { await trackersOnHome(); await extras.trackerRows.refresh() } }
        homeFollows(keys, byItself: byItself)
        extras.settingsChanged(keys)
    }

    private static let homeSettings: Set<String> = ["nonAnimeWatchedThreshold", "animeWatchedThreshold", "hideWatchedInCatalogs", "hideWatchedInHero", "hideUnreleased", "heroFeed", "homeMode", "homeShowAllAddonRows"]

    func applyWindowLevel() { System.keepOnTop(flag("trayAlwaysOnTop")) }

    /// Re-reads the account after a change made to its profiles or its vault.
    func profilesChanged(_ list: [Profile]) {
        withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { takeProfiles(list) }
    }
}

/// This Mac's own fields, where nothing is stored yet (settings/defaults.ts).
let deviceDefaults: JSON.Object = [
    "mpvQuality": "balanced", "mpvHwdec": "auto", "mpvForceYuv420p": false, "mpvBufferSize": "auto", "mpvTweaks": .object([:]),
    "mpvExtraOptions": "", "trayAlwaysOnTop": false, "pauseMinimized": true, "pauseUnfocused": false, "audioDevice": "",
    "playerHdrToSdr": true, "playerDisplayPanel": "auto",
    "localPlaybackMode": "ask", "pipBehavior": "resize", "pipOnLeave": true, "downloadDir": "", "downloadCreateFolders": false, "localSubtitleFolder": "",
    "playerDiskCache": false, "playerDiskCacheDir": "", "playerDiskCacheMaxGb": 5,
    "torrentsDisabled": true, "directTorrentStream": true, "p2pAutoConsent": false,
    "keepStreamDownloadsInBackground": false, "deferTorrentEngine": false, "remoteStreamServerUrl": "", "remoteStreamServerStrict": false,
    "streamCacheDir": "", "streamCacheRetentionHours": 12, "streamCacheMaxGb": 20, "deleteWatchedDownloads": false, "torrentFullDownload": false,
    "playerAnime4k": false, "playerAnime4kAnimeOnly": true, "playerAnime4kMode": "A", "playerAnime4kTier": "hq", "playerAnime4kFolder": "",
    "playerAnime4kIndicator": true, "playerMotionInterp": false,
    "playerShaders": .object([:]), "playerSmartPicture": false, "playerSmartLook": "faithful", "playerSmartStrength": "balanced",
    "playerSmartSharpen": true, "playerSmartLineThinner": true, "playerSmartStepDown": .object([:]),
    "fullscreenMode": "fullscreen", "keepFullscreenOnExit": true, "fullscreenRestorePosition": true, "tvNavigation": true, "playerTvNavigation": false,
    "localAutoScan": true, "localMinFileSizeMb": 50, "episodeAutoScroll": true, "customAppIcon": "", "betaUpdates": false,
]
