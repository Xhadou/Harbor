import Foundation
import HarborKit
import SwiftUI
import Synchronization
import Testing
@testable import HarborPhone

private struct NoHTTP: HTTPClient { func send(_ r: HTTPRequest) async throws -> HTTPResponse { HTTPResponse(404, "") } }

@MainActor
struct SearchKindsTests {
    private let all = Set(Place.allCases)
    private func shelf(_ key: String, _ title: String) -> FeedModel.Row { FeedModel.Row(BrowseRow(key: key, title: title, items: [Meta(id: "tmdb:movie:1", type: "movie", name: "One")])) }
    private var shelves: [FeedModel.Row] {
        [("kids-trending-for-kids", "Trending for Kids"), ("kids-animated-movies", "Animated Movies"), ("kids-g-and-pg-picks", "G and PG Picks"), ("kids-kids-tv", "Kids TV"),
         ("kids-family-tv-nights", "Family TV Nights"), ("kids-adventures", "Adventures"), ("kids-sing-along-and-musicals", "Sing-Along and Musicals")].map { shelf($0.0, $0.1) }
    }
    private func grown(_ places: Set<Place>? = nil, held: Set<Place> = [], key: Bool = true) -> [SearchKind] { SearchKinds.offered(places ?? all, held: held, kid: false, key: key, shelves: []) }

    @Test func aGrownUpHasEveryKindOnce() {
        let kinds = grown()
        #expect(kinds.count == 30 && Set(kinds.map(\.id)).count == 30 && Set(kinds.map(\.name)).count == 30)
        #expect(kinds.prefix(3).map(\.id) == ["bollywood", "regional", "Action"])
        #expect(kinds.allSatisfy { !$0.name.isEmpty && ($0.shows != nil || $0.goes == .kind(.awards)) })
        // Off in Settings, anime and animation go together.
        #expect(!grown(all.subtracting([.anime])).contains { ["anime", "Animation"].contains($0.id) })
    }

    @Test func aChildHasItsOwnShelvesAndNothingElse() {
        let kinds = SearchKinds.offered(all, held: [], kid: true, key: true, shelves: shelves)
        #expect(kinds.map(\.name) == shelves.map(\.title))
        #expect(kinds.allSatisfy { if case .list(.row(.kids, _, _)) = $0.goes { true } else { false } })
        #expect(SearchKinds.offered(all, held: [], kid: true, key: true, shelves: []).isEmpty)
    }

    /// Nothing that would open on "this needs a key".
    @Test func withoutAKeyOnlyWhatCanBeListedStands() {
        let ids = grown(key: false).map(\.id)
        #expect(ids.contains("Action") && ids.contains("anime") && ids.contains("awards") && ids.contains("black-and-white") && ids.last == "catalogs")
        #expect(Set(ids).isDisjoint(with: ["bollywood", "regional", "lang-ko", "lang-fr", "90s", "Music"]))
    }

