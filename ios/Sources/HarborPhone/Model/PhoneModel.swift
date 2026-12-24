import HarborKit
import OSLog
import SwiftUI
import UIKit

let log = Logger(subsystem: "app.harbor.phone", category: "app")

/// Where the shared Home model keeps what it paints before anything has loaded.
enum AppPaths {
    static let bundleId = Bundle.main.bundleIdentifier ?? "app.harbor.phone"
    static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
}

/// The phone's app: who is signed in, who is watching, and what Home shows. The rules are all
/// HarborKit's; this only calls them in the Mac app's order (HarborUI/AppModel.swift).
@MainActor
@Observable
public final class PhoneModel {
    enum Phase: Equatable { case signIn, who, home }

    private(set) var phase: Phase
    private(set) var profiles: [Profile] = []
    private(set) var active: Profile?
    var home = HomeContent()
    private(set) var loading = false
    private(set) var settings: JSON.Object?
    var playing: Playing?
    /// What the pages are written in; a change writes them anew, from the other side where it reads that way.
    private(set) var language = "en"

    @ObservationIgnored let environment: [String: String]
    @ObservationIgnored let store: any Store = DefaultsStore()
    @ObservationIgnored let harbor: HarborAccount
    @ObservationIgnored let vault: Vault
    @ObservationIgnored let stremio: StremioAPI
    @ObservationIgnored let client = AddonClient()
    @ObservationIgnored let pins: PinStore
    @ObservationIgnored let pinGuard: PinGuard
    @ObservationIgnored let sourceMemory: SourceMemory
    @ObservationIgnored let waiting: StremioWaiting
    @ObservationIgnored private let secrets: any Store
    @ObservationIgnored private let profileSettings: VaultProfileSettings
    @ObservationIgnored private let sessions: Sessions
    @ObservationIgnored private var homeTask: Task<Void, Never>?
    @ObservationIgnored var saving: Task<Void, Never>?

    /// What the profile's watching is read from and written to.
    @ObservationIgnored var addons: [Addon] = []
    @ObservationIgnored var library: [LibItem] = []
    @ObservationIgnored var activeKey: String?
    @ObservationIgnored var privateWatching = true

