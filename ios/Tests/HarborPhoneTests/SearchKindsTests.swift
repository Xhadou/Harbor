import Foundation
import HarborKit
import SwiftUI
import Testing
@testable import HarborPhone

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
        #expect(grown(all.subtracting([.movies]), held: [.movies]).map(\.id) == ["anime"])
        #expect(!grown(all.subtracting([.anime]), held: [.anime]).contains { $0.id == "anime" })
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