    @Test func whatAPinHoldsHasNoTile() {
        func ids(_ held: Set<Place>, key: Bool = true) -> [String] { grown(all.subtracting(held), held: held, key: key).map(\.id) }
        #expect(ids([]).prefix(3) == ["bollywood", "regional", "Action"] && ids([]).last == "black-and-white")
        #expect(ids([.shows]) == grown().map(\.id))
        #expect(Set(ids([])).subtracting(ids([.anime])) == ["anime", "Animation"])
        // Of these there are only films.
        #expect(Set(ids([])).subtracting(ids([.movies])) == ["Horror", "Romance", "Thriller", "History", "Music", "black-and-white"])
        #expect(ids([.movies, .shows]) == ["anime"] && ids([.movies, .shows, .anime]).isEmpty)
        // Its lists are of all three.
        #expect(ids([], key: false).contains("catalogs") && ids([.library], key: false).contains("catalogs"))
        for held in [.movies, .shows, .anime] as [Place] { #expect(!ids([held], key: false).contains("catalogs"), "\(held)") }
        #expect(ids([.movies], key: false).contains("Action") && !ids([.movies], key: false).contains("black-and-white"))
    }

    /// Neither the page a tile opens nor its picture is of what is held.
    @Test func aTileLeadsToWhatIsOpen() {
        #expect(grown().allSatisfy { $0.of == "movie" })
        #expect(grown(all.subtracting([.shows]), held: [.shows]).allSatisfy { $0.of == "movie" })
        for k in grown(all.subtracting([.movies]), held: [.movies]) where k.id != "anime" {
            #expect(k.of == "tv")
            if case .list(.filter(_, let kind)) = k.goes { #expect(kind == "tv") }
        }
        let lists: [KindList] = [.bollywood, .regionalIndian, .decade(1990), .awards]
        #expect(lists.map { $0.kinds([]) } == [["movie"], ["movie"], ["movie", "tv"], ["movie", "tv"]])
        for l in lists {
            #expect(l.kinds([.shows]) == ["movie"])
            #expect(l.kinds([.movies]) == ["tv"])
            #expect(l.kinds([.movies, .shows]).isEmpty)
        }
        #expect(KindList.decade(1990).wish(FilterState(), [.shows]).kinds == ["movie"])
        // The switch on a genre's page.
        let drama = TitleFilter.genre(id: 18, name: "Drama")
        func left(_ held: Set<Place>) -> [String] { held.leaves(drama.kinds) }
        #expect(left([.shows]) == ["movie"])
        #expect(left([.movies]) == ["tv"])
        #expect(left([.library, .anime]) == ["movie", "tv"])
        #expect(TitleFilter.genre(id: 27, name: "Horror").kinds == ["movie"])
    }

    /// A page that stands when something is held is made anew.
    @Test func aHoldMakesAnotherPage() {
        let app = AppModel()
        let session = HeldTests.session(app)
        #expect(HeldPage(session, []) == HeldPage(session, []) && HeldPage(session, []) != HeldPage(session, [.shows]))
        #expect(KindPictures.rules(session, []) != KindPictures.rules(session, [.anime]))
        #expect(KindPictures.rules(session, [.anime, .shows]) == KindPictures.rules(session, [.shows, .anime]))
        #expect(session.browsing([.shows]).options.hideAnime == session.browsing.options.hideAnime && session.browsing([.anime]).options.hideAnime)
    }

    /// Beside and under each other, three or four in a row, no two deep colours are alike.
    @Test func neighboursStandApart() {
        func far(_ a: Tones, _ b: Tones) -> Double {
            func part(_ c: UInt32, _ s: UInt32) -> Double { Double((c >> s) & 0xFF) }
            return [16, 8, 0].map { s in pow(part(a.deep, s) - part(b.deep, s), 2) }.reduce(0, +).squareRoot()
        }
        var all = [SearchKinds.offered(self.all, held: [], kid: true, key: true, shelves: shelves)]
        // Whatever is left out.
        for held in [[], [.movies], [.shows], [.anime], [.movies, .anime], [.shows, .anime], [.movies, .shows]] as [Set<Place>] {
            for key in [true, false] { all.append(grown(self.all.subtracting(held), held: held, key: key)) }
        }
        for kinds in all {
            for across in [3, 4] {
                for i in kinds.indices {
                    for j in [(i + 1) % across == 0 ? kinds.count : i + 1, i + across] where j < kinds.count {
                        #expect(far(kinds[i].tones, kinds[j].tones) > 70, "\(kinds[i].id) and \(kinds[j].id), \(across) in a row")
                    }
                }
            }
        }
        #expect(Set(grown().map(\.tones)).count == 30)
    }

    @Test func tenYearsStayTenYears() {
        var s = FilterState()
        s.genre = "Comedy"; s.year = 2010
        #expect(KindList.decade(1990).wish(s).decade == 1990 && KindList.decade(1990).wish(s).genre == "Comedy")
        #expect(KindList.bollywood.wish(s).decade == 2010 && KindList.bollywood.wish(FilterState()).kinds == ["movie"])
    }
}

@MainActor
struct PrizesTests {
    private struct Down: Error {}
    private func award(_ id: String) throws -> Award {
        try JSONDecoder().decode(Award.self, from: Data(#"{"type":"\#(id)","name":"\#(id)","sub":"","title":"","shorthand":"","label":"","founded":1929,"categories":[],"filmKeys":[],"tint":"","logo":""}"#.utf8))
    }
    private func t(_ name: String, _ type: String = "movie") -> TitleRef { TitleRef(id: "tt\(name)", type: type, name: name) }

    @Test func heldTitlesAreInNoShelf() async throws {
        let awards = [try award("a"), try award("b")], films = ["a": [t("Film"), t("Spirited"), t("Show", "series")], "b": [t("Series", "series")]]
        func shelves(_ held: Set<Place>) async -> [[String]] {
            let p = Prizes(HeldCheck(held) { $0.name == "Spirited" }, awards: { awards }, films: { films[$0.id] ?? [] })
            await p.load()
            #expect(p.state == (p.shelves.isEmpty ? .empty : .ready))
            return p.shelves.map { $0.films.map(\.name) }
        }
        #expect(await shelves([]) == [["Film", "Spirited", "Show"], ["Series"]])
        #expect(await shelves([.shows]) == [["Film", "Spirited"]])
        #expect(await shelves([.movies]) == [["Show"], ["Series"]])
        #expect(await shelves([.anime]) == [["Film", "Show"], ["Series"]])
        #expect(await shelves([.movies, .shows]).isEmpty)
    }

    /// What a held anime leaves open is made up for by the next.
    @Test func aShelfIsFullWithoutTheAnime() async throws {
        let all = (0..<60).map { t(String($0)) }
        let open = try await HeldCheck([.anime]) { Int($0.name)! % 2 == 0 }.first(20, of: all)
        let odd: [String] = stride(from: 1, to: 40, by: 2).map { String($0) }
        #expect(open.map(\.name) == odd)
    }

    @Test func leftEarlyItGoesOnWhereItWas() async throws {
        let awards = [try award("a"), try award("b"), try award("c")]
        var asked: [String] = []
        var page: Task<Void, Never>?
        let p = Prizes(HeldCheck([]) { _ in false }, awards: { awards }, films: { a in
            asked.append(a.id)
            if asked == ["a", "b"] { page?.cancel() }
            return [self.t(a.id)]
        })
        page = Task { await p.load() }
        await page?.value
        #expect(p.shelves.map(\.id) == ["a"] && p.state == .loading)
        await p.load()
        #expect(p.shelves.map(\.id) == ["a", "b", "c"] && p.state == .ready && asked == ["a", "b", "b", "c"])
    }

    /// Where TMDB can't say what is anime, nothing is shown that might be.
    @Test func whatCantBeToldIsAskedAgain() async throws {
        let awards = [try award("a")], down = Mutex(true)
        let p = Prizes(HeldCheck([.anime]) { _ in if down.withLock({ $0 }) { throw Down() }; return false }, awards: { awards }, films: { _ in [self.t("Film")] })
        await p.load()
        #expect(p.shelves.isEmpty && p.state == .failed)
        down.withLock { $0 = false }
        await p.load()
        #expect(p.shelves.count == 1 && p.state == .ready)
    }
}

@MainActor
struct KindPicturesTests {
    private func kind(_ id: String) -> SearchKind { SearchKind(id: id, name: id, tones: Tones(0x1268C8, 0xFFE98A), goes: .place(.anime)) }
    private func t(_ name: String, _ id: String? = nil) -> TitleRef { TitleRef(id: id ?? name, type: "movie", name: name) }

    /// Light on one side, dark on the other.
    nonisolated static func picture(_ low: CGFloat = 0, _ high: CGFloat = 1) -> CGImage {
        let c = CGContext(data: nil, width: 200, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(gray: low, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
        c.setFillColor(CGColor(gray: high, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 100, height: 300))
        return c.makeImage()!
    }

    private func made(_ store: MemoryStore, _ folder: URL, rules: String = "all", _ lists: [String: [TitleRef]], lying: Set<String> = [], flat: Set<String> = [], bare: Set<String> = []) -> KindPictures {
        KindPictures(rules: rules, store: store, folder: folder, find: { lists[$0.id] ?? [] }, art: { t in bare.contains(t.name) ? nil : .init(url: t.name, whole: !lying.contains(t.name)) },
                     image: { flat.contains($0) ? Self.picture(0.5, 0.52) : Self.picture() })
    }
    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "kinds-\(UUID().uuidString)", directoryHint: .isDirectory) }

    @Test func noFilmStandsTwice() async {
        let f = folder(), kinds = ["a", "b", "c"].map(kind)
        defer { try? FileManager.default.removeItem(at: f) }
        // The same film by TMDB's number and by IMDb's.
        let p = made(MemoryStore(), f, ["a": [t("Dune", "tmdb:movie:1"), t("Alien")], "b": [t("Dune", "tt1"), t("Heat")], "c": [t("Dune"), t("Heat")]])
        await p.fill(kinds)
        #expect(p.chosen.mapValues(\.title) == ["a": "dune", "b": "heat"])
        #expect(p.file(kinds[0]) != nil && p.file(kinds[2]) == nil)
    }

    @Test func theNextDayHasTheSamePictures() async {
        let f = folder(), store = MemoryStore(), kinds = ["a", "b"].map(kind)
        defer { try? FileManager.default.removeItem(at: f) }
        let first = made(store, f, ["a": [t("Dune")], "b": [t("Heat")]])
        await first.fill(kinds)
        // Others are talked about today.
        let next = made(store, f, ["a": [t("New"), t("Dune")], "b": [t("Newer")]])
        #expect(next.file(kinds[0]) == first.file(kinds[0]) && next.file(kinds[0]) != nil)
        await next.fill(kinds)
        #expect(next.chosen == first.chosen)
        // Who may see something else has pictures of their own.
        #expect(made(store, f, rules: "kid 7", [:]).chosen.isEmpty)
    }

    /// One composed standing before one that has to be cut, none that is a grey wall, none with letters on it.
    @Test func theBestPictureOfAKindIsTaken() async {
        let f = folder(), kinds = ["a", "b"].map(kind)
        defer { try? FileManager.default.removeItem(at: f) }
        let p = made(MemoryStore(), f, ["a": [t("Lettered"), t("Wide"), t("Flat"), t("Tall")], "b": [t("Flat"), t("Wide")]], lying: ["Wide"], flat: ["Flat"], bare: ["Lettered"])
        await p.fill(kinds)
        #expect(p.chosen.mapValues(\.title) == ["a": "tall", "b": "wide"])
    }

    /// Not asked isn't "none": the best film's picture is waited for, and the tile has no other meanwhile.
    @Test func aFailedRequestKeepsNothing() async {
        let f = folder(), store = MemoryStore(), a = [kind("a")]
        defer { try? FileManager.default.removeItem(at: f) }
        var artDown = true, imageDown = false, asked = 0
        let p = KindPictures(rules: "all", store: store, folder: f, find: { _ in [self.t("Best"), self.t("Lesser")] }, art: { t in
            asked += 1
            if artDown, t.name == "Best" { throw BrowseFailure.unreachable }
            return .init(url: "\(t.name).jpg", whole: true)
        }, image: { imageDown && $0 == "Best.jpg" ? nil : Self.picture() })
        await p.fill(a)
        #expect(p.chosen.isEmpty && store.keys.isEmpty && asked == 1)
        artDown = false; imageDown = true
        await p.fill(a)
        #expect(p.chosen.isEmpty)
        imageDown = false
        await p.fill(a)
        #expect(p.chosen["a"]?.title == "best")
    }

    /// One that never comes doesn't leave its tile empty for good.
    @Test func aPictureThatIsGoneMakesWay() async {
        let f = folder(), a = [kind("a")]
        defer { try? FileManager.default.removeItem(at: f) }
        let p = KindPictures(rules: "all", store: MemoryStore(), folder: f, find: { _ in [self.t("Gone"), self.t("There")] }, art: { .init(url: $0.name, whole: true) }, image: { $0 == "Gone" ? nil : Self.picture() })
        await p.fill(a)
        #expect(p.chosen.isEmpty)
        await p.fill(a)
        #expect(p.chosen["a"]?.title == "there")
    }

    @Test func picturesNoChoiceHasAreRemoved() async throws {
        let f = folder(), store = MemoryStore()
        defer { try? FileManager.default.removeItem(at: f) }
        func files() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: f.path(percentEncoded: false))) ?? []) }
        let one = made(store, f, ["a": [t("Dune")]]), other = made(store, f, rules: "held", ["a": [t("Heat")]])
        await one.fill([kind("a")])
        await other.fill([kind("a")])
        #expect(files().count == 2)
        // In other colours it is another picture; what the other profile has stays.
        await one.fill([SearchKind(id: "a", name: "a", tones: Tones(0xE0430F, 0xF2E2A0), goes: .place(.anime))])
        #expect(files() == Set([one, other].compactMap { $0.chosen["a"]?.file }) && files().count == 2)
        // Cleared in Settings, it is made again.
        let file = try #require(other.chosen["a"]?.file)
        try FileManager.default.removeItem(at: f.appending(path: file))
        await other.fill([kind("a")])
        #expect(files().contains(file))
    }

