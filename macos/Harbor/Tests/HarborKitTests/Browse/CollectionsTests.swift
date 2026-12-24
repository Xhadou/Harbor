import Foundation
import Testing
@testable import HarborKit

/// Collections somebody made (tests/collection-draft-save.test.ts, collections-durable.test.ts).
/// The Mac's cases about its browser storage running full have no counterpart: a `Store` keeps
/// what it is given.
struct MyCollectionsTests {
    private let store = MemoryStore()
    private let key = "harbor.collections.v1"

    private func make(_ profile: String? = nil) -> MyCollections {
        let n = Locked(0)
        return MyCollections(store, profile: profile, now: { 1000 }, newId: { n.withLock { $0 += 1; return "new-\($0)" } })
    }

    private func saved(_ key: String? = nil) throws -> [JSON] { 
        let text = try #require(store.string(key ?? self.key))
        return try #require(try JSON(parsing: text).array)
    }

    @Test func savingADraftMakesTheCollectionOnlyThen() throws {
        let c = make()
        #expect(c.all.isEmpty)
        #expect(store.string(key) == nil)
        try c.save(TitleCollection(id: "new-id", name: "  Heists ", description: "Best ones", tags: ["crime"], numbered: true, items: [.init(id: "tt1", type: "movie", name: "One")]))
        let s = try #require(c.all.first)
        #expect(s.id == "new-id")
        #expect(s.name == "Heists")
        #expect(s.description == "Best ones")
        #expect(s.numbered)
        #expect(s.tags == ["crime"])
        #expect(s.items.map(\.id) == ["tt1"])
        #expect(s.createdAt == 1000)
    }

