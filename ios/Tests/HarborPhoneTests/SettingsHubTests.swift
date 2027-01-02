import Foundation
import HarborKit
import Testing
@testable import HarborPhone

@MainActor
struct SettingsHubTests {
    private let app = AppModel(store: MemoryStore())
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true)

    @Test func groups() {
        let g = SettingsHub.groups(stremio: true, usage: true)
        #expect(g.map(\.ids) == [["playback", "subtitles", "languages", "home", "titles"], ["harbor", "stremio", "sources", "metadata"], ["storage", "usage", "advanced", "about"]])
        #expect(Array(SettingsHub.groups(stremio: false, usage: false).map(\.ids).dropFirst()) == [["harbor", "sources", "metadata"], ["advanced", "about"]])
        #expect(SettingsHub.shortcuts == ["profiles", "addons", "trackers"])
    }

    /// Every page of the first list is still a tile or a shortcut.
    @Test func nothingIsLeftOut() {
        let shown = Set(SettingsHub.shortcuts + SettingsHub.groups(stremio: true, usage: true).flatMap(\.ids))
        #expect(shown == ["profiles", "harbor", "stremio", "addons", "sources", "metadata", "trackers", "playback", "subtitles", "languages", "home", "titles", "storage", "usage", "advanced", "about"])
        #expect(shown.allSatisfy { SettingsCatalog.page($0) != nil })
    }

    @Test func wideAndColumns() {
        #expect(SettingsHub.wide(["harbor", "sources", "metadata"]) == "harbor")
        #expect(SettingsHub.wide(["advanced", "about"]) == nil)
        #expect(SettingsHub.columns(width: 390, bigText: false) == 2)
        #expect(SettingsHub.columns(width: 820, bigText: false) == 4)
        #expect(SettingsHub.columns(width: 820, bigText: true) == 1)
    }

    @Test func rowsPairUp() {
        #expect(SettingsHub.rows(["playback", "subtitles", "languages", "home", "titles"], columns: 2) == [["playback"], ["subtitles", "languages"], ["home", "titles"]])
        #expect(SettingsHub.rows(["advanced", "about"], columns: 2) == [["advanced", "about"]])
        #expect(SettingsHub.rows(["playback", "subtitles", "languages", "home", "titles"], columns: 4) == [["playback"], ["subtitles", "languages", "home", "titles"]])
        #expect(SettingsHub.rows(["harbor", "sources"], columns: 1) == [["harbor"], ["sources"]])
    }

    @Test func aTileSaysWhatIsChosen() async {
        app.takeProfiles([me])
        app.enter(me)
        for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
        app.change("instantPlay", true)
        #expect(SettingsHub.now("playback", app) == tr("Instant"))
        app.change("instantPlay", false)
        #expect(SettingsHub.now("playback", app) == tr("Pick a source"))
        app.change("subtitlesOffByDefault", true)
        #expect(SettingsHub.now("subtitles", app) == tr("Off"))
        app.change("subtitlesOffByDefault", false)
        app.change("preferredSubLangs", .array([.string("French")]))
        #expect(SettingsHub.now("subtitles", app) == SettingsCatalog.languageName("French", app))
        app.change("preferredSubLangs", .array([]))
        #expect(SettingsHub.now("subtitles", app) == nil)
        app.change("streamSort", "addon")
        #expect(SettingsHub.now("sources", app) == tr("Addon order"))
        #expect(SettingsHub.now("advanced", app) == nil)
    }

    /// From the second step above the usual size, a long word no longer fits half the width.
    @Test func largeTextStacks() {
        #expect(!SettingsHub.stacks(.large))
        #expect(!SettingsHub.stacks(.xLarge))
        #expect(SettingsHub.stacks(.xxLarge))
        #expect(SettingsHub.stacks(.accessibility5))
    }

    /// A swipe from the edge goes back one step: out of a search before it is out of Settings.
    @Test func aSwipeEndsASearchFirst() {
        let door = SettingsWay()
        door.searching = true
        #expect(door.swipeEndsSearch())
        #expect(!door.searching)
        #expect(!door.swipeEndsSearch())
    }
}

@MainActor
struct RecentChangeHookTests {
    private let app = AppModel()
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true)

    /// Only what is changed by hand is remembered, not what arrives from another device.
    @Test func aChangeByHandIsRemembered() async {
        app.takeProfiles([me])
        app.enter(me)
        for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
        app.change("instantPlay", true)
        app.settingsChanged(["streamSort"], byItself: true)
        #expect(RecentChanges(app.store, profile: me.syncId).ids == ["instantPlay"])
    }
}