    /// TMDB says no to one film each time it is asked: the tile doesn't wait for it for ever.
    @Test func aTitleThatCanNeverBeAskedMakesWay() async {
        let f = folder(), a = [kind("a")]
        defer { try? FileManager.default.removeItem(at: f) }
        let p = KindPictures(rules: "all", store: MemoryStore(), folder: f, find: { _ in [self.t("Gone"), self.t("There")] }, art: { t in
            if t.name == "Gone" { throw BrowseFailure.refused(404) }
            return .init(url: t.name, whole: true)
        }, image: { _ in Self.picture() })
        await p.fill(a)
        #expect(p.chosen.isEmpty)
        await p.fill(a)
        #expect(p.chosen["a"]?.title == "there")
    }

    /// Two tiles want the same film while TMDB is away for a moment: it is the first time for each of them.
    @Test func aShortFaultCostsNoTileItsBestTitle() async {
        let f = folder(), store = MemoryStore(), kinds = ["a", "b"].map(kind)
        defer { try? FileManager.default.removeItem(at: f) }
        var down = true
        let lists = ["a": [t("Best"), t("Second")], "b": [t("Best"), t("Lesser")]]
        let p = KindPictures(rules: "all", store: store, folder: f, find: { lists[$0.id] ?? [] }, art: { t in
            if down, t.name == "Best" { throw BrowseFailure.unreachable }
            return .init(url: "\(t.name).jpg", whole: true)
        }, image: { _ in Self.picture() })
        await p.fill(kinds)
        #expect(p.chosen.isEmpty && store.keys.isEmpty)
        down = false
        await p.fill(kinds)
        #expect(p.chosen.mapValues(\.title) == ["a": "best", "b": "lesser"])
    }

