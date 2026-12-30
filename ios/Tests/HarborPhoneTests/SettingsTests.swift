import Foundation
import HarborKit
import SwiftUI
import Synchronization
import Testing
@testable import HarborPhone

@MainActor
struct SettingsTests {
    private let app = AppModel(), way = Way(), door = SettingsWay()
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true, lockedTabs: ["library"])
    private let child = Profile(syncId: "t_\(UUID().uuidString)", name: "Child", color: "#60a5fa", isPrimary: false, kid: true)
    /// On the primary's Stremio account, which it may not manage.
    private let guest = Profile(syncId: "t_\(UUID().uuidString)", name: "Guest", color: "#60a5fa", isPrimary: false, shareWith: "primary")

    private var rows: [SettingsRow] { SettingsCatalog.pages.flatMap(\.tabs).flatMap(\.sections).flatMap(\.rows) }
    /// A row's setting. Names with "#", and the ways to other pages, aren't settings.
    private func field(_ r: SettingsRow) -> String? {
        let id = String(r.id.split(separator: ".").first ?? "")
        return r.id.contains("#") || id == "go" ? nil : id
    }

    private func enter(_ p: Profile) async {
        app.takeProfiles([me, child, guest])
        app.enter(p)
        // The first page comes in a moment later; until then there are no Settings to open.
        for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(app.phase == .main)
    }
    /// What the views do once the model has changed.
    private func settle() { door.turned(SettingsWay.front(app), app, way) }

    // MARK: The rows

    @Test func everyRowWritesASettingTheMacKnows() {
        // Keys are sealed in the vault; the services are kept only once one was changed.
        let known = Set(macDefaultSettings.keys).union(deviceDefaults.keys).union(keyFields).union(["streaming"])
        #expect(rows.compactMap(field).filter { !known.contains($0) } == [])
    }

    /// What the phone app and the rules it shares are written in, without the files that only list settings.
    private nonisolated static func written() throws -> Data {
        let ios = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var text = Data()
        for dir in ["Sources/HarborPhone", "Sources/HarborKit", "Sources/PhonePlayer"] {
            let root = ios.appending(path: dir).resolvingSymlinksInPath()
            for case let f as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) ?? .init() where f.pathExtension == "swift" {
                // Files that only list settings.
                guard !["SettingsList.swift", "BrowseRows.swift", "ContinueRows.swift", "SettingsCenter.swift", "SettingFields.swift", "ProfileSettings.swift"].contains(f.lastPathComponent) else { continue }
                text += try Data(contentsOf: f)
            }
        }
        #expect(text.count > 100_000)
        return text
    }

    /// Read away from the main actor, which the other suites wait for.
    private static func source() async throws -> Data { try await Task.detached { try written() }.value }

    /// Each does something on a phone: a file of the phone app or of the rules it shares reads it.
    @Test func everyRowIsReadOnAPhone() async throws {
        let named = Set(try await Self.source().split(separator: UInt8(ascii: "\"")).map { String(decoding: $0, as: UTF8.self) }), scores = Set(TitleScore.Source.allCases.map(\.pageField))
        #expect(Set(rows.compactMap(field)).filter { !scores.contains($0) && !named.contains($0) }.sorted() == [])
    }

    /// The rows of a profile's own page, which no catalogue lists: each by the words that act on it.
    @Test func whatAProfilesPageSetsIsReadOnAPhone() async throws {
        let text = try await Self.source()
        let acts = ["age": ".kid(age: profile.age", "daily limit": "curfewReached($0.curfewMinutes", "locked tabs": "profile?.lockedTabs.contains", "shared settings": "?.settingsLinked == false",
                    "asks before opening": "pins.has(next.syncId)", "whose Stremio": "profile.shareWith == nil || allows", "adding profiles": "allows(.addProfiles)", "Harbor account": "allows(.harborAccount)", "Stremio account": "allows(profile, privileges, .stremioAccount)"]
        #expect(acts.filter { text.range(of: Data($0.value.utf8)) == nil }.keys.sorted() == [])
        #expect(text.range(of: Data("private(set) var app: AppModel? { didSet { curfew = app.map { Curfew($0) }".utf8)) != nil)
    }

    @Test func aRowsChangeIsReadBack() async {
        await enter(me)
        for r in rows where field(r) != nil {
            guard case .toggle = r.control, !["streamFilterLevel", "streamSort", "homeMode", "streaming"].contains(r.id), !keyFields.contains(r.id) else { continue }
            let before = (r.get?(app) ?? app.setting(r.id))?.looseBool ?? false
            if let set = r.set { set(app, .bool(!before)) } else { app.change(r.id, .bool(!before)) }
            #expect((r.get?(app) ?? app.setting(r.id))?.looseBool == !before, "\(r.id)")
        }
    }

    @Test func aScoreTurnedOnIsSeenWhereAllWereHidden() async throws {
        await enter(me)
        app.change("showDetailRatings", false)
        let row = try #require(SettingsCatalog.row(TitleScore.Source.imdb.pageField))
        #expect(row.get?(app) == false)
        row.set?(app, true)
        #expect(row.get?(app) == true)
        #expect(SettingsCatalog.row(TitleScore.Source.rt.pageField)?.get?(app) == false)
    }

    @Test func noRowIsForAWindowOrAKeyboard() {
        let mac = ["tray", "fullscreen", "mpvQuality", "mpvHwdec", "discord", "iptv", "sports", "together", "hotkey", "dock", "pip"]
        #expect(rows.compactMap(field).filter { f in mac.contains { f.lowercased().hasPrefix($0.lowercased()) } } == [])
    }

    // MARK: Finding

    @Test func theMacsNamesForPagesLeadToThePhones() {
        #expect(SettingsCatalog.way(to: "streaming") == [.page("sources")])
        #expect(SettingsCatalog.way(to: "advanced", tab: "metadata") == [.page("metadata")])
        #expect(SettingsCatalog.way(to: "account", tab: "stremio") == [.page("stremio")])
        #expect(SettingsCatalog.way(to: "account", tab: "addons") == [.page("addons")])
        #expect(SettingsCatalog.way(to: "home.rows") == [.page("home"), .page("home.rows")])
        #expect(SettingsCatalog.way(to: "trackers.trakt") == [.page("trackers"), .page("trackers.trakt")])
        #expect(SettingsCatalog.way(to: "root") == [])
        #expect(SettingsCatalog.way(to: "live") == [])
    }

    @Test func aSearchFindsARowByItsName() async {
        await enter(me)
        let hits = SettingsCatalog.hits(app), found = SettingsCatalog.search(hits).matches("auto-play next").map { hits[$0] }
        #expect(found.first?.row.id == "autoPlayNextEpisode")
        #expect(found.first?.page.id == "playback")
        #expect(SettingsCatalog.search(hits).matches("zzzz").isEmpty)
    }

    // MARK: What a profile may not see

    private nonisolated static let addonStops: [Stop] = [.page("addons"), .addon([:]), .listed(DirectoryAddon(descriptor: [:])), .addonOrder, .directory]

    @Test(arguments: addonStops) func addonsAreClosedToWhoMayNotManageThem(stop: Stop) async {
        await enter(guest)
        #expect(stop.refused(app) == tr("Stremio account credentials, install links, and synced addons are restricted to the primary profile."))
        #expect(!SettingsCatalog.hits(app).contains { $0.page.id == "addons" })
        // By the model's own way there, too: a link, or a page that sends to Addons.
        door.asked(.init(page: "addons"), app, way)
        settle()
        #expect(door.path.last?.refused(app) != nil)
    }

    /// The first Play with nowhere to look asks for an addon: only who may add one.
    @Test func onlyWhoMayAddAnAddonIsAskedForOne() async {
        await enter(guest)
        #expect(app.canOpenSettings && !app.mayAddAddons)
        await enter(me)
        #expect(app.mayAddAddons)
    }

    @Test(arguments: addonStops) func addonsAreOpenToThePrimary(stop: Stop) async {
        await enter(me)
        #expect(stop.refused(app) == nil)
        #expect(SettingsCatalog.hits(app).contains { $0.page.id == "addons" })
    }

    // MARK: A key

    /// The page of a key, on screen.
    private func shows(_ draft: KeyDraft, _ field: String) throws -> Drawn {
        let row = try #require(SettingsCatalog.keyRow(field))
        return Drawn(NavigationStack { KeyPage(row: row, draft: draft) }.environment(app), CGSize(width: 402, height: 874))
    }

    /// The profile's own keys come a moment after it does, and stand for whatever was put there before.
    private func keysRead() async { await until { !app.center.keys.isEmpty } }

    @Test func aKeyLeftUnsavedIsThrownAway() async throws {
        await enter(me)
        await keysRead()
        app.center.keys["tmdbKey"] = KeyState(own: true, value: "kept", primaryHas: false)
        let draft = KeyDraft("tmdbKey"), page = try shows(draft, "tmdbKey")
        await until { draft.text == "kept" }
        draft.text = "typed"
        #expect(draft.ready(app))
        page.show(Color.black)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!draft.busy && !draft.failed)
        #expect(app.center.keys["tmdbKey"]?.value == "kept")
        // The page opened again begins with what is kept.
        let next = KeyDraft("tmdbKey")
        next.start(app)
        #expect(next.text == "kept")
    }

    @Test func whileThePrimarysIsUsedNothingIsSaved() async throws {
        await enter(guest)
        await keysRead()
        app.center.keys["tmdbKey"] = KeyState(own: true, value: nil, primaryHas: true)
        let draft = KeyDraft("tmdbKey"), page = try shows(draft, "tmdbKey")
        defer { _ = page }
        try await Task.sleep(for: .milliseconds(200))
        draft.text = "typed"
        #expect(draft.ready(app))
        app.center.keys["tmdbKey"] = KeyState(own: false, value: nil, primaryHas: true)
        await until { draft.text.isEmpty }
        #expect(draft.text.isEmpty && !draft.ready(app))
        draft.text = "typed"
        #expect(await !draft.save(app))
        #expect(!draft.failed && app.center.keys["tmdbKey"]?.own == false)
    }

    private func until(_ so: () -> Bool) async { for _ in 0..<1500 where !so() { try? await Task.sleep(for: .milliseconds(20)) } }

    // MARK: Who was signed in on other pages

    @Test func theNextProfileFindsNoSignInOfTheLast() async {
        let forgot = Mutex(0), way = Way(door: door) { forgot.withLock { $0 += 1 } }
        way.app = app
        way.follow(app)
        await enter(me)
        await until { forgot.withLock(\.self) > 0 }
        door.path = [.page("trackers")]; door.connects = .trakt
        app.extras.addons.sheet = .install("https://a.example/manifest.json")
        let before = forgot.withLock(\.self)
        app.switchProfile()
        await until { forgot.withLock(\.self) > before }
        #expect(forgot.withLock(\.self) > before)
        #expect(door.path.isEmpty && door.connects == nil && app.extras.addons.sheet == nil)
        app.enter(guest)
        let again = forgot.withLock(\.self)
        await app.signOut(.deleted)
        await until { forgot.withLock(\.self) > again }
        #expect(forgot.withLock(\.self) > again)
    }

    private let signIn = URL(string: "https://a.example/sign-in")

    @Test func aPageToSignInOnComesOnceTheLastSignInIsForgotten() async {
        var forgotten = 0
        let pages = SignInPages(store: MemoryStore()) {
            try? await Task.sleep(for: .milliseconds(60))
            forgotten += 1
        }
        let sheet = SignInDoor(pages)
        await sheet.open(signIn)
        #expect(sheet.page?.url == signIn && forgotten == 0)
        sheet.page = nil
        let next = Task { await sheet.open(signIn) }
        await until { sheet.busy }
        #expect(sheet.page == nil)
        await next.value
        #expect(sheet.page?.url == signIn && forgotten == 1 && !sheet.busy)
    }

    /// Safari never answers.
    @Test func aPageToSignInOnNeverComesUncleared() async {
        let pages = SignInPages(store: MemoryStore()) { try? await Task.sleep(for: .seconds(20)) }
        pages.opens()
        let sheet = SignInDoor(pages, limit: .milliseconds(50))
        await sheet.open(signIn)
        #expect(sheet.failed && sheet.page == nil && !sheet.busy)
    }

    @Test func safariIsAskedToForgetOnlyAfterAPageOfItsOwn() async {
        let store = MemoryStore()
        var forgotten = 0
        func started() -> SignInPages { SignInPages(store: store) { forgotten += 1 } }
        // A plain start, and a profile entered.
        let pages = started(), way = Way(door: door) { await pages.forget() }
        way.app = app
        way.follow(app)
        await enter(me)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(forgotten == 0)
        await SignInDoor(pages).open(signIn)
        // The app was ended with the page open.
        await started().forget()
        #expect(forgotten == 1)
        await started().forget()
        #expect(forgotten == 1)
    }

    @Test func aPageOpenedDuringAClearingIsForgottenToo() async {
        var forgotten = 0
        let pages = SignInPages(store: MemoryStore()) { try? await Task.sleep(for: .milliseconds(80)); forgotten += 1 }
        pages.opens()
        let first = Task { await pages.forget() }
        try? await Task.sleep(for: .milliseconds(20))
        pages.opens()
        await first.value
        await pages.forget()
        #expect(forgotten == 2)
    }

    /// The session ends under a page of Safari's: it goes after the clearing, and leaves something again.
    @Test func aPageStillOpenAsASessionEndsIsForgottenNextTime() async throws {
        var forgotten = 0
        let store = MemoryStore(), pages = SignInPages(store: store) { forgotten += 1 }
        let drawn = Drawn(SafariOnly(url: try #require(signIn), pages: pages) { EmptyView() }, CGSize(width: 160, height: 240))
        await until { store.string("opened") != nil }
        await pages.forget()
        #expect(forgotten == 1 && store.string("opened") == nil)
        drawn.show(EmptyView())
        await until { store.string("opened") != nil }
        await pages.forget()
        #expect(forgotten == 2)
    }

    // MARK: An addon by its address

    @Test func whatIsNoAddressKeepsItsWords() async {
        let entry = AddonEntry("")
        entry.link = "no address"
        await entry.read(app)
        #expect(entry.problem == tr("Couldn't read that addon URL.") && entry.found == nil && !entry.busy)
        // Said until something else is typed.
        entry.link = "no address"
        #expect(entry.problem != nil)
        entry.link = "no address."
        #expect(entry.problem == nil)
    }

    /// The address was changed while the first was being read: what comes of it isn't shown, nor installed.
    @Test func onlyWhatStandsThereIsFound() async throws {
        await enter(me)
        let web = try await Loopback { _ in
            Thread.sleep(forTimeInterval: 0.3)
            return .text(#"{"id":"a","name":"a","version":"1.0.0","resources":[],"types":[],"catalogs":[]}"#, type: "application/json")
        }
        let entry = AddonEntry("\(web.origin)/a/manifest.json"), first = Task { await entry.read(app) }
        await until { entry.busy }
        entry.link = "\(web.origin)/b/manifest.json"
        await first.value
        #expect(entry.found == nil && !entry.busy)
        await entry.read(app)
        #expect(entry.found != nil)
    }

    @Test func anAnswerTooLongForAnAddonIsNone() async throws {
        await enter(me)
        func manifest(_ name: String, _ bytes: Int) -> Data { Data(#"{"id":"\#(name)","name":"\#(name)","version":"1.0.0","resources":[],"types":[],"catalogs":[],"description":""#.utf8) + Data(repeating: 97, count: bytes) + Data(#""}"#.utf8) }
        let small = manifest("small", 1000), large = manifest("large", System.mostOfAnAddon ?? 0)
        let web = try await Loopback { r in .init(headers: ["Content-Type": "application/json"], body: r.path.hasPrefix("/large") ? large : small) }
        let entry = AddonEntry("\(web.origin)/small/manifest.json")
        await entry.read(app)
        #expect(entry.problem == nil && entry.found.map(AddonManager.nameOf) == "small")
        entry.link = "\(web.origin)/large/manifest.json"
        #expect(entry.found == nil)
        await entry.read(app)
        #expect(entry.found == nil && entry.problem == tr("Couldn't read that addon URL."))
    }

    // MARK: What is said about others' work

    @Test func thePhoneNamesOnlyWhatItUses() {
        let named = Set(Credits.shelves(.phone).flatMap(\.all).map(\.name)), mac = Set(Credits.groups.flatMap(\.all).map(\.name))
        #expect(named.isDisjoint(with: ["Plex", "Jellyfin", "Emby", "Google Cast", "Roku", "DLNA", "ESPN", "Discord", "OpenRouter", "librqbit", "yt-dlp"]))
        #expect(named.isSuperset(of: ["mpv", "FFmpeg", "Stremio", "Trakt", "The Movie Database"]) && mac.contains("yt-dlp") && !mac.contains("dav1d"))
        #expect(Credits.shelves(.phone).allSatisfy { !$0.all.isEmpty })
    }

    @Test func everyLibrarysLicenceCanBeRead() {
        let parts = Credits.shelves(.phone).flatMap(\.all).filter { !$0.licence.isEmpty }
        let texts = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "App/Harbor/Licences")
        #expect(parts.count > 15)
        for name in parts.map(\.name) + [LicencePage.own, LicencePage.all] {
            let p = LicencePage.part(name)
            #expect(URL(string: p.page)?.scheme == "https", "\(name)")
            for t in p.texts {
                let all = (try? String(contentsOf: texts.appending(path: "\(t).txt"), encoding: .utf8)) ?? "", shown = LicencePage.read(t, in: texts)
                #expect(all.count > 400 && shown.flatMap { $0.split(whereSeparator: \.isWhitespace) } == all.split(whereSeparator: \.isWhitespace), "\(name): \(t)")
                #expect(shown.count > 1)
            }
        }
    }

    // MARK: The way in

    @Test func thePageAskedForIsOpenedAfterThePin() async {
        app.pins.set(me.syncId, "1234")
        await enter(me)
        way.settings = .init(page: "metadata")
        door.asked(way.settings, app, way)
        #expect(SettingsWay.front(app) == .pin)
        app.settingsPinProved()
        settle()
        #expect(SettingsWay.front(app) == .settings)
        #expect(door.path == [.page("metadata")])
        door.asked(nil, app, way)
        settle()
        #expect(SettingsWay.front(app) == nil && way.settings == nil)
    }

    @Test func aPinNotTypedOpensNothing() async {
        app.pins.set(me.syncId, "1234")
        await enter(me)
        door.asked(.init(page: "metadata"), app, way)
        door.asked(nil, app, way)
        settle()
        #expect(SettingsWay.front(app) == nil)
        app.pins.clear(me.syncId)
        door.asked(.init(), app, way)
        settle()
        #expect(door.path.isEmpty)
    }

    @Test func whatOpensSettingsWhileItIsOpenTurnsThePage() async {
        await enter(me)
        door.asked(.init(), app, way)
        settle()
        #expect(door.path.isEmpty)
        door.asked(.init(page: "addons"), app, way)
        #expect(door.path == [.page("addons")])
    }

    @Test func aChildHasNoSettings() async {
        await enter(child)
        way.settings = .init(page: "addons")
        door.asked(way.settings, app, way)
        #expect(SettingsWay.front(app) == nil && way.settings == nil)
    }

    @Test func switchingProfilesClosesSettings() async {
        await enter(me)
        door.asked(.init(page: "playback"), app, way)
        settle()
        #expect(door.path == [.page("playback")])
        door.connects = .trakt
        app.switchProfile()
        settle()
        #expect(SettingsWay.front(app) == nil && way.settings == nil)
        door.forget(app)
        #expect(door.path.isEmpty && door.connects == nil && door.found == nil)
    }

    @Test func aDraggedAddonGoesPastThoseBetween() {
        let list: [JSON.Object] = ["a", "b", "c", "d"].map { ["transportUrl": .string("https://\($0).example/manifest.json")] }
        func order(_ url: String, _ by: Int) -> String { AddonManager.drag(list, url: "https://\(url).example/manifest.json", by: by).compactMap { AddonManager.urlOf($0).map { String($0.dropFirst(8).prefix(1)) } }.joined() }
        #expect(order("a", 3) == "bcda")
        #expect(order("d", -2) == "adbc")
    }

    @Test func whatAnAddonGivesIsSaidInTheAppsWords() {
        func addon(_ about: String?) -> JSON.Object { ["manifest": .object(["description": about.map { .string($0) } ?? .null, "resources": .array([.string("catalog"), .string("stream")])])] }
        #expect(AddonWords.line(addon(nil)) == "\(tr("Catalogs")) · \(tr("Streams"))")
        #expect(AddonWords.line(addon("films from a shelf. And more.")) == "Films from a shelf")
        #expect(AddonWords.known("something") == "Something")
    }
}
