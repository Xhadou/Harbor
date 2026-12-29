import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct WayTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id) }

    @Test func eachTabKeepsItsOwnWay() {
        let way = Way()
        way.open(.library)
        #expect(way.steps[.home]?.count == 1)
        way.tab = .search
        way.open(.calendar)
        #expect(way.steps[.search]?.count == 1)
        way.back()
        #expect(way.steps[.search]?.isEmpty == true)
        #expect(way.steps[.home]?.count == 1)
        way.back()
        #expect(way.steps[.search]?.isEmpty == true)
    }

    @Test func pagesTheModelOpensLandOnTheOpenTab() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        way.tab = .discover
        way.open(film("tt1"), from: "row|tt1")
        #expect(way.steps[.discover]?.last?.from == "row|tt1")
        app.open(film("tt2"))
        #expect(way.steps[.discover]?.count == 2)
        #expect(way.steps[.discover]?.last?.from == nil)
        #expect(app.pages.isEmpty)
    }

    @Test func placesOfTheModelFindTheirTab() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        app.turnsTo?(.calendar)
        #expect(way.tab == .library)
        #expect(way.steps[.library]?.map(\.what) == [.place(.calendar)])
        app.turnsTo?(.addons)
        #expect(way.settings?.page == "addons")
        app.turnsTo?(.home)
        #expect(way.tab == .home)
        #expect(way.settings == nil)
    }

    /// In and at Home, with nothing of the network begun.
    private func come(_ app: AppModel, _ id: String) async {
        app.comeIn(Profile(syncId: id, name: id, color: "#fff", isPrimary: false))
        app.stepOut()
        app.go(.main)
        for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// Play, another source and a copy at home look things up first: who comes in meanwhile finds nothing opened.
    @Test func whatWasAskedForOpensOnlyForWhoAsked() async {
        let r = SourcesRequest(title: film("tt1"), videoId: "tt1")
        let item = ContinueItem(title: film("tt1"), videoId: "tt1", offsetMs: 60_000, durationMs: 600_000)
        for changes in [false, true] {
            for ask in 0..<3 {
                let app = AppModel(), way = Way(), a = "a\(UUID())"
                way.app = app
                way.follow(app)
                await come(app, a)
                await app.startBrowsing(app.active!, descriptors: [])
                let file = LocalFile(path: "/none/\(a).mkv", filename: "none.mkv", title: "None", type: .movie, addedAt: 0)
                var online = false
                switch ask {
                case 0: app.playTitle(film("tt1"))
                case 1: app.chooseSource(item)
                default:
                    // Played from the disk where it is there, which has to be looked up.
                    app.settings = ["localPlaybackMode": "local"]
                    app.local.library = LocalLibrary(files: [file], removed: [])
                    app.atHome(r) { online = true }
                }
                if changes {
                    app.comeIn(Profile(syncId: "b\(UUID())", name: "b", color: "#fff", isPrimary: false))
                    app.stepOut()
                }
                for _ in 0..<40 where !changes && app.pages.isEmpty && !online { try? await Task.sleep(for: .milliseconds(10)) }
                if changes { try? await Task.sleep(for: .milliseconds(150)) }
                let opened = online || !app.pages.isEmpty || way.steps.values.contains { !$0.isEmpty }
                #expect(opened == !changes, "asked \(ask)")
            }
        }
    }

    /// What was open under one profile is never on another's stack.
    @Test func whoComesInFindsHomeWithNothingOpen() {
        let app = AppModel(), way = Way()
        way.app = app
        way.follow(app)
        // Not the account's first profile: that one tells its friends and its other devices.
        func who(_ id: String, kid: Bool = false) -> Profile { Profile(syncId: id, name: id, color: "#fff", isPrimary: false, kid: kid, age: kid ? 7 : nil) }
        func goesFar() {
            way.open(film("tt1"), from: "row|tt1")
            way.tab = .discover
            way.open(.movies)
            way.open(film("tt2"), from: "row|tt2")
            way.settings = .init(page: "addons")
            app.desk.tell("A word", "")
            way.next(from: "row|tt3")
        }
        func isHome() -> Bool { way.tab == .home && way.steps.values.allSatisfy(\.isEmpty) && way.settings == nil && app.desk.question == nil }

        app.comeIn(who("adult"))
        #expect(isHome() && !HomePage.isForAge(app))
        goesFar()
        #expect(!isHome())
        app.comeIn(who("child", kid: true))
        #expect(isHome())
        #expect(app.places == [.kids] && HomePage.isForAge(app))
        // The card pressed last was the adult's: the child's first page grows out of nothing.
        app.open(film("tt4"))
        #expect(way.steps[.home]?.last?.from == nil)
        app.comeIn(who("adult"))
        #expect(isHome() && !HomePage.isForAge(app))
        // To the picker, and whoever is chosen there.
        goesFar()
        app.leaveProfile(for: nil)
        #expect(isHome())
        // Nothing of it is asked for: what `enter` began ends with the profile.
        app.stepOut()
    }
}

struct CardSizeTests {
    @Test(arguments: [320, 375, 402, 440] as [CGFloat]) func aRowAlwaysShowsPartOfTheNextCard(page: CGFloat) {
        let free = page - Theme.inset, step = CardSize.poster(page) + Theme.gap
        let shown = free / step
        #expect(shown - shown.rounded(.down) > 0.05)
        #expect(CardSize.wide(page) + Theme.inset + Theme.gap < page)
        #expect(CardSize.across(page) == 3)
        #expect(CardSize.across(874) == 6)
    }
}