    @Test func settingsClearsThemWithTheOtherPictures() {
        #expect(Set(KeptCache.pictures.places.map(\.lastPathComponent)).isSuperset(of: ["kind-pictures", "kinds"]))
    }

    @Test func aPictureIsInItsTilesColours() throws {
        let out = try #require(Duotone.make(Self.picture(), deep: 0x1268C8, light: 0xFFE98A))
        #expect(out.width == 480 && out.height == 720)
        func at(_ x: Int, _ y: Int) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.draw(out, in: CGRect(x: -x, y: y - 719, width: 480, height: 720))
            return Array(p.prefix(3))
        }
        let light = at(40, 40), dark = at(440, 40)
        #expect(light[0] > 240 && light[1] > 220 && light[2] < 160)
        #expect(dark.allSatisfy { $0 < 30 } && dark[2] > dark[0])
        // The foot is darker than the head: the name stands there.
        #expect(at(40, 700)[0] < light[0])
        #expect(Duotone.make(Self.picture(0.5, 0.52), deep: 0, light: 0xFFFFFF) == nil)
    }

    /// A wide picture is cut to where something is, with it whole.
    @Test func aWidePictureIsCutAroundWhatIsOnIt() {
        let w = 160, h = 90
        var grey = [UInt8](repeating: 20, count: w * h)
        for y in 20..<80 { for x in 100..<130 { grey[y * w + x] = (x + y) % 2 == 0 ? 230 : 60 } }
        let at = Duotone.place(grey, w, h, across: 60)
        #expect(at <= 100 && at + 60 >= 130)
    }
}