    public init() {
        let environment = HarborEnvironment.current
        self.environment = environment
        let store = store
        let secrets = KeychainStore(service: AppPaths.bundleId)
        // The keychain outlives a deleted app: what an earlier install left there isn't this one's.
        if store.string("phoneInstalled") == nil {
            for k in secrets.keys { secrets.remove(k) }
            store.set("true", for: "phoneInstalled")
        }
        let harbor = HarborAccount(store: store, secrets: secrets, api: HarborEnvironment.serviceURL(environment))
        let vault = Vault(store: store, secrets: secrets, harbor: harbor)
        self.secrets = secrets
        self.harbor = harbor
        self.vault = vault
        stremio = StremioAPI(http: OutsideHTTP(environment))
        profileSettings = VaultProfileSettings(vault: vault, primary: { harbor.cachedRoster().first(where: \.isPrimary)?.syncId }, local: store)
        pins = PinStore(store: store)
        pinGuard = PinGuard(store: store)
        sourceMemory = SourceMemory(store)
        waiting = StremioWaiting(store)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        sessions = Sessions(store: store, harbor: harbor, device: DeviceDescription(
            name: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", app: "Harbor \(version)", os: "iOS \(v.majorVersion).\(v.minorVersion)"))
        let known = harbor.signedIn && !harbor.ended
        phase = known ? .who : .signIn
        speak(store.string("uiLanguage") ?? Locale.preferredLanguages.first)
        if known {
            profiles = harbor.cachedRoster()
            goStraight()
        }
        Task {
            await harbor.finishSignOut()
            await devSignIn()
            if phase == .who { await refreshAccount() }
        }
    }

    private func speak(_ code: String?) {
        guard let folder = Bundle.main.resourceURL?.appending(path: "Strings") else { return }
        let wanted = Words.normalize(code)
        guard Words.current.language != wanted || language != wanted else { return }
        Words.current = Words(language: wanted, folder: folder)
        language = Words.current.language
    }

    // MARK: Account

    /// Nil when it worked, else what to say.
    func signIn(_ username: String, _ password: String) async -> String? {
        do {
            await vault.rememberPasswordKey(try await harbor.signIn(username: username, password: password))
            await refreshAccount()
            if !goStraight() { withAnimation(Motion.screen) { phase = .who } }
            return nil
        } catch { return Self.said(error) }
    }

    static func said(_ e: Error) -> String { (e as? HarborError).map { tr($0.message) } ?? tr("Something went wrong. Try again.") }

    func refreshAccount() async {
        do { try await pullAccount() } catch {
            log.warning("account pull failed: \(String(describing: error), privacy: .public)")
            if harbor.ended { await signOut(asked: false) }
        }
    }

    private func pullAccount() async throws {
        let account = harbor.accountId
        let docs = try await harbor.state()
        guard harbor.accountId == account else { return }
        profiles = harbor.roster(docs)
        if let a = active { active = profiles.first { $0.syncId == a.syncId } ?? a }
        await vault.ingest(docs)
        do { try await vault.settlePassword(docs) } catch { log.warning("vault key not locked with the password") }
        for p in profiles {
            if let shared = await vault.pin(p.syncId) { pins.take(p.syncId, shared) }
            if let shared = await vault.sharedParentPin(p.syncId) { pins.take(PinStore.parent(p.syncId), shared) }
        }
        if (try? await sessions.settle(docs)) == true { await signOut(asked: false) }
    }

    func signOut(asked: Bool = true) async {
        homeTask?.cancel()
        playing = nil
        if asked {
            await harbor.beginSignOut()
            // Told to the other devices, without holding anyone up.
            await withTaskGroup(of: Void.self) { g in
                g.addTask { [sessions] in await sessions.announceSignOut() }
                g.addTask { try? await Task.sleep(for: .seconds(3)) }
                await g.next()
                g.cancelAll()
            }
        }
        let ended = harbor.ended
        await harbor.signOut(asked: asked)
        // A sign-in the service ended leaves the key: after a reset password it is what locks the vault anew.
        if !ended { await vault.forget() }
        for p in profiles { try? FileManager.default.removeItem(at: HomeContent.file(p.syncId)) }
        withAnimation(Motion.screen) { phase = .signIn }
        clear()
        profiles = []
    }

    private func clear() {
        active = nil; settings = nil; home = HomeContent(); addons = []; library = []; activeKey = nil; privateWatching = true
    }

    // MARK: Who is watching

    /// A child's profile belongs on the Kids pages, which the phone doesn't have yet.
    func mayEnter(_ p: Profile) -> Bool { !p.kid }

    /// Nobody is asked where there is nothing to choose.
    @discardableResult private func goStraight() -> Bool {
        guard let p = WhoPrompt(store).straightTo(profiles, locked: { pins.has($0.syncId) }), mayEnter(p) else { return false }
        enter(p)
        return true
    }

    func enter(_ p: Profile) {
        guard mayEnter(p) else { return }
        homeTask?.cancel()
        clear()
        active = p
        WhoPrompt(store).chose(p.syncId)
        home = HomeContent.cached(p.syncId) ?? HomeContent()
        withAnimation(Motion.screen) { phase = .home }
        homeTask = Task { [weak self] in
            await self?.refreshAccount()
            await self?.loadHome()
        }
    }

    func switchProfile() {
        homeTask?.cancel()
        withAnimation(Motion.screen) { phase = .who }
    }

    func holder(_ p: Profile) -> String { loginHolder(profiles, p.syncId) }
    func point(_ id: String) -> Double? { WatchedPoints(settings: settings).of(anime: animeId(id)) }

    private func readSettings(_ syncId: String) async -> JSON.Object {
        var doc = await profileSettings.read(syncId)
        if doc == nil, let main = profiles.first(where: \.isPrimary)?.syncId, main != syncId { doc = await profileSettings.read(main) }
        return effectiveSettings(profile: doc, device: JSON.Object())
    }

    // MARK: Home

    func loadHome() async {
        guard let p = active else { return }
        loading = true
        defer { loading = false }
        let read = await readSettings(p.syncId)
        guard active?.syncId == p.syncId else { return }
        settings = read
        if let l = read["uiLanguage"]?.string { store.set(l, for: "uiLanguage"); speak(l) }
        let source = holder(p)
        let key = await vault.stremioKey(source)
        activeKey = key
        privateWatching = key == nil || watchesApart(p, among: profiles, settings: read)
        let shelf: AddonShelf = key.map { StremioShelf(key: $0, api: stremio) } ?? HarborShelf(vault: vault, syncId: source)
        await devAddons(shelf)
        if let key { await waiting.send(source, key, stremio) }
        await vault.sendWaiting(p.syncId)
        async let readAddons = (try? await shelf.read()) ?? []
        async let readLibrary: [LibItem]? = key != nil ? try? await stremio.library(key!) : await vault.titles(p.syncId).map(\.item)
        let found = await readAddons.compactMap(Stremio.addonOf), lib = await readLibrary
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        addons = found
        if let lib { library = key == nil ? lib : waiting.over(lib, of: source) }
        let going = lib == nil && !privateWatching ? home.continueWatching : await gatherContinue(p)
        guard active?.syncId == p.syncId, !Task.isCancelled else { return }
        withAnimation(Motion.quick) { home.continueWatching = going }
        await loadRows(p)
        home.keep(p.syncId)
    }

    /// The profile's first rows, in its addons' order. Each takes its place as soon as it is there.
    private func loadRows(_ p: Profile) async {
        var wanted = addons.flatMap { a in a.catalogs.filter { $0.browsable && ($0.type == "movie" || $0.type == "series") }.map { (a, $0) } }
        if wanted.isEmpty {
            let own = Addon(base: Stremio.cinemeta, name: "Cinemeta", resources: [], catalogs: ["movie", "series"].map { Catalog(type: $0, id: "top", name: "Popular", genres: [], browsable: true) })
            wanted = own.catalogs.map { (own, $0) }
        }
        wanted = Array(wanted.prefix(12))
        let client = client, before = home.rows
        var there: [Int: ShelfRow] = [:]
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (i, (a, c)) in wanted.enumerated() { group.addTask { (i, (try? await client.catalog(a.base, type: c.type, id: c.id)) ?? []) } }
            for await (i, list) in group {
                guard active?.syncId == p.syncId, !Task.isCancelled else { return group.cancelAll() }
                let (a, c) = wanted[i]
                guard !list.isEmpty else { continue }
                var seen = Set<String>()
                there[i] = ShelfRow(id: "\(a.base)|\(c.type)|\(c.id)", title: Self.rowTitle(c), addon: a.name, type: c.type,
                                    items: list.filter { seen.insert($0.id).inserted }.prefix(30).map(TitleRef.init))
                // Rows shown from the last visit stay where they are until all have answered.
                if before.isEmpty { show(there) }
            }
        }
        guard active?.syncId == p.syncId, !Task.isCancelled, !there.isEmpty else { return }
        show(there)
    }

    private func show(_ rows: [Int: ShelfRow]) {
        let list = rows.sorted { $0.key < $1.key }.map(\.value)
        let hero = Array((list.first?.items ?? []).filter { $0.backdrop != nil }.prefix(6))
        withAnimation(Motion.quick) {
            if list != home.rows { home.rows = list }
            if hero != home.hero { home.hero = hero }
        }
    }

    static func rowTitle(_ c: Catalog) -> String {
        let words = Words.current, name = c.name.isEmpty ? trKey("Popular") : c.name, kind = c.type == "movie" ? trKey("Movies") : trKey("Series")
        if name.localizedCaseInsensitiveContains(kind) { return words.text(name) }
        let whole = "\(name) \(kind)", known = words.text(whole)
        return words.language == "en" || known != whole ? known : "\(words.text(kind)) · \(words.text(name))"
    }
}
