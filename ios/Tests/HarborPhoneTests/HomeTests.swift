import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

@MainActor
struct HomeTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id, background: "https://pictures.example/\(id).jpg") }
    private func row(_ id: String, _ n: Int = 3) -> ShelfRow { ShelfRow(id: id, title: id, addon: nil, type: "movie", items: (0..<n).map { film("\(id)\($0)") }, key: id) }
    private func left(_ id: String) -> ContinueItem { ContinueItem(title: film(id), videoId: id, offsetMs: 60_000, durationMs: 600_000) }

    /// Home as the model makes it, of a profile without a Stremio login: these are the rows its lists gave.
    private func home(_ rows: [ShelfRow], _ look: JSON.Object = JSON.Object()) -> AppModel {
        let app = AppModel()
        app.center.homeDoc = look
        app.allRows = rows
        app.arrangeRows()
        return app
    }
    private func ids(_ app: AppModel) -> [String] { app.homeParts.map(\.id) }

    @Test func rowsStandAsTheProfilePlacedThem() {
        let app = home([row("a"), row("b"), row("c")], ["order": ["c", "a"], "hidden": ["b", "hero"]])
        #expect(app.activeKey == nil)
        #expect(ids(app) == ["c", "a"])
    }

    @Test func anEmptyRowIsNotShown() {
        #expect(ids(home([row("a"), row("empty", 0), row("b")], ["hidden": ["hero"]])) == ["a", "b"])
    }

    @Test func continueWatchingIsHiddenOrLeadsAsAsked() {
        let app = home([row("a")])
        app.home.continueWatching = [left("x")]
        #expect(ids(app) == ["hero", "again", "a"])
        app.center.homeDoc = ["cwTop": true]
        #expect(ids(app) == ["again", "hero", "a"])
        app.center.homeDoc = ["hidden": ["cw"]]
        #expect(ids(app) == ["hero", "a"])
        app.home.continueWatching = []
        app.center.homeDoc = JSON.Object()
        #expect(ids(app) == ["hero", "a"])
    }

    @Test func groupsHaveNoWayInYet() {
        var group = row("g")
        group.type = ShelfRow.groups
        #expect(!ids(home([group, row("a")])).contains("g"))
    }

    @Test func aChildHasThePageMadeForItsAgeAndNothingElse() {
        let kid = Profile(syncId: "k", name: "Kid", color: "#fff", isPrimary: false, kid: true)
        #expect(SidebarPlaces(profile: kid, locked: false, settings: nil).all.map(\.place) == [.kids])
        let rows = [BrowseRow(key: "one", title: "One", items: [Meta(id: "tt1", type: "movie", name: "One")]), BrowseRow(key: "none", title: "None", items: [])].map(FeedModel.Row.init)
        #expect(FeedOrder.shown(rows, PageRows()).map(\.key) == ["one"])
    }

    // MARK: The big picture

    @Test func theHeroTurnsOnlyWhenLeftAlone() {
        let free = HeroTurning(count: 5)
        #expect(free.goes)
        for stop in [\HeroTurning.touched, \.covered, \.still, \.spoken] {
            var t = free
            t[keyPath: stop] = true
            #expect(!t.goes)
        }
        #expect(!HeroTurning(count: 1).goes)
        #expect(!HeroTurning(count: 5, shown: false).goes)
    }

    @Test func thePortraitIsAskedForOnceAndKept() async {
        let store = MemoryStore(), asked = Counter()
        let first = Portraits(store)
        #expect(first.picture(film("tt1"), nil) == nil)
        async let a: Void = first.look(for: "tt1") { await asked.up(); try? await Task.sleep(for: .milliseconds(40)); return "https://pictures.example/tall.jpg" }
        // Either may come first: both would get the same.
        async let b: Void = first.look(for: "tt1") { await asked.up(); try? await Task.sleep(for: .milliseconds(40)); return "https://pictures.example/tall.jpg" }
        _ = await (a, b)
        #expect(await asked.n == 1)
        #expect(first.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tall.jpg", tall: true))
        #expect(Portraits(store).picture(film("tt1"), nil)?.tall == true)
    }

    @Test func aFilmAndAShowWithOneNumberKeepTheirOwnPictures() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tmdb:movie:7") { "https://pictures.example/film.jpg" }
        await p.look(for: "tmdb:tv:7") { "https://pictures.example/show.jpg" }
        for known in [p, Portraits(store)] {
            #expect(known.picture(film("tmdb:movie:7"), nil)?.url == "https://pictures.example/film.jpg")
            #expect(known.picture(film("tmdb:tv:7"), nil)?.url == "https://pictures.example/show.jpg")
        }
    }

    @Test func aTitleWithoutAPortraitHasItsUsualPicture() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tt1") { "" }
        #expect(p.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tt1.jpg", tall: false))
        // Asked again the next time: TMDB may have one by then.
        #expect(Portraits(store).picture(film("tt1"), nil) == nil)
    }

    @Test func aLateAnswerDoesNotChangeThePictureUnderSomebodysEyes() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tt1", within: .milliseconds(20)) { try? await Task.sleep(for: .milliseconds(200)); return "https://pictures.example/tall.jpg" }
        #expect(p.picture(film("tt1"), nil)?.tall == false)
        #expect(Portraits(store).picture(film("tt1"), nil)?.tall == true)
    }

    @Test(arguments: [("148 min", 148), ("148", 148), ("2h 28min", 148), ("2 h 28 m", 148), ("1h", 60), ("min 54", 54), ("1h5", 65)])
    func aLengthIsSaidInTheAppsWords(said: String, minutes: Int) { #expect(lengthShown(said) == tr("{n} min", ["n": minutes])) }

    @Test func noLengthIsNotSaid() {
        #expect(lengthShown(nil) == nil)
        #expect(lengthShown("") == nil)
        #expect(lengthShown("N/A") == nil)
    }
}

actor Counter { private(set) var n = 0; func up() { n += 1 } }