/// What stands while a PIN comes to hold a place.
@MainActor
struct HeldTests {
    private struct Down: Error {}
    static func session(_ app: AppModel) -> BrowseSession {
        BrowseSession(profile: Profile(syncId: "p", name: "Mia", avatar: nil, color: "#fff", isPrimary: false, shareWith: nil, kid: false, age: nil), profiles: [], settings: nil, descriptors: [], tmdbKey: "k", watched: [], model: app, service: "http://127.0.0.1:1", http: NoHTTP())
    }
    private func item(_ id: String, _ type: String = "movie") -> TitleCollection.Item { .init(id: id, type: type, name: id) }

    @Test func pagesOfAHeldPlaceAreLeft() {
        let way = Way(), film = Step(what: .page(.title(TitleRef(id: "tt1", type: "movie", name: "Film"))))
        let row = Step(what: .page(.list(.row(.movies, key: "black-and-white", title: "In Black and White")))), anime = Step(what: .place(.anime)), drama = Step(what: .page(.list(.filter(.genre(id: 18, name: "Drama"), kind: "movie"))))
        let saga = Step(what: .page(.saga(Saga(id: 7, name: "Dune Collection"))))
        way.steps = [.search: [drama, row, film], .discover: [anime], .home: [film], .library: [Step(what: .place(.collections)), saga, film]]
        way.leave([.shows])
        #expect(way.steps[.search] == [drama, row, film] && way.steps[.discover] == [anime] && way.steps[.library]?.count == 3)
        way.leave([.movies, .anime])
        #expect(way.steps[.search] == [drama])
        #expect(way.steps[.discover] == [])
        #expect(way.steps[.home] == [film])
        #expect(way.steps[.library]?.map(\.what) == [.place(.collections)])
    }

