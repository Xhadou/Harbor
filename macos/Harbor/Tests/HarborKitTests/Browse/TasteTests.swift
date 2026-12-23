import Foundation
import Testing
@testable import HarborKit

/// Held against what the current app learns and draws (scripts/native-taste-goldens.mjs).
struct TasteTests {
    private let golden: JSON
    init() throws { golden = try fixture("taste") }

    private func book(_ life: JSON) -> TasteBook { TasteBook(JSON.object(["events": life["events"]!]).serialized) }

    private func close(_ a: [String: Double], _ b: JSON?) -> Bool {
        let b = Dictionary(uniqueKeysWithValues: (b?.object ?? .init()).map { ($0.key, $0.value.looseDouble!) })
        return Set(a.keys) == Set(b.keys) && a.allSatisfy { abs($0.value - b[$0.key]!) < 1e-9 }
    }
    private func close(_ a: [Int: Double], _ b: JSON?) -> Bool { close(Dictionary(uniqueKeysWithValues: a.map { (String($0.key), $0.value) }), b) }

    @Test func whatIsLikedIsTheCurrentApps() {
        let now = golden["now"]!.looseInt!, cards = golden["cards"]!.array!
        for life in golden["lives"]!.array! {
            let t = book(life).taste(now: now), a = life["affinity"]!
            #expect(close(t.genres, a["genres"]) && close(t.decades, a["decades"]) && close(t.languages, a["languages"]))
            #expect(close(t.cast, a["cast"]) && close(t.directors, a["directors"]) && close(t.creators, a["creators"]) && close(t.keywords, a["keywords"]))
            #expect(t.events == a["totalEvents"]!.looseInt)
            for (c, s) in zip(cards, life["scores"]!.array!) {
                let m = Meta(id: "x", type: "movie", name: "", releaseInfo: c["releaseInfo"].content, genres: c.object!.strings("genres")!)
                #expect(abs(t.score(m) - s.looseDouble!) < 1e-9)
            }
        }
    }

    @Test func theRowsDrawnFromItAreTheCurrentApps() {
        let options = BrowseOptions(settings: ["region": "US", "streaming": .object(StreamingService.all.reduce(into: JSON.Object()) { $0[$1.key] = .bool(["netflix", "hulu"].contains($1.key)) })])
        for life in golden["lives"]!.array! {
            let taste = book(life).taste(now: golden["now"]!.looseInt!)
            for (day, rows) in life["rows"]!.object! {
                let mine = DailyRows.today(clock: clock("\(day)T12:00:00Z"), options: options, taste: taste, store: MemoryStore(), profile: "p")
                #expect(mine.map(\.key) == rows.array!.map { $0[0]!.string! }, "\(life["name"]!) \(day)")
                #expect(mine.map(\.title) == rows.array!.map { $0[1]!.string! })
                #expect(mine.map { $0.kicker ?? "" } == rows.array!.map { $0[2].content ?? "" })
            }
        }
    }

    @Test func whatWasDoneIsKept() {
        var b = TasteBook(nil)
        var made = TitleMakeup(genres: ["Crime"], releaseInfo: "1995–1999")
        made.directors = [7]
        made.names = [7: "Michael Mann"]
        #expect(made.decade == "1990s")
        b.track("a", .open, nil, now: 1_000)
        b.track("a", .open, made, now: 60_000)
        #expect(b.events.count == 1 && b.events[0].makeup == made, "the page's own answer completes the card's")
        b.track("a", .open, made, now: 200_000)
        b.track("a", .watched, made, now: 200_001)
        b.track("", .open, made, now: 200_002)
        #expect(b.events.map(\.kind) == ["open", "open", "watched"])
        let again = TasteBook(b.text(now: 300_000))
        #expect(again.taste(now: 300_000) == b.taste(now: 300_000))
        #expect(again.taste(now: 300_000).names == [7: "Michael Mann"])
        #expect(DailyRows.candidates(day: 1, since: "", recent: "", today: "", options: BrowseOptions(settings: nil), taste: again.taste(now: 300_000)).contains { $0.title == "More from Michael Mann" })
        for i in 0..<600 { b.track("t\(i)", .open, nil, now: 1_000_000 + i) }
        #expect(b.events.count == 500 && b.events.last?.id == "t599")
        #expect(TasteBook("not json").events.isEmpty)
    }

    @Test func aTitlesPageSaysWhatItIsMadeOf() throws {
        let film = try JSON(parsing: #"""
        {"genres":[{"id":878,"name":"Science-Fiction"}],"release_date":"1982-06-25","original_language":"en",
         "credits":{"cast":[{"id":3,"name":"Harrison Ford"}],"crew":[{"id":578,"name":"Ridley Scott","job":"Director"},{"id":9,"name":"X","job":"Editor"}]},
         "keywords":{"keywords":[{"id":310},{"id":818}]}}
        """#).object!
        let m = TitleMakeup(film, kind: "movie", cast: [3])
        #expect(m.directors == [578] && m.genres == ["Sci-Fi"] && m.keywords == [310, 818] && m.decade == "1980s" && m.language == "en" && m.cast == [3])
        #expect(m.names == [578: "Ridley Scott", 3: "Harrison Ford"])
        let show = try JSON(parsing: #"""
        {"genres":[{"id":10765,"name":"x"}],"first_air_date":"2008-01-20","original_language":"en","created_by":[{"id":66633,"name":"Vince Gilligan"}],
         "aggregate_credits":{"cast":[],"crew":[{"id":5,"name":"D","jobs":[{"job":"Director"}]}]},"keywords":{"results":[{"id":2}]}}
        """#).object!
        let s = TitleMakeup(show, kind: "tv", cast: [])
        #expect(s.creators == [66633] && s.directors == [5] && s.genres == ["Sci-Fi & Fantasy"] && s.keywords == [2])
    }

    @Test func theBigPictureFollowsWhatIsLiked() {
        func film(_ id: String, _ genre: String) -> Meta { Meta(id: id, type: "movie", name: id, genres: [genre]) }
        let pool = FeaturedPool()
        #expect(pool.isEmpty)
        pool.fill((0..<5).map { (film("d\($0)", "Drama"), 10 - Double($0) * 0.1) } + [(film("h", "Horror"), 6), (film("w", "Drama"), 99)])
        let seen = SeenTitles(ids: ["w"])
        #expect(pool.choose(Taste(), seen, 6).map(\.id) == ["d0", "d1", "d2", "h", "d3", "d4"], "never four of one genre in a row")
        var liked = Taste()
        liked.genres = ["Horror": 9]
        #expect(pool.choose(liked, seen, 1).map(\.id) == ["h"])
    }

    @Test func aSurpriseIsNeverTheSameTwice() {
        struct T: Identifiable, Equatable { let id: String }
        let list = SurprisePick.eligible([T(id: "a"), T(id: "a"), T(id: "b"), T(id: "c")], hidesWatched: true) { $0.id == "c" }
        #expect(list.map(\.id) == ["a", "b"])
        #expect(SurprisePick.eligible([T(id: "c")], hidesWatched: false) { _ in true }.count == 1)
        var pick = SurprisePick(), numbers = SystemRandomNumberGenerator(), last: T?
        for _ in 0..<20 { let next = pick.next(of: list, using: &numbers); #expect(next != last); last = next }
        #expect(pick.next(of: [T(id: "a")], using: &numbers) != nil && pick.next(of: [T](), using: &numbers) == nil)
    }
}
