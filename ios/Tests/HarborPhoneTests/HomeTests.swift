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

    /// Another language is spoken: the rows that are there are called anew, not only the ones that are loaded next.
    @Test func rowsAreCalledAnewInANewLanguage() {
        let german = Words(language: "de", table: ["Popular Movies": "Beliebte Filme", "Popular Series": "Beliebte Serien", "Pinned": "Angeheftet", "Top 10 {name}": "Top 10: {name}"], english: [:])
        func with(_ app: AppModel) -> AppModel {
            app.browse = BrowseSession(profile: Profile(syncId: "p", name: "Ada", color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app,
                                       service: "http://127.0.0.1:1", http: Held(open: true))
            return app
        }
        func called(_ key: String, _ title: String, _ addon: String? = nil) -> ShelfRow { ShelfRow(id: key, title: title, addon: addon, type: "movie", items: (0..<4).map { film("\(key)\($0)") }, key: key) }
        let series = HomeArrangement.key(addonId: AppModel.cinemeta.base, type: "series", catalog: "top")
        let app = with(home([called("tmdb-popular-movies", "Popular Movies"), called(series, "Popular Series"), called("pin", "Popular Movies", "Pinned"), called("collection-1", "Popular Movies")]))
        app.nameRows(german, after: Words(language: "en", table: [:], english: [:]))
        #expect(app.allRows.map(\.title) == ["Beliebte Filme", "Beliebte Serien", "Popular Movies", "Popular Movies"])
        #expect(app.allRows[2].addon == "Angeheftet")
        #expect(app.home.rows.first?.title.contains("Beliebte Filme") == true)
        // Those of the last run, before any are loaded; the profile's own name for one stays.
        let next = with(AppModel())
        next.center.homeDoc = ["renamed": .object([series: "Mine"])]
        var ten = called("tmdb-popular-movies", "Top 10 Popular Movies")
        ten.ranked = true
        next.home.rows = [ten, called(series, "Mine")]
        next.nameRows(german)
        #expect(next.home.rows.map(\.title) == ["Top 10: Beliebte Filme", "Mine"])
    }

    /// The account doesn't answer at the start: the arrangement kept here counts, not the one of the profile before.
    @Test func ownRowNamesStayWhereTheAccountDoesNotAnswer() async {
        let p = Profile(syncId: "t_\(UUID().uuidString)", name: "Ada", color: "#fff", isPrimary: true), store = DefaultsStore(), kept = store.string("vaultDocs"), app = AppModel()
        defer { if let kept { store.set(kept, for: "vaultDocs") } else { store.remove("vaultDocs") } }
        await app.vault.ingest([["key": .string("\(p.syncId):home"), "value": ["renamed": ["tmdb-popular-movies": "Mine"]]]])
        app.center.homeDoc = ["renamed": ["tmdb-popular-movies": "Theirs"]]
        app.active = p
        app.browse = BrowseSession(profile: p, profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app, service: "http://127.0.0.1:1", http: Held(open: true))
        app.home.rows = [ShelfRow(id: "tmdb-popular-movies", title: "Mine", addon: nil, type: "movie", items: (0..<4).map { film("a\($0)") }, key: "tmdb-popular-movies")]
        await app.readHomeLook(p)
        app.nameRows()
        #expect(app.home.rows.map(\.title) == ["Mine"])
        // As a finished load arranges them.
        app.active = nil
        app.allRows = [ShelfRow(id: "tmdb-popular-movies", title: "Popular Movies", addon: nil, type: "movie", items: (0..<4).map { film("a\($0)") }, key: "tmdb-popular-movies")]
        app.arrangeRows()
        #expect(app.home.rows.map(\.title) == ["Mine"])
    }

    /// The Anime page as well: what is kept here for this profile, and nothing of the one before.
    @Test func theAnimeArrangementIsThisProfilesWhereTheAccountDoesNotAnswer() async {
        let p = Profile(syncId: "t_\(UUID().uuidString)", name: "Ada", color: "#fff", isPrimary: true), bare = Profile(syncId: "t_\(UUID().uuidString)", name: "Bea", color: "#fff", isPrimary: false)
        let store = DefaultsStore(), kept = store.string("vaultDocs"), app = AppModel()
        defer { if let kept { store.set(kept, for: "vaultDocs") } else { store.remove("vaultDocs") } }
        await app.vault.ingest([["key": .string("\(p.syncId):anime"), "value": ["hidden": ["mine"]]]])
        app.center.animeDoc = ["hidden": ["theirs"]]
        app.active = p
        await app.readHomeLook(p)
        #expect(app.center.animeDoc == ["hidden": ["mine"]])
        app.active = bare
        await app.readHomeLook(bare)
        #expect(app.center.animeDoc == nil)
    }

    @Test func aNeighboursLargePictureIsForWiFiAlone() {
        #expect(Art.waits(beside: true, .mobile))
        #expect(!Art.waits(beside: false, .mobile) && !Art.waits(beside: true, .wifi))
    }

    /// The small one stands in for a sharp one that couldn't be had, until the page is come back to.
    @Test func aPictureThatFailedIsAskedForAgainWhenItsPageAppears() async throws {
        let small = try Drawn.picture(.red), blue = try Drawn.picture(.blue), sharp = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        let drawn = Drawn(Art(url: sharp.absoluteString, first: small, side: 200), CGSize(width: 200, height: 100))
        #expect(await drawn.shows { $0.red > 500 && $0.blue == 0 })
        try FileManager.default.copyItem(at: #require(URL(string: blue)), to: sharp)
        drawn.leaves()
        try await Task.sleep(for: .milliseconds(100))
        drawn.comes()
        #expect(await drawn.shows { $0.blue > 500 && $0.red == 0 })
    }

    /// The three only the Mac's Home has: a drag here must not send them to the end there.
    @Test func aDragKeepsThePlaceOfTheRowsOnlyTheMacHas() {
        let all = ["trending", "tmdb-now-playing", "popular", "anime-airing", "anime-new", "anime-popular", "anime-upcoming"], listed = all.filter { !System.notOnHome.contains($0) }
        #expect(listed == ["trending", "popular", "anime-airing", "anime-popular"])
        func order(_ from: Int, _ to: Int) -> [String] { HomeArrangement(HomeRowsPage.moved(["order": .array(all.map(JSON.string))], listed, [from], to, among: all)).order }
        #expect(order(3, 2) == ["trending", "tmdb-now-playing", "popular", "anime-popular", "anime-airing", "anime-new", "anime-upcoming"])
        #expect(order(0, 2) == ["tmdb-now-playing", "popular", "trending", "anime-airing", "anime-new", "anime-popular", "anime-upcoming"])
    }

    /// They are offered for their place, and nobody is asked for what is in them.
    @Test func theRowsOnlyTheMacHasAreOfferedAndNotLoaded() async {
        let app = AppModel(), http = Held(open: true)
        app.browse = BrowseSession(profile: Profile(syncId: "p", name: "Ada", color: "#fff", isPrimary: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app,
                                   service: "http://127.0.0.1:1", http: http)
        let rows = await app.curatedRows()
        #expect(rows.map(\.id) == ["tmdb-now-playing"] && rows.allSatisfy(\.items.isEmpty))
        let asked = await http.asked
        #expect(!asked.isEmpty && !asked.contains { $0.contains("now_playing") })
        await app.extras.later.loadAnime()
        #expect(app.center.homeChoices.map(\.key) == ["anime-new", "anime-upcoming"] && app.home.rows.isEmpty)
        #expect(await !http.asked.contains { $0.contains("/seasons/upcoming") })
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

    /// They stand in Discover alone. The Mac's Home has them, and so may what was kept for the launch.
    @Test func threeListsAreNotOnThePhonesHomeAndNothingAsksForThem() async throws {
        let left = ["anime-new", "anime-upcoming", "tmdb-now-playing"]
        #expect(ids(home([row("a")] + left.map { row($0) } + [row("b")], ["hidden": ["hero"]])) == ["a", "b"])
        let me = Profile(syncId: "me", name: "Me", color: "#fff", isPrimary: true)
        let all = Browsing(profile: me, settings: nil, tmdbKey: "k"), asked = (all.homeRows().onHome + all.homeAnime().onHome).map(\.key)
        #expect(Set((all.homeRows() + all.homeAnime()).map(\.key)).subtracting(asked) == Set(left))
        #expect(asked.contains("tmdb-popular-movies") && asked.contains("anime-airing"))
    }

    @Test func aCardGoesOverIntoADarkSoftBandAndStaysSharpAbove() throws {
        let white = UIGraphicsImageRenderer(size: CGSize(width: 1280, height: 720), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { UIColor.white.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 1280, height: 720)) }
        let picture = try #require(white.cgImage), band = try #require(SoftBand.make(picture))
        #expect(abs(CGFloat(band.height) / CGFloat(band.width) - CardSize.againHeight) < 0.01)
        var px = [UInt8](repeating: 0, count: band.width * band.height * 4)
        px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: band.width, height: band.height, bitsPerComponent: 8, bytesPerRow: band.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(band, in: CGRect(x: 0, y: 0, width: band.width, height: band.height)) }
        func at(_ y: Double) -> (light: UInt8, there: UInt8) { let i = (Int(Double(band.height) * y) * band.width + band.width / 2) * 4; return (px[i], px[i + 3]) }
        #expect(at(0.2).there == 0)
        #expect(at(0.95).there > 250)
        // White words are read even on a white picture.
        #expect(at(0.9).light < 110)
    }

    @Test func aCardsBandKeepsThePicturesColours() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let orange = UIGraphicsImageRenderer(size: CGSize(width: 1280, height: 720), format: format).image { UIColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 1).setFill(); $0.fill(CGRect(x: 0, y: 0, width: 1280, height: 720)) }
        let picture = try #require(orange.cgImage), band = try #require(SoftBand.make(picture))
        var px = [UInt8](repeating: 0, count: band.width * band.height * 4)
        px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: band.width, height: band.height, bitsPerComponent: 8, bytesPerRow: band.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(band, in: CGRect(x: 0, y: 0, width: band.width, height: band.height)) }
        func at(_ y: Double) -> (red: Int, blue: Int, there: Int) { let i = (Int(Double(band.height) * y) * band.width + band.width / 2) * 4; return (Int(px[i]), Int(px[i + 2]), Int(px[i + 3])) }
        // Dimmed, and still orange.
        #expect(at(0.9).red < 215 && at(0.9).red > 90 && at(0.9).blue * 3 < at(0.9).red)
        // It begins just above the line of words.
        #expect(at(0.6).there == 0 && at(0.92).there > 250)
    }

    @Test func aLyingPictureInATallFrameIsAskedForAsLargeAsItIsDrawn() {
        let card = "https://image.tmdb.org/t/p/w780/a.jpg"
        // A title's page at 402 points: 531 high, so 944 wide.
        #expect(bannerFile(card, tall: false, side: 944, 3) == "https://image.tmdb.org/t/p/original/a.jpg")
        #expect(bannerFile(card, tall: false, side: 400, 3) == "https://image.tmdb.org/t/p/w1280/a.jpg")
        // A poster stands in where there is no other picture.
        #expect(bannerFile("https://image.tmdb.org/t/p/w342/a.jpg", tall: false, side: 944, 3) == "https://image.tmdb.org/t/p/w1280/a.jpg")
        #expect(bannerFile("https://image.tmdb.org/t/p/w1280/a.jpg", tall: true, side: 603, 3) == "https://image.tmdb.org/t/p/w1280/a.jpg")
        #expect(bannerFile("https://pictures.example/a.jpg", tall: false, side: 944, 3) == "https://pictures.example/a.jpg")
        #expect(Art.pixels(944, 3) >= 2560)
    }

    /// The first frame, drawn before anything could be fetched.
    @Test func aNameStandsInTypeUntilItsLetteringIsThere() throws {
        func ink(_ name: String) throws -> Int {
            let t = TitleRef(id: "x", type: "movie", name: name, logo: "http://127.0.0.1:9/never.png")
            let image = try #require(ImageRenderer(content: TitleMark(t).environment(AppModel()).frame(width: 300, height: 100).background(.black)).cgImage)
            var px = [UInt8](repeating: 0, count: 300 * 100)
            px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 300, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(image, in: CGRect(x: 0, y: 0, width: 300, height: 100)) }
            return px.count { $0 > 150 }
        }
        #expect(try ink("MMMMMM") > 600)
        #expect(try ink("") == 0)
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

    /// Moved up or aside, the picture goes half as far as its page, and the words on it as far.
    @Test(arguments: [true, false]) func thePictureLiesFurtherBackThanItsWords(aside: Bool) async throws {
        let size = CGSize(width: 400, height: 700), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let halves = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 600), format: format).image {
            UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
            UIColor.blue.setFill(); $0.fill(aside ? CGRect(x: 200, y: 0, width: 200, height: 600) : CGRect(x: 0, y: 240, width: 400, height: 360))
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try halves.pngData()?.write(to: file)
        let banner = { Banner(url: file.absoluteString, height: 600, tall: true, slides: aside) { Color.green.frame(width: 100, height: 40) }.frame(width: 400) }
        let page = Group {
            if aside { ScrollView { ScrollView(.horizontal) { HStack(spacing: 0) { banner(); banner() } }.frame(height: 600) } } else { ScrollView { VStack(spacing: 0) { banner(); Color.black.frame(height: 900) } } }
        }
        let drawn = Drawn(page.ignoresSafeArea().environment(\.pageWidth, 400), size)
        /// Where red goes over into blue, and where the words begin.
        func edges() -> (picture: Int, words: Int)? {
            let look = drawn.pixels(), line = { (i: Int) in aside ? look(i, 200) : look(20, i) }, words = { (i: Int) in aside ? look(i, 580) : look(200, i) }
            guard let p = (1..<(aside ? 400 : 600)).first(where: { line($0 - 1).red > line($0 - 1).blue && line($0).blue > line($0).red }),
                  let w = (0..<(aside ? 400 : 600)).first(where: { words($0).green > 180 && words($0).red < 60 }) else { return nil }
            return (p, w)
        }
        func settled(_ want: (Int, Int)) async -> Bool {
            for _ in 0..<300 {
                if let e = edges(), abs(e.picture - want.0) <= 2, abs(e.words - want.1) <= 2 { return true }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return false
        }
        try #require(await settled(aside ? (200, 150) : (240, 560)), "\(String(describing: edges()))")
        drawn.scroll(to: aside ? CGPoint(x: 100, y: 0) : CGPoint(x: 0, y: 100))
        try #require(await settled(aside ? (150, 50) : (190, 460)), "\(String(describing: edges()))")
        drawn.scroll(to: .zero)
        try #require(await settled(aside ? (200, 150) : (240, 560)), "\(String(describing: edges()))")
    }

    /// Home's titles come anew, and the picture that takes the other's place is seen, until it is scrolled away.
    @Test func aPictureInAnothersPlaceIsSeen() async {
        struct Page: View {
            let said: Said
            var body: some View {
                ScrollView {
                    VStack(spacing: 0) {
                        ZStack { ScrollView(.horizontal) { Color.red.frame(width: 400, height: 600) }.frame(height: 600).onSeen(share: 0.3) { [which = said.which] in said.of[which] = $0 }.id(said.which).transition(.opacity) }
                            .animation(.smooth(duration: 0.1), value: said.which)
                        Color.black.frame(height: 1500)
                    }
                }
            }
        }
        let said = Said(), drawn = Drawn(Page(said: said), CGSize(width: 400, height: 700))
        func comes(_ which: Int, _ want: Bool) async -> Bool {
            for _ in 0..<600 where said.of[which] != want { try? await Task.sleep(for: .milliseconds(50)); _ = drawn.pixels() }
            return said.of[which] == want
        }
        #expect(await comes(0, true))
        said.which = 1
        #expect(await comes(1, true))
        drawn.scroll(to: CGPoint(x: 0, y: 500))
        #expect(await comes(1, false))
        drawn.scroll(to: .zero)
        #expect(await comes(1, true))
    }

    @Test func aPressAmongTheDotsMeansTheNearest() {
        // The second of four is the long one: 22 free, a dot, a gap, the pill, a gap, a dot, a gap, a dot.
        let of = { HeroDots.nearest($0, count: 4, now: 1) }
        #expect([0, 25, 45, 60, 78, 95, 140].map { of($0) } == [0, 0, 1, 1, 2, 3, 3])
        #expect(HeroDots.nearest(30, count: 1, now: 0) == 0)
    }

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
        first.flush()
        #expect(Portraits(store).picture(film("tt1"), nil)?.tall == true)
    }

    @Test func aFilmAndAShowWithOneNumberKeepTheirOwnPictures() async {
        let store = MemoryStore(), p = Portraits(store)
        await p.look(for: "tmdb:movie:7") { Textless(tall: "https://pictures.example/film.jpg") }
        await p.look(for: "tmdb:tv:7") { Textless(tall: "https://pictures.example/show.jpg") }
        p.flush()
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
        p.flush()
        let next = Portraits(store)
        #expect(next.picture(film("tt1"), nil) == .init(url: "https://pictures.example/tt1.jpg", tall: false))
        await next.look(for: "tt1") { Textless(tall: "https://pictures.example/tall.jpg") }
        next.flush()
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
        for _ in 0..<3000 where Portraits(store).picture(film("tt1"), nil) == nil { try await Task.sleep(for: .milliseconds(10)) }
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
        p.flush()
        #expect(Portraits(store).picture(film("tt1"), nil) == nil)
    }

    @Test func theOldestPicturesAreForgottenFirst() async {
        let store = MemoryStore(), p = Portraits(store, most: 3)
        for i in 0...3 { await p.look(for: "tt\(i)") { Textless(tall: "https://pictures.example/\(i).jpg") } }
        p.flush()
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

/// What each picture in a place was told of being seen.
@MainActor @Observable
private final class Said {
    var of: [Int: Bool] = [:]
    var which = 0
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
    /// As a page under another one, which keeps what it has.
    func leaves() { window.rootViewController = nil }
    func comes() { window.rootViewController = host }

    /// Waits a few seconds for it.
    func shows(_ what: ((red: Int, blue: Int)) -> Bool) async -> Bool {
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(50))
            if what(colours()) { return true }
        }
        return false
    }

    func scroll(to p: CGPoint) {
        /// The one that goes that way.
        func first(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, p.x > 0 ? s.contentSize.width > s.bounds.width : p.y > 0 ? s.contentSize.height > s.bounds.height : s.contentOffset != .zero { return s }
            return v.subviews.lazy.compactMap(first).first
        }
        first(host.view)?.setContentOffset(p, animated: false)
    }

    /// What colour is where.
    func pixels() -> (Int, Int) -> (red: Int, green: Int, blue: Int) {
        host.view.layoutIfNeeded()
        let w = Int(window.bounds.width), h = Int(window.bounds.height)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { b in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
            window.layer.render(in: c)
        }
        return { x, y in let i = (y * w + x) * 4; return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2])) }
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

/// Home asks the addons ahead of a press only where that costs nobody anything.
@MainActor struct HomeAheadTests {
    @Test func onlyOnAFreeNetworkWithPowerToSpare() {
        #expect(OwnHome.asksAhead(free: true, sparing: false, saving: false))
        #expect(!OwnHome.asksAhead(free: false, sparing: false, saving: false))
        #expect(!OwnHome.asksAhead(free: true, sparing: true, saving: false))
        #expect(!OwnHome.asksAhead(free: true, sparing: false, saving: true))
    }
}
