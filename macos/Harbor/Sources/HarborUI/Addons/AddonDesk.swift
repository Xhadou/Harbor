import HarborKit
import Observation
import SwiftUI

/// What the Addons page shows and does: the community's directory, the profile's own list, and an addon being
/// installed. It stays while the app runs, so the page is as it was left.
@MainActor
@Observable
final class AddonDesk {
    enum Tab: Hashable { case discover, browse, installed }
    enum Mode: String, CaseIterable { case top, rising, new }

    /// A sheet over the page.
    enum Sheet: Identifiable, Hashable {
        /// Reads what is behind an address, shows it and asks.
        case install(String)
        /// The options of one that is there, set again.
        case manage(JSON.Object)
        /// An addon's own page of options.
        case setup(DirectoryAddon, managed: String?)

        var id: String {
            switch self {
            case .install(let url): "install:\(url)"
            case .manage(let a): "manage:\(AddonManager.urlOf(a) ?? "")"
            case .setup(let a, _): "setup:\(a.url)"
            }
        }
    }

    var tab = Tab.discover
    var query = ""
    var category: String?
    var mode = Mode.top
    var filters = true
    var sheet: Sheet?
    var asksAge = false

    private(set) var categories = AddonDirectory.known
    private(set) var spotlight: (addon: DirectoryAddon, rising: Bool)?
    /// Asked, and the directory had nothing (or didn't answer).
    private(set) var noSpotlight = false
    /// Discover's row, by what it is sorted by; nil while it is read.
    private(set) var rail: [DirectoryAddon]?
    /// The directory didn't answer the last time it was asked for a list.
    private(set) var unreached = false
    /// The blurred colours over Discover's top.
    private(set) var glow: CGImage?
    private(set) var rows: [DirectoryAddon] = []
    private(set) var ended = false
    private(set) var loading = false
    /// Stars of the last day, by the addon's own id.
    private(set) var rose: [String: Int] = [:]
    private(set) var movers: [StarHistory.Mover] = []
    /// The directory by the addons' own ids.
    private(set) var index: [String: DirectoryAddon] = [:]
    private(set) var busy: Set<String> = []
    /// Switched off on this Mac, by address.
    private(set) var off: Set<String> = []

