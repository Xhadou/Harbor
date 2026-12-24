import Foundation
import Testing
@testable import HarborKit

struct LibraryKeptTests {
    @Test func staysAsItWasLeft() {
        let store = MemoryStore(), kept = LibraryKept(store)
        var saved = LibraryView(), history = LibraryView()
        kept.fill(&saved, history: false); kept.fill(&history, history: true)
        #expect(!saved.hideWatched && saved.byDate && !history.episodes && history.byDate)
        saved.hideWatched = true
        history.episodes = true; history.byDate = false
        kept.keep(saved, history: false); kept.keep(history, history: true)
        // As the released app writes them.
        #expect(store.string("harbor.library.hide-watched") == "1" && store.string("harbor.history.view") == "episodes")
        #expect(store.string("harbor.history.flat") == "1" && store.string("harbor.watchlist.flat") == "0")
        var a = LibraryView(), b = LibraryView()
        kept.fill(&a, history: false); kept.fill(&b, history: true)
        #expect(a.hideWatched && a.byDate && !a.episodes && b.episodes && !b.byDate && !b.hideWatched)
    }

    @Test func whatIsLeftOfOne() {
        func left(_ s: LibState?) -> Int? { LibraryEntry(LibItem(id: "a", type: "movie", state: s), date: nil, point: nil).leftMs }
        #expect(left(LibState(timeOffset: 30, duration: 100)) == 70)
        #expect(left(LibState(timeOffset: 95, duration: 100)) == nil)
        #expect(left(nil) == nil)
    }

    private struct Seeded: RandomNumberGenerator { var n: UInt64; mutating func next() -> UInt64 { n = n &* 6364136223846793005 &+ 1442695040888963407; return n } }

    /// tests/library-featured.test.ts
    @Test func theBannerKeepsItsTitles() {
        var g = Seeded(n: 7), f = LibraryFeatured()
        let ten = (0..<10).map { (id: "t\($0)", art: $0 >= 6) }
        let first = f.pick(ten, tab: "library", using: &g)
        #expect(first.count == 4 && Set(first) == ["t6", "t7", "t8", "t9"])
        #expect(f.pick(ten.reversed(), tab: "library", using: &g) == first)
        // One that went is replaced; the others stay where they are.
        let less = f.pick(ten.filter { $0.id != first[1] }, tab: "library", using: &g)
        #expect(less.count == 4 && Array(less.prefix(3)) == [first[0], first[2], first[3]])
        #expect(f.pick([(id: "x", art: false), (id: "x", art: true)], tab: "history", using: &g) == ["x"])
        #expect(f.pick([], tab: "library", using: &g).isEmpty)
    }
}