    @Test func savingADraftOfOneThatIsThereReplacesItsFields() throws {
        store.set(#"[{"id":"c1","name":"Old","description":"d","items":[],"createdAt":1,"updatedAt":1}]"#, for: key)
        try make().save(TitleCollection(id: "c1", name: "New", description: ""))
        let s = try #require(make().all.first)
        #expect(s.name == "New")
        #expect(s.description == nil)
        #expect(s.createdAt == 1)
        #expect(s.updatedAt == 1000)
    }

    @Test func aDraftWithoutANameOrPastTheLimitIsNotSaved() throws {
        #expect(throws: MyCollections.Failure.invalid) { try make().save(TitleCollection(id: "x", name: "  ")) }
        store.set(JSON.array((0..<MyCollections.most).map { ["id": .string("c\($0)"), "name": .string("C\($0)"), "items": []] }).serialized, for: key)
        #expect(throws: MyCollections.Failure.full) { try make().save(TitleCollection(id: "one-more", name: "More")) }
        #expect(throws: MyCollections.Failure.full) { try make().create("More") }
        #expect(make().all.count == MyCollections.most)
    }

    @Test func anEditKeepsWhatThisBuildDoesntKnow() throws {
        store.set("""
        [{"id":"a","name":"A","items":[{"id":"tt1","type":"movie","name":"One","addonOrigin":{"id":"x","name":"X"},"videos":[{"id":"v"}],"later":1},{"id":"tt2","type":"movie","name":"Two"}],
          "coverImage":"/themes/api/images/1","sourceHandle":"h","sourceId":"s","fromANewerMac":{"a":[1]},"createdAt":1,"updatedAt":1},
         {"id":"b","name":"B","items":[],"other":true}, "not one"]
        """, for: key)
        let c = make()
        let before = try saved()
        try c.rename("a", "Renamed")
        try c.add(.init(id: "tt3", name: "Three"), to: "a")
        try c.addTag(" two   words <b> ", to: "a")
        try c.number("a", true)
        try c.reorder("a", ["tt3", "gone", "tt1"])
        #expect(c.collection("a")?.items.map(\.id) == ["tt3", "tt1", "tt2"])
        #expect(c.collection("a")?.tags == ["two words b"])
        // A server's image can't be shown here, and the editor's save doesn't lose it.
        var draft = try #require(c.collection("a"))
        #expect(draft.coverImage == nil)
        draft.description = "More"
        try c.save(draft)
        try c.move("tt1", from: "a", to: "b")
        let now = try saved()
        #expect(now[2] == "not one")
        #expect(now[0]["fromANewerMac"] == before[0]["fromANewerMac"])
        #expect(now[0]["sourceHandle"] == "h")
        #expect(now[0]["coverImage"] == "/themes/api/images/1")
        #expect(now[0]["description"] == "More")
        #expect(now[1]["other"] == true)
        #expect(now[1]["items"]?[0] == before[0]["items"]?[0])
        #expect(c.collection("a")?.items.map(\.id) == ["tt3", "tt2"])
    }

    @Test func putsInTakesOutAndMoves() throws {
        let c = make()
        let a = try c.create("A", items: [.init(id: "tt1")]), b = try c.create("B")
        #expect(try c.add(.init(id: "tt1"), to: a) == .alreadyThere)
        #expect(try c.add(.init(id: "kitsu:7"), to: a) == .added)
        #expect(c.collection(a)?.items.last?.type == "series")
        #expect(c.containing("tt1") == [a])
        #expect(try c.move("tt1", from: a, to: a) == .unchanged)
        #expect(try c.move("tt1", from: a, to: b) == .moved)
        #expect(c.containing("tt1") == [b])
        #expect(throws: MyCollections.Failure.missing) { try c.move("tt9", from: a, to: b) }
        #expect(try c.remove("tt1", from: b) == .removed)
        #expect(try c.remove("tt1", from: b) == .unchanged)
        #expect(throws: MyCollections.Failure.missing) { try c.add(.init(id: "tt1"), to: "nope") }
        #expect(throws: MyCollections.Failure.invalid) { try c.add(.init(id: " "), to: a) }
        for i in 1..<100 { try c.add(.init(id: "x\(i)"), to: a) }
        #expect(throws: MyCollections.Failure.full) { try c.add(.init(id: "past"), to: a) }
        #expect(try c.clear(a) == .removed)
        try c.delete(a)
        #expect(c.all.map(\.id) == [b])
        #expect(throws: MyCollections.Failure.missing) { try c.delete(a) }
    }

    @Test func aFixedMatchTakesTheOthersPlace() throws {
        let c = make()
        let a = try c.create("A", items: [.init(id: "wrong", name: "W"), .init(id: "tt2"), .init(id: "tt5")])
        try c.update("wrong", in: a, id: "tt5", name: "Right", poster: "p")
        #expect(c.collection(a)?.items.map(\.id) == ["tt5", "tt2"])
        #expect(c.collection(a)?.items[0].name == "Right")
    }

    @Test func aDocumentThatCantBeReadIsLeftAlone() {
        store.set("{bad", for: key)
        #expect(make().all.isEmpty)
        #expect(throws: MyCollections.Failure.unreadable) { try make().create("A") }
        #expect(store.string(key) == "{bad")
    }

    @Test func aProfileWithItsOwnSettingsHasItsOwn() throws {
        store.set(#"[{"id":"s","name":"Shared","items":[],"updatedAt":1}]"#, for: key)
        let own = make("b")
        #expect(own.all.map(\.name) == ["Shared"])
        _ = try own.create("Mine")
        #expect(own.all.map(\.name) == ["Mine", "Shared"])
        #expect(make().all.map(\.name) == ["Shared"])
        #expect(try saved("harbor.collections.b").count == 2)
    }

    @Test func tagsAreFewAndShort() throws {
        let c = make()
        let a = try c.create("A")
        for i in 0..<8 { try c.addTag("t\(i)", to: a) }
        #expect(try c.addTag("T1", to: a) == .alreadyThere)
        #expect(throws: MyCollections.Failure.full) { try c.addTag("more", to: a) }
        try c.removeTag("T1", from: a)
        #expect(c.collection(a)?.tags.count == 7)
        #expect(MyCollections.tag(String(repeating: "a", count: 40)).count == 24)
    }

    @Test func aKidSeesOnlyWhatItsAgeMay() async throws {
        let http = web { a in
            a.path == "movie/1" ? ["release_date": "2000-01-01", "genres": [["id": 10751]], "release_dates": ["results": [["iso_3166_1": "US", "release_dates": [["certification": "G"]]]]]] : nil
        }
        let c = TitleCollection(id: "a", name: "A", items: [.init(id: "tmdb:movie:1"), .init(id: "tmdb:movie:2"), .init(id: "m", type: "manga")])
        #expect(await browsing(http, profile: child(7)).allowed(c).items.map(\.id) == ["tmdb:movie:1"])
        #expect(await browsing(http).allowed(c).items.count == 3)
    }
}

/// Collections as rows of a page (tests/page-collection-membership.test.ts).
struct CollectionRowsTests {
    private let store = MemoryStore()
    private let key = "harbor.pagecollrows.v1"
    private let known = ["a", "b", "c", "d", "e", "f", "g"]

    private func set(_ present: Bool = true) throws -> MyCollections.Change { try CollectionRows(store).set("c", on: .home, present, known: known) }

    @Test func keepsTheRestAndAsksForNothingTwice() throws {
        store.set(#"{"home":["a","b","d","e","f"],"movies":["other"],"extra":{"preserved":true}}"#, for: key)
        #expect(try set() == .added)
        let s = try JSON(parsing: store.string(key)!)
        #expect(s["home"] == ["a", "b", "d", "e", "f", "c"])
        #expect(s["extra"] == ["preserved": true])
        #expect(try set() == .alreadyThere)
        #expect(CollectionRows(store).pages(with: "c") == [.home])
        #expect(try set(false) == .removed)
        #expect(try set(false) == .unchanged)
    }

    @Test func refusesAFullPageABadDocumentAndOneThatIsGone() {
        store.set(#"{"home":["a","b","d","e","f","g"]}"#, for: key)
        #expect(throws: MyCollections.Failure.full) { try set() }
        for bad in ["{bad", #"{"home":"a"}"#, #"{"home":["a","a"]}"#, #"{"movies":[1]}"#] {
            store.set(bad, for: key)
            #expect(throws: MyCollections.Failure.unreadable) { try set() }
            #expect(store.string(key) == bad)
        }
        #expect(throws: MyCollections.Failure.missing) { try CollectionRows(store).set("z", on: .home, true, known: known) }
    }

    @Test func anothersCollectionsTakeNoPlace() throws {
        store.set(#"{"home":["o1","o2","o3","o4","o5","o6"]}"#, for: key)
        #expect(try set() == .added)
        #expect(try JSON(parsing: store.string(key)!)["home"]?.array?.count == 7)
        #expect(CollectionRows(store).pages(with: "c") == [.home])
        #expect(CollectionRows(store).ids(.home, of: known) == ["c"])
        #expect(try set() == .alreadyThere)
        #expect(try set(false) == .removed)
    }

    @Test func aRowOnThePageItWasPutOn() async throws {
        let mine = MyCollections(store)
        let id = try mine.create("Heists", items: [.init(id: "tt1", name: "One", poster: "p"), .init(id: "m1", type: "manga", poster: "p")])
        let empty = try mine.create("Empty")
        let rows = CollectionRows(store)
        for i in [empty, id] { try rows.set(i, on: .movies, true, known: mine.all.map(\.id)) }
        let b = browsing(web { _ in results([]) })
        let page = b.movies(lead: b.rows(.movies, rows, mine))
        await page.load()
        let row = try #require(await page.page.rows.first)
        #expect(row.key == "collection-\(id)")
        #expect(row.title == "Heists")
        #expect(row.items.map(\.id) == ["tt1"])
        rows.purge(id)
        #expect(rows.ids(.movies, of: mine.all.map(\.id) + [id]) == [empty])
    }
}

/// TMDB's collections (collections.tsx, use-category-feed.ts).
struct SagasTests {
    @Test func plainNames() {
        #expect(SagaFeed.plain("Alien Collection") == "Alien")
        #expect(SagaFeed.plain("Rambo - The Collection") == "Rambo")
        #expect(SagaFeed.plain("Collection") == "Collection")
        #expect(Browsing.sameSaga("The Matrix Collection", "Matrix"))
        #expect(Browsing.sameSaga("James Bond Collection", "James Bond 007"))
        #expect(!Browsing.sameSaga("Aliens", "Alien"))
        #expect(!Browsing.sameSaga("Collection", "Trilogy"))
    }

    @Test func everythingPagesOnAndLeavesOutHarborsOwn() async {
        let http = web { a in
            a.path == "search/collection" && a.query["query"] == "collection"
                ? results([["id": 1, "name": "Star Wars Collection"], ["id": JSON(a.page * 10), "name": .string("Set \(a.page) Collection"), "backdrop_path": "/b.jpg"], ["id": 7, "name": "Twice"]], ["total_pages": 2]) : nil
        }
        let f = browsing(http).sagas()
        #expect(await f.shown.picked.count == collectionsCatalog.count)
        await f.more()
        let s = await f.more()
        #expect(s.found.map(\.name) == ["Set 1", "Twice", "Set 2"])
        #expect(s.found[0].backdrop == "https://image.tmdb.org/t/p/w1280/b.jpg")
        #expect(s.done)
    }

    @Test func aSearchWaitsAndShowsWhatItFinds() async throws {
        let waits = Locked<[Int]>([])
        let http = web { a in a.query["query"] == "star" ? results([["id": 10, "name": "Star Wars Collection"]], ["total_pages": 1]) : nil }
        let b = Browsing(profile: grownUp, settings: nil, tmdbKey: "k", http: http, clock: clock(), sleep: { ms in waits.withLock { $0.append(ms) } })
        let s = await b.sagas(.search(" star ")).more()
        #expect(s.found.map(\.name) == ["Star Wars"])
        #expect(s.picked.isEmpty)
        #expect(waits.withLock { $0 } == [350])
        // Typed on: the request that was waiting is never sent.
        let stuck = Browsing(profile: grownUp, settings: nil, tmdbKey: "k", http: http, clock: clock())
        let before = http.sent.count
        let feed = stuck.sagas(.search("star"))
        let task = Task { await feed.more() }
        task.cancel()
        #expect(await task.value.failure == nil)
        #expect(http.sent.count == before)
    }

    @Test func aCategoryLooksIntoEachCollection() async {
        let http = web { a in
            if a.path == "search/collection" { return results([["id": 1, "name": "Big Collection"], ["id": 2, "name": "Small Collection"], ["id": 3, "name": "Batman Forever Collection"], ["id": 4, "name": "Lost"]], ["total_pages": 1]) }
            func parts(_ n: Int, _ genre: Int) -> JSON { .array((1...n).map { film($0, nil, ["genre_ids": [JSON(genre)]]) }) }
            switch a.path {
            case "collection/1": return ["id": 1, "name": "Big Collection", "parts": parts(5, 27)]
            case "collection/2": return ["id": 2, "name": "Small Collection", "parts": parts(1, 27)]
            case "collection/3": return ["id": 3, "name": "Batman Forever Collection", "parts": parts(3, 28), "backdrop_path": "/x.jpg"]
            default: return nil
            }
        }
        func found(_ c: String) async -> [String] { await browsing(http).sagas(.category(c)).more().found.map(\.name) }
        #expect(await found("Sagas") == ["Big"])
        #expect(await found("Horror") == ["Big"])
        #expect(await found("Superheroes") == ["Batman Forever"])
        #expect(await found("Comedy") == [])
        #expect(await browsing(http).sagas(.category("Horror")).shown.picked.contains { $0.name == "Halloween" })
    }

    @Test func aFailureIsAskedAgain() async {
        let up = Locked(false)
        let http = web { a in
            if a.path != "search/collection" || !up.withLock({ $0 }) { return nil }
            return results([["id": 5, "name": "A"]], ["total_pages": 1])
        }
        let f = browsing(http).sagas()
        #expect(await f.more().failure == .refused(404))
        up.withLock { $0 = true }
        let s = await f.more()
        #expect(s.failure == nil)
        #expect(s.found.count == 1)
        #expect(await browsing(http, key: nil).sagas().more().failure == .noKey)
    }

    @Test func aSagasFilmsInOrderFoundByNameWhenItMoved() async throws {
        let http = web { a in
            switch a.path {
            case "collection/9": ["id": 9, "name": "Saga Collection", "parts": [film(2, "Second", ["release_date": "2005-01-01"]), film(3, "Unnamed", ["release_date": "", "poster_path": nil]), film(1, "First", ["release_date": "2001-01-01"])]]
            case "search/collection": results([["id": 8, "name": "Other"], ["id": 9, "name": "Saga Collection"]])
            default: nil
            }
        }
        #expect(try await browsing(http).saga(9)?.parts.map(\.name) == ["First", "Second", "Unnamed"])
        #expect(try await browsing(http).saga(1, name: "The Saga")?.id == 9)
        #expect(try await browsing(http).saga(1) == nil)
        // Nothing about these is known to suit a child.
        #expect(try await browsing(http, profile: child(7)).saga(9) == nil)
        let kid = browsing(http, profile: child(7)).sagas()
        #expect(await kid.more().found.isEmpty)
        #expect(await kid.shown.picked.isEmpty)
    }
}
