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

    /// Trakt's rows, come late, arrange Home once more: under who is in by then, whose own rows aren't there yet.
    @Test func oneProfilesRowsAreNeverArrangedUnderAnother() async {
        func who(_ id: String) -> Profile { Profile(syncId: id, name: id, color: "#fff", isPrimary: false) }
        let app = AppModel(), b = "b\(UUID())"
        app.comeIn(who("a\(UUID())"))
        app.stepOut()
        app.allRows = [row("trakt-watchlist"), row("films")]
        let late = Task { await app.trackersOnHome() }
        app.comeIn(who(b))
        app.stepOut()
        await late.value
        app.arrangeRows()
        #expect(app.home.rows.isEmpty && app.home.hero.isEmpty && app.allRows.isEmpty)
        #expect(HomeContent.cached(b)?.rows.isEmpty != false)
        app.stepOut()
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
        for stop in [\HeroTurning.touched, \.covered, \.still, \.spoken, \.away] {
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
        async let a: Void = first.look(for: "tt1") { await asked.up(); try? await Task.sleep(for: .milliseconds(40)); return Textless(tall: "https://pictures.example/tall.jpg") }
        // Either may come first: both would get the same.
        async let b: Void = first.look(for: "tt1") { await asked.up(); try? await Task.sleep(for: .milliseconds(40)); return Textless(tall: "https://pictures.example/tall.jpg") }
        _ = await (a, b)
        #expect(await asked.n == 1)
        #expect(first.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tall.jpg", tall: true))
        #expect(Portraits(store).picture(film("tt1"), nil)?.tall == true)
    }

    @Test func aFilmAndAShowWithOneNumberKeepTheirOwnPictures() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tmdb:movie:7") { Textless(tall: "https://pictures.example/film.jpg") }
        await p.look(for: "tmdb:tv:7") { Textless(tall: "https://pictures.example/show.jpg") }
        for known in [p, Portraits(store)] {
            #expect(known.picture(film("tmdb:movie:7"), nil)?.url == "https://pictures.example/film.jpg")
            #expect(known.picture(film("tmdb:tv:7"), nil)?.url == "https://pictures.example/show.jpg")
        }
    }

    @Test func aTitleWithoutAPortraitHasItsUsualPicture() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tt1") { Textless() }
        #expect(p.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tt1.jpg", tall: false))
        // The next launch shows that at once, and asks again: TMDB may have one by then.
        let next = Portraits(store)
        #expect(next.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tt1.jpg", tall: false))
        await next.look(for: "tt1") { Textless(tall: "https://pictures.example/tall.jpg") }
        #expect(Portraits(store).picture(film("tt1"), nil)?.tall == true)
    }

    @Test func aLateAnswerIsForTheTitlesNextTime() async throws {
        let store = MemoryStore(), p = Portraits(store), tall = Portraits.Picture(url: "https://pictures.example/tall.jpg", tall: true)
        let (held, answer) = AsyncStream.makeStream(of: Never.self)
        await p.look(for: "tt1", within: .milliseconds(20)) { for await _ in held {}; return Textless(tall: "https://pictures.example/tall.jpg") }
        // One that is slow doesn't hold up the next.
        #expect(Portraits(store).picture(film("tt1"), nil) == nil)
        #expect(p.picture(film("tt1"), nil)?.tall == false)
        answer.finish()
        for _ in 0..<400 where Portraits(store).picture(film("tt1"), nil) == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Portraits(store).picture(film("tt1"), nil) == tall)
        // Not under somebody's eyes, but as soon as it is off the screen.
        await p.look(for: "tt1") { nil }
        #expect(p.picture(film("tt1"), nil)?.tall == false)
        await p.look(for: "tt1", unseen: true) { nil }
        #expect(p.picture(film("tt1"), nil) == tall)
    }

    @Test func whatCouldNotBeAskedIsAskedAgain() async {
        let p = Portraits(MemoryStore())
        await p.look(for: "tt1") { nil }
        #expect(p.picture(film("tt1"), nil)?.tall == false)
        await p.look(for: "tt1") { Textless(tall: "https://pictures.example/tall.jpg") }
        await p.look(for: "tt1", unseen: true) { nil }
        #expect(p.picture(film("tt1"), nil)?.tall == true)
    }

    @Test func aPictureThatIsGoneMakesWayForTheUsualOne() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tt1") { Textless(tall: "https://pictures.example/tall.jpg", wide: "https://pictures.example/wide.jpg") }
        #expect(p.wide(film("tt1"), nil) == "https://pictures.example/wide.jpg")
        p.gone("https://pictures.example/tall.jpg")
        #expect(p.picture(film("tt1"), nil) == .init(url: "https://pictures.example/wide.jpg", tall: false))
        p.gone("https://pictures.example/wide.jpg")
        #expect(p.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tt1.jpg", tall: false))
        #expect(p.wide(film("tt1"), nil) == "https://pictures.example/tt1.jpg")
        // The next launch asks TMDB again.
        #expect(Portraits(store).picture(film("tt1"), nil) == nil)
    }

    @Test func theOldestPicturesAreForgottenFirst() async {
        let store = MemoryStore(), p = Portraits(store, most: 3)
        for i in 0...3 { await p.look(for: "tt\(i)") { Textless(tall: "https://pictures.example/\(i).jpg") } }
        let next = Portraits(store)
        #expect(next.picture(film("tt0"), nil) == nil)
        #expect(next.picture(film("tt1"), nil) != nil && next.picture(film("tt3"), nil) != nil)
    }

    /// Drawn for real: the slides keep their places, so what they hold of the title before has to go.
    @Test func otherTitlesHaveTheirOwnLettering() async throws {
        let red = try Drawn.picture(.red), blue = try Drawn.picture(.blue)
        func three(_ name: String, _ logo: String) -> [TitleRef] { (0..<3).map { TitleRef(id: "\(name)\($0)", type: "movie", name: "\(name) \($0)", logo: logo) } }
        let app = AppModel()
        func page(_ t: [TitleRef]) -> some View { HeroPager(titles: t, height: 600).environment(app).environment(\.pageWidth, 400) }
        let drawn = Drawn(page(three("Before", red)), CGSize(width: 400, height: 600))
        #expect(await drawn.shows { $0.red > 500 && $0.blue == 0 })
        drawn.show(page(three("After", blue)))
        #expect(await drawn.shows { $0.blue > 500 && $0.red == 0 })
    }

    // MARK: Continue Watching in full

    @Test func allOfARowIsOfItsKind() {
        for kind in [ContinueKind.all, .titles, .anime, .shows] { #expect(OwnList.again(OwnList.again(kind)) == kind) }
        #expect(OwnList.again(OwnList.episodes) == nil && OwnList.again("collection-1") == nil)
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

/// A view on a window of its own, looked at as it is drawn.
@MainActor
final class Drawn {
    private let window: UIWindow
    private let host: UIHostingController<AnyView>

    init(_ view: some View, _ size: CGSize) {
        host = UIHostingController(rootView: AnyView(view))
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
    }

    func show(_ view: some View) { host.rootView = AnyView(view) }

    /// Waits a few seconds for it.
    func shows(_ what: ((red: Int, blue: Int)) -> Bool) async -> Bool {
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(50))
            if what(colours()) { return true }
        }
        return false
    }

    private func colours() -> (red: Int, blue: Int) {
        host.view.layoutIfNeeded()
        let w = Int(window.bounds.width), h = Int(window.bounds.height)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            window.layer.render(in: c)
        }
        var red = 0, blue = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            if px[i] > 180, px[i + 2] < 60 { red += 1 }
            if px[i + 2] > 180, px[i] < 60 { blue += 1 }
        }
        return (red, blue)
    }

    /// The address of a picture in one colour.
    static func picture(_ colour: UIColor) throws -> String {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 270, height: 100)).image { colour.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 270, height: 100)) }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try image.pngData()?.write(to: file)
        return file.absoluteString
    }
}