    @ObservationIgnored unowned let app: AppModel
    @ObservationIgnored let directory: AddonDirectory
    @ObservationIgnored private let stars = FileStore("addon-stars")
    @ObservationIgnored private var page = 1
    @ObservationIgnored private var asked: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        directory = AddonDirectory(http: app.outside, store: FileStore("addon-directory"))
    }

    var adult: Bool { app.flag("showAdultAddons") }
    private var profile: String { app.active?.syncId ?? "" }

    // MARK: The profile's own

    /// The account's, then those on this Mac alone.
    var all: [JSON.Object] { (app.center.shelf ?? []) + app.center.here }

    var installed: [JSON.Object] {
        all.filter { !AddonManager.isAlwaysHidden($0) && (adult || !AddonManager.isAdult($0)) }
    }

    func isHere(_ url: String) -> Bool { app.center.here.contains { AddonManager.urlOf($0) == url } }

    /// The one with this id that the profile has.
    func own(_ id: String?) -> JSON.Object? { id.flatMap { id in all.first { AddonManager.idOf($0) == id } } }

    func isOn(_ url: String) -> Bool { !off.contains(url) }

    func turn(_ url: String, on: Bool) {
        AddonSwitches.set(url, on: on, app.secrets, profile)
        withAnimation(Motion.quick) { off = AddonSwitches.off(app.secrets, profile) }
        app.refreshHome()
    }

    func open() async {
        off = AddonSwitches.off(app.secrets, profile)
        await app.readShelf()
        async let c = directory.categories()
        async let r = directory.rising(adult: true)
        let (found, rising) = await (c, r)
        withAnimation(Motion.quick) {
            categories = found
            rose = Dictionary(rising.compactMap { a in a.manifestId.flatMap { id in a.recentStars.map { (id, $0) } } }) { a, _ in a }
        }
        index = await directory.index()
        movers = StarHistory.movers(index, store: stars, now: Date())
    }

    // MARK: Discover

    func pickSpotlight() async {
        guard spotlight == nil else { return }
        let rising = await directory.rising(adult: adult).filter { $0.manifestId != nil }
        var best = (rising.first { $0.background != nil } ?? rising.first).map { ($0, true) }
        if best == nil {
            let top = await directory.list(.top, limit: 14, adult: adult).addons.filter { $0.manifestId != nil }
            best = (top.first { $0.background != nil } ?? top.first).map { ($0, false) }
        }
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) {
            spotlight = best.map { (addon: $0.0, rising: $0.1) }
            noSpotlight = best == nil && !Task.isCancelled
        }
    }

    func fillRail(_ by: Mode) async {
        var found: [DirectoryAddon] = []
        if by == .rising { found = await directory.rising(adult: adult) }
        var reached = true
        if found.isEmpty {
            let p = await directory.list(by == .new ? .new : .top, limit: 40, adult: adult)
            (found, reached) = (p.addons, p.reached)
        }
        guard !Task.isCancelled else { return }
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { rail = Array(found.prefix(24)); unreached = !reached }
    }

    func paintGlow() async {
        guard glow == nil else { return }
        var seen = Set<String>(), logos: [(url: String, seed: Int)] = []
        for a in await directory.list(.top).addons {
            guard let l = AddonManager.logo(a.descriptor), seen.insert(l).inserted else { continue }
            logos.append((l, (a.slug ?? a.id).utf16.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF }))
            if logos.count == AddonGlow.most { break }
        }
        var found: [(image: CGImage, seed: Int)] = []
        for l in logos { if let i = await ImageCache.shared.image(l.url, pixels: 128) { found.append((i, l.seed)) } }
        guard !found.isEmpty, !Task.isCancelled else { return }
        let ready = found, made = await Task.detached(priority: .utility) { AddonGlow.paint(ready) }.value
        withAnimation(.easeOut(duration: app.reduceMotion ? 0 : 0.8)) { glow = made }
    }

    // MARK: Browse

    private var words: String { query.trimmingCharacters(in: .whitespaces) }

    /// Starts the list over: another order, category or word.
    func restart() {
        asked?.cancel()
        page = 1
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { rows = []; ended = false; loading = false }
        more()
    }

    func more() {
        guard !loading, !ended else { return }
        loading = true
        let (mode, words, page, adult) = (mode, words, page, adult)
        let category = words.isEmpty ? category : nil
        asked = Task {
            if page == 1, !words.isEmpty { guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return } }
            var found: [DirectoryAddon], more = false
            if mode == .rising {
                func fits(_ a: DirectoryAddon) -> Bool {
                    (category == nil || a.categories.contains { $0.slug == category }) && (words.isEmpty || a.says(words))
                }
                found = await directory.rising(adult: adult || category == "nsfw").filter(fits)
                if found.isEmpty {
                    if index.isEmpty { index = await directory.index(); movers = StarHistory.movers(index, store: stars, now: Date()) }
                    found = movers.map(\.addon).filter { fits($0) && (adult || !$0.isAdult) }
                }
            } else {
                let p = await directory.list(mode == .new ? .new : .top, page: page, search: words, category: category, adult: adult || category == "nsfw")
                (found, more) = (p.addons, p.more)
                if !Task.isCancelled, unreached == p.reached { withAnimation(Motion.quick) { unreached = !p.reached } }
            }
            guard !Task.isCancelled else { return }
            let there = Set(rows.map(\.id))
            withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) {
                rows += found.filter { !there.contains($0.id) }
                self.page = page + 1
                (ended, loading) = (!more, false)
            }
        }
    }

    /// "+12 / 24h" beside a name.
    func rise(_ a: DirectoryAddon) -> String? {
        guard let id = a.manifestId else { return nil }
        if let n = rose[id] ?? a.recentStars { return "+\(n) / 24h" }
        return mode == .rising ? movers.first { $0.addon.id == a.id }.map { "+\($0.gained) / \($0.days == 1 ? "24h" : "\($0.days)d")" } : nil
    }

    // MARK: For who has no source yet

    /// The directory's best that find films and shows, without those the profile has.
    var offers: [DirectoryAddon] { best.filter { own($0.manifestId) == nil } }
    private var best: [DirectoryAddon] = []
    private(set) var asksForOffers = false

    func offerSources() async {
        guard best.isEmpty, !asksForOffers, app.active?.kid == false else { return }
        asksForOffers = true
        let found = await directory.sources(besides: Set(all.compactMap(AddonManager.idOf)))
        withAnimation(Motion.pick(Motion.open, reduce: app.reduceMotion)) { (best, asksForOffers) = (found, false) }
    }

    // MARK: Installing

    /// From a list: at once, or by its page of options when it has one.
    func install(_ a: DirectoryAddon) {
        if AddonManager.configurable(a.descriptor) { sheet = .setup(a, managed: nil) } else { installAsIs(a) }
    }

    func installAsIs(_ a: DirectoryAddon) {
        guard busy.insert(a.id).inserted else { return }
        Task {
            defer { withAnimation(Motion.quick) { _ = busy.remove(a.id) } }
            // The directory's copy can be old: what is installed is what the addon says now.
            let found = await read(a.url) ?? a.descriptor
            let kept = await apply(found, managed: nil)
            app.say(kept.map { "\(Self.words($0)) · \(AddonManager.nameOf(found))" } ?? tr("Install failed."), kept == nil ? "exclamationmark.triangle" : "checkmark")
        }
    }

    func read(_ url: String) async -> JSON.Object? {
        var q = HTTPRequest("GET", url)
        q.most = System.mostOfAnAddon
        guard let r = try? await app.outside.send(q), (200..<300).contains(r.status), let m = r.json?.object else { return nil }
        return AddonManager.descriptor(url: url, manifest: m)
    }

    /// Where an addon is after it was installed.
    enum Kept { case shelf, here }

    static func words(_ k: Kept) -> String { k == .shelf ? tr("Installed") : tr("Installed locally") }

    /// Once the list holds it, there already included. A new one the account wouldn't take stays on this Mac.
    func apply(_ found: JSON.Object, managed: String?) async -> Kept? {
        var there = false
        let who = app.active?.syncId
        let done = await app.changeAddons(quietly: true) { list in
            let m = AddonInstall.match(found, in: list, managed: managed)
            there = m == .there
            return AddonInstall.apply(found, m, to: list)
        }
        guard app.active?.syncId == who else { return done || there ? .shelf : nil }
        if done || there { app.dropHere(found, managed: managed); return .shelf }
        guard AddonInstall.match(found, in: app.center.shelf ?? [], managed: managed) == .new else { return nil }
        app.keepHere(found, managed: managed)
        return .here
    }

    func remove(_ a: JSON.Object) {
        guard let url = AddonManager.urlOf(a), !busy.contains(url) else { return }
        if app.center.here.contains(where: { AddonManager.urlOf($0) == url }) {
            app.dropHere(a)
            AddonSwitches.set(url, on: true, app.secrets, profile)
            app.say("\(tr("Removed")) · \(AddonManager.nameOf(a))", "checkmark")
            return
        }
        busy.insert(url)
        Task {
            defer { withAnimation(Motion.quick) { _ = busy.remove(url) } }
            if await app.changeAddons({ AddonManager.remove($0, url: url) }) {
                AddonSwitches.set(url, on: true, app.secrets, profile)
                app.say("\(tr("Removed")) · \(AddonManager.nameOf(a))", "checkmark")
            } else { app.say(tr("Couldn't remove. Try again."), "exclamationmark.triangle") }
        }
    }

    /// The other half of the page: like this one, and for the profile's taste.
    func others(_ a: DirectoryAddon) -> (related: [DirectoryAddon], recommended: [DirectoryAddon]) {
        let all = Array(index.values).sorted { ($1.stars, $0.id) < ($0.stars, $1.id) }.filter { adult || !$0.isAdult }
        let by = Dictionary(all.map { ($0.manifestId ?? $0.id, $0) }) { x, _ in x }, list = all.map(\.descriptor)
        let related = AddonAdvice.related(a.descriptor, list), ids = Set(related.compactMap(AddonManager.idOf))
        let own = Set(self.all.compactMap(AddonManager.idOf))
        let more = AddonAdvice.recommended(a.descriptor, list, installed: own, except: ids)
        func rows(_ l: [JSON.Object]) -> [DirectoryAddon] { l.compactMap { AddonManager.idOf($0).flatMap { by[$0] } } }
        return (rows(related), rows(more))
    }
}
