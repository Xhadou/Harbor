import Foundation
import HarborKit
import Testing
@testable import HarborPhone

@MainActor
struct SettingsTests {
    private let app = AppModel(), way = Way(), door = SettingsWay()
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true, lockedTabs: ["library"])
    private let child = Profile(syncId: "t_\(UUID().uuidString)", name: "Child", color: "#60a5fa", isPrimary: false, kid: true)

    private var rows: [SettingsRow] { SettingsCatalog.pages.flatMap(\.tabs).flatMap(\.sections).flatMap(\.rows) }
    /// A row's setting. Names with "#", and the ways to other pages, aren't settings.
    private func field(_ r: SettingsRow) -> String? {
        let id = String(r.id.split(separator: ".").first ?? "")
        return r.id.contains("#") || id == "go" ? nil : id
    }

    private func enter(_ p: Profile) async {
        app.takeProfiles([me, child])
        app.enter(p)
        // The first page comes in a moment later; until then there are no Settings to open.
        for _ in 0..<600 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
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

    /// Each does something on a phone: a file of the phone app or of the rules it shares reads it.
    @Test func everyRowIsReadOnAPhone() throws {
        let ios = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var text = ""
        for dir in ["Sources/HarborPhone", "Sources/HarborKit", "Sources/PhonePlayer"] {
            let root = ios.appending(path: dir).resolvingSymlinksInPath()
            for case let f as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) ?? .init() where f.pathExtension == "swift" {
                // Files that only list settings.
                guard !["SettingsList.swift", "BrowseRows.swift", "ContinueRows.swift", "SettingsCenter.swift", "SettingFields.swift", "ProfileSettings.swift"].contains(f.lastPathComponent) else { continue }
                text += try String(contentsOf: f, encoding: .utf8)
            }
        }
        #expect(text.count > 100_000)
        let scores = Set(TitleScore.Source.allCases.map(\.pageField))
        // The player's search for subtitles reads these three.
        let player: Set = ["opensubtitlesApiKey", "subdlApiKey", "subsourceApiKey"]
        #expect(Set(rows.compactMap(field)).subtracting(player).filter { !scores.contains($0) && !text.contains("\"\($0)\"") }.sorted() == [])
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
