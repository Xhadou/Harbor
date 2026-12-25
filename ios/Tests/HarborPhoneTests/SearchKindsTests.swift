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
        #expect(ids([.shows]) == grown().map(\.id))
        #expect(Set(ids([])).subtracting(ids([.anime])) == ["anime", "Animation"])
        // Of these there are only films.
        #expect(Set(ids([])).subtracting(ids([.movies])) == ["Horror", "Romance", "Thriller", "History", "Music", "black-and-white"])
        #expect(ids([.movies, .shows]) == ["anime"] && ids([.movies, .shows, .anime]).isEmpty)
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
        let session = BrowseSession(profile: Profile(syncId: "p", name: "Mia", avatar: nil, color: "#fff", isPrimary: false, shareWith: nil, kid: false, age: nil), profiles: [], settings: nil, descriptors: [], tmdbKey: "k", watched: [], model: app, service: "http://127.0.0.1:1", http: NoHTTP())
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
        for kinds in [grown(), grown(key: false), SearchKinds.offered(all, held: [], kid: true, key: true, shelves: shelves)] {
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
            let p = Prizes(held: held, awards: { awards }, films: { films[$0.id] ?? [] }, isAnime: { $0.name == "Spirited" })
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
        let open = try await Prizes.open(all, [.anime]) { Int($0.name)! % 2 == 0 }
        let odd: [String] = stride(from: 1, to: 40, by: 2).map { String($0) }
        #expect(open.map(\.name) == odd)
    }

    @Test func leftEarlyItGoesOnWhereItWas() async throws {
        let awards = [try award("a"), try award("b"), try award("c")]
        var asked: [String] = []
        var page: Task<Void, Never>?
        let p = Prizes(held: [], awards: { awards }, films: { a in
            asked.append(a.id)
            if asked == ["a", "b"] { page?.cancel() }
            return [self.t(a.id)]
        }, isAnime: { _ in false })
        page = Task { await p.load() }
        await page?.value
        #expect(p.shelves.map(\.id) == ["a"] && p.state == .loading)
        await p.load()
        #expect(p.shelves.map(\.id) == ["a", "b", "c"] && p.state == .ready && asked == ["a", "b", "b", "c"])
    }

    /// Where TMDB can't say what is anime, nothing is shown that might be.
    @Test func whatCantBeToldIsAskedAgain() async throws {
        let awards = [try award("a")], down = Mutex(true)
        let p = Prizes(held: [.anime], awards: { awards }, films: { _ in [self.t("Film")] }, isAnime: { _ in if down.withLock({ $0 }) { throw Down() }; return false })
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
            return .init(url: t.name, whole: true)
        }, image: { imageDown && $0 == "Best" ? nil : Self.picture() })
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
