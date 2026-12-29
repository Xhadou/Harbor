import Foundation
import Testing
@testable import HarborKit

/// Held against how the current app makes and steers one (scripts/native-voyage-goldens.mjs).
struct VoyageTests {
    private let golden: JSON
    init() throws { golden = try fixture("voyage") }

    private final class Dice { var n: Chance.Numbers; init(_ s: Int) { n = Chance.Numbers(UInt32(s)) }; func next() -> Double { n.next() } }

    private static let kinds = ["Crime", "Drama", "Thriller", "Comedy", "Action"]
    private static func film(_ id: String, _ genres: [String], poster: String? = nil) -> JSON {
        ["id": .string(id), "type": "movie", "name": .string("Film \(id)"), "poster": .string(poster ?? "https://p/\(id)"), "background": .string("https://b/\(id)"), "releaseInfo": "2001", "genres": .array(genres.map(JSON.string))]
    }
    /// Cinemeta as the script plays it.
    private let cinemeta = StubHTTP { r in
        let path = r.url.removingPercentEncoding ?? r.url
        if let id = path.firstMatch(of: /\/meta\/movie\/(tt\d+)\.json/)?.1 {
            if id == "tt0099685" { return HTTPResponse(200, "{}") }
            return HTTPResponse(200, JSON.object(["meta": film(String(id), ["Crime", "Drama"], poster: id == "tt0407887" ? "" : nil)]).serialized)
        }
        let skip = path.firstMatch(of: /skip=(\d+)/).flatMap { Int($0.1) } ?? 0
        if skip / 50 >= 16 { return HTTPResponse(200, #"{"metas":[]}"#) }
        return HTTPResponse(200, JSON.object(["metas": .array((skip..<skip + 12).map { n in
            let a = kinds[n % 2 != 0 ? 0 : n % 5], b = kinds[n * 3 % 5]
            return film("x\(n)", a == b ? [a] : [a, b])
        })]).serialized)
    }

    @Test func theThemesAreTheCurrentApps() {
        let theirs = golden["themes"]!.array!
        #expect(VoyageTheme.all.count == theirs.count)
        for (t, g) in zip(VoyageTheme.all, theirs) {
            #expect(t.id == g["id"]!.string && t.label == g["label"]!.string && t.tagline == g["tagline"]!.string && t.genre == g["genre"].content && t.accent == g["accent"]!.string && t.backdrop == g["backdrop"]!.string)
            #expect(t.seeds == g.object!.strings("seeds"))
        }
    }

    @Test func thePoolIsTheCurrentApps() async {
        for p in golden["pools"]!.array! {
            let theme = VoyageTheme.named(p["theme"]!.string!)!, seen = SeenTitles(ids: Set(p.object!.strings("gone")!), names: ["Film x3"]), seed = p["seed"]!.looseInt!
            let a = Dice(seed), b = Dice(seed)
            #expect(await browsing(cinemeta).voyagePool(theme, seen: seen, chance: a.next).map(\.id) == p.object!.strings("pool"))
            #expect(await browsing(cinemeta).deeperVoyagePool(theme, round: 1, seen: seen, chance: b.next).map(\.id) == p.object!.strings("deeper"))
        }
    }

    @Test func steeringItIsTheCurrentApps() async {
        let dice = Dice(9), seen = SeenTitles(), steps = golden["steps"]!.array!
        var book = VoyageBook(nil), at = 0
        func same() {
            let g = steps[at], v = g["v"]!, mine = JSON.object(["v": (try? JSON(parsing: book.text))?["active"] ?? .null]).object!["v"]!
            for k in ["themeId", "themeLabel", "tagline", "accent", "targetLength", "phase", "routeIds", "playedIds", "headingIds", "seen", "recVotes", "enrichedPicks"] { #expect(mine[k] == v[k], "\(at) \(g["what"]!) \(k)") }
            #expect(book.active?.pool.map(\.id) == v.object!.strings("pool"))
            #expect(book.streak == g["streak"]!.looseInt)
            at += 1
        }
        let theme = VoyageTheme.named("heist")!
        let pool = await browsing(cinemeta).voyagePool(theme, seen: seen, chance: dice.next), began = book.begin(theme, length: 3, pool: pool, seen: seen, chance: dice.next)
        #expect(began); same()
        let enough = book.others(seen: seen, chance: dice.next)
        #expect(enough); same()
        book.choose(book.active!.headings[1], related: nil, seen: seen, chance: dice.next); same()
        book.choose(book.active!.headings[0], related: nil, seen: seen, chance: dice.next); same()
        book.undo(seen: seen, chance: dice.next); same()
        book.choose(book.active!.headings[2], related: nil, seen: seen, chance: dice.next); same()
        book.choose(book.active!.headings[0], related: nil, seen: seen, chance: dice.next); same()
        #expect(book.active!.isReady)
        book.launch(); same()
        #expect(at == steps.count)
    }

    private func pool(_ n: Int) -> [Meta] { (0..<n).map { meta("tt\($0)", "Film \($0)", year: "2001", genres: ["Crime"]) } }
    private let heist = VoyageTheme.named("heist")!

    @Test func whatViewersLikeComesNext() {
        var b = VoyageBook(nil)
        let few = b.begin(heist, length: 3, pool: pool(3), seen: SeenTitles())
        #expect(!few && b.active == nil)
        let many = b.begin(heist, length: 3, pool: pool(12), seen: SeenTitles())
        #expect(many)
        let id = b.active!.id, first = b.active!.headings[0], rest = pool(12).map(\.id).filter { $0 != first }
        b.choose(first, related: nil, seen: SeenTitles(), chance: { 0 })
        // One known under another number, one new, one of another kind, one seen.
        let seen = SeenTitles(ids: ["tmdb:movie:9"])
        let related = [meta("tmdb:movie:1", "Film \(rest[8].dropFirst(2))", year: "2001", genres: ["Crime"]), meta("tmdb:movie:2", "New", genres: ["Crime"]), meta("tmdb:movie:3", "Laughs", genres: ["Comedy"]), meta("tmdb:movie:9", "Gone", genres: ["Crime"])]
        b.learn(related, after: first, voyage: id, picks: 2, seen: seen)
        #expect(b.active!.pool.count == 12)
        b.learn(related, after: first, voyage: id, picks: 1, seen: seen, chance: { 0 })
        #expect(b.active!.pool.count == 13 && Set(b.active!.headings.prefix(2)) == [rest[8], "tmdb:movie:2"])
        // Only once for a film.
        b.learn(related, after: first, voyage: id, picks: 1, seen: seen)
        #expect(b.active!.votes[rest[8]] == 1)
    }

    @Test func fewLeftAskForMore() {
        var b = VoyageBook(nil)
        _ = b.begin(heist, length: 3, pool: pool(5), seen: SeenTitles())
        let enough = b.others(seen: SeenTitles())
        #expect(!enough && b.active!.headings.count == 2 && b.nextRound == 1)
        let more = (20..<26).map { meta("tt\($0)", "Film \($0)", genres: [$0 == 20 ? "Comedy" : "Crime"]) }
        b.add(more, round: 1, voyage: b.active!.id, seen: SeenTitles(), chance: { 0 })
        #expect(b.active!.pool.count == 10 && b.active!.headings.count == 3 && b.nextRound == 2)
        // All seen by now: there is nothing left to choose, and it can start with what it has.
        let all = SeenTitles(ids: Set(b.active!.pool.map(\.id)))
        b.choose(b.active!.headings[0], related: nil, seen: all)
        #expect(b.active!.isStuck)
        b.launch()
        #expect(b.active!.phase == .sailing && b.active!.length == 1)
    }

    @Test func daysInARow() {
        var b = VoyageBook(nil)
        func at(_ day: String) -> BrowseClock { clock("\(day)T12:00:00Z") }
        _ = b.begin(heist, length: 3, pool: pool(12), seen: SeenTitles(), clock: at("2026-02-28"))
        b.choose(b.active!.headings[0], related: nil, seen: SeenTitles(), clock: at("2026-02-28"))
        #expect(b.streak == 1)
        b.choose(b.active!.headings[0], related: nil, seen: SeenTitles(), clock: at("2026-03-01"))
        #expect(b.streak == 2)
        b.launch(clock: at("2026-03-05"))
        #expect(b.streak == 1)
    }

    @Test func itIsKeptInTheCurrentAppsShape() throws {
        var b = VoyageBook(nil)
        _ = b.begin(heist, length: 3, pool: pool(12), seen: SeenTitles())
        b.choose(b.active!.headings[0], related: nil, seen: SeenTitles())
        let back = VoyageBook(b.text)
        #expect(back.active?.route == b.active!.route && back.active?.headings == b.active!.headings && back.active?.pool == b.active!.pool && back.streak == 1)
        // One written before there were two parts, with something nobody here knows.
        let old = VoyageBook(#"{"active":{"id":"v-1","themeId":"dark","pool":[{"id":"tt1","type":"movie","name":"One"}],"routeIds":["tt1"],"headingIds":[],"seen":[],"targetLength":5,"flag":7},"streak":4,"lastSail":null,"more":1}"#)
        #expect(old.active?.phase == .sailing && old.active?.length == 1 && old.streak == 4)
        let text = try JSON(parsing: old.text)
        #expect(text["more"] == 1 && text["active"]?["flag"] == 7 && text["active"]?["playedIds"] == ["tt1"])
        #expect(VoyageBook("nonsense").active == nil)
    }

    @Test func leftPartWayComesFirst() {
        var b = VoyageBook(nil)
        _ = b.begin(heist, length: 3, pool: pool(12), seen: SeenTitles())
        for _ in 0..<3 { b.choose(b.active!.headings[0], related: nil, seen: SeenTitles()) }
        let v = b.active!, r = v.route
        #expect(v.next({ $0.id == r[0] }, begun: { _ in false })?.id == r[1])
        #expect(v.next({ $0.id == r[0] }, begun: { $0.id == r[2] })?.id == r[2])
        #expect(v.next({ _ in true }, begun: { _ in true }) == nil)
    }
}