    @Test func aTileCountsWhatIsOpen() {
        let both = TitleCollection(id: "c", name: "Mine", items: [item("a"), item("S", "series"), item("b")]), empty = TitleCollection(id: "e", name: "New", items: [])
        #expect(OwnTile.note(both, []) == titleCount(3) && OwnTile.note(both, [.shows]) == titleCount(2) && OwnTile.note(both, [.movies]) == titleCount(1))
        #expect(OwnTile.note(both, [.movies, .shows]) == tr("Locked by this profile's PIN"))
        #expect(OwnTile.note(empty, [.movies, .shows]) == titleCount(0))
    }

    /// With Anime held a studio's page has the first title that may be shown and has a picture, from whichever row.
    @Test func theHeadPictureIsOfAnOpenTitle() {
        func row(_ key: String, _ items: [TitleRef]) -> FeedModel.Row {
            var r = FeedModel.Row(BrowseRow(key: key, title: key, items: []))
            r.items = items
            return r
        }
        func t(_ id: String, _ type: String = "movie", _ picture: String? = "p") -> TitleRef { TitleRef(id: id, type: type, name: id, background: picture) }
        let rows = [row("a", []), row("b", [t("kitsu:1", "series"), t("bare", "movie", nil)]), row("c", [t("show", "series"), t("film")])]
        #expect(FilterPage.pictured(rows, [.anime])?.id == "show")
        #expect(FilterPage.pictured(rows, [.anime, .shows])?.id == "film")
        #expect(FilterPage.pictured(rows, [.anime, .shows, .movies]) == nil && FilterPage.pictured([], [.anime]) == nil)
    }

    /// A PIN is named only where it is what keeps the winners back.
    @Test func aPrizeWithoutWinnersIsntCalledLocked() async {
        let none = Sifted<Int>([]) { $0 }, bare = Sifted<Int>([[]]) { $0 }, held = Sifted([[1], [2]]) { _ in [] }, some = Sifted([[1], [2]]) { $0.filter { $0 == 2 } }
        #expect(!held.holdsAll)
        for l in [none, bare, held, some] { await l.more(until: .max).value }
        #expect(none.done && bare.done && held.done && some.done)
        #expect(held.holdsAll && !none.holdsAll && !bare.holdsAll && !some.holdsAll)
    }

    /// In the editor what is held isn't seen, and nothing done there moves or removes it.
    @Test func whatIsHeldStaysInItsCollection() {
        let start = [item("a"), item("S", "series"), item("b"), item("T", "series"), item("c")]
        var items = start
        items.move([0], to: 3, behind: [.shows])
        #expect(items.map(\.id) == ["b", "S", "c", "T", "a"])
        items.remove([1], behind: [.shows])
        #expect(items.map(\.id) == ["b", "S", "T", "a"])
        items = start
        items.move([0], to: 5, behind: [])
        #expect(items.map(\.id) == ["S", "b", "T", "c", "a"])
        let c = TitleCollection(id: "c", name: "Mine", items: start)
        #expect(c.open([.shows]).items.map(\.id) == ["a", "b", "c"] && c.open([.shows, .movies]).items.isEmpty)
    }

    @Test func aTitleIsAskedAboutOnce() async throws {
        let asked = Mutex<[String]>([]), down = Mutex(true)
        let films = ["a", "b", "c"].map { TitleRef(id: "tt\($0)", type: "movie", name: $0) }
        let check = HeldCheck([.anime]) { t in
            asked.withLock { $0.append(t.name) }
            if t.name == "c", down.withLock({ $0 }) { throw Down() }
            return t.name == "b"
        }
        await #expect(throws: Down.self) { try await check.open(films) }
        down.withLock { $0 = false }
        #expect(try await check.open(films).map(\.name) == ["a", "c"])
        #expect(asked.withLock { $0.sorted() } == ["a", "b", "c", "c"])
    }

    @Test func aLongListIsSiftedAsFarAsIsAskedFor() async {
        var down = false
        let list = Sifted([[1, 2], [3, 4], [5, 6], [7, 8]]) { p in
            if down { throw Down() }
            return p.filter { $0 % 4 != 0 && $0 != 3 }
        }
        await list.more(until: 3).value
        #expect(list.shown == [1, 2, 5, 6] && !list.done && !list.stuck)
        down = true
        await list.more(until: 5).value
        #expect(list.stuck && !list.done && list.shown.count == 4)
        down = false
        await list.more(until: .max).value
        #expect(list.shown == [1, 2, 5, 6, 7] && list.done && !list.stuck)
    }

    /// A prize's full list: whole categories go, and with Anime held whoever can't be asked about.
    @Test func aPrizesListHasNothingHeld() async throws {
        try #require(FileManager.default.fileExists(atPath: DiscoverTests.inApp.path), "The app's lists aren't beside the tests")
        let lists = BundledLists(BundledFiles(folder: DiscoverTests.inApp))
        let prizes = await lists.awards()
        let oscars = try #require(prizes.first), anime = try #require(await lists.animeAwards().first)
        var films = try #require(await Awards(lists).history(oscars).first { !$0.isSeries && $0.winners.count > 2 })
        films.winners = zip([1, 2, 3], films.winners).map { i, w in
            var w = w
            w.id = i; w.imdb = i == 3 ? nil : "tt\(i)"
            return w
        }
        func left(_ held: Set<Place>, _ a: Award) async throws -> [Int]? { try await films.open(a, HeldCheck(held) { $0.id == "tt2" })?.winners.map(\.id) }
        #expect(try await left([], oscars) == [1, 2, 3])
        #expect(try await left([.shows], oscars) == [1, 2, 3])
        #expect(try await left([.movies], oscars) == nil)
        #expect(try await left([.anime], oscars) == [1])
        #expect(try await left([.anime], anime) == nil)
    }
}
