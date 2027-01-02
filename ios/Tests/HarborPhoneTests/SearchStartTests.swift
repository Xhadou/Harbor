import HarborKit
import Testing
@testable import HarborPhone

@MainActor
struct SearchStartTests {
    private func film(_ id: String) -> TitleRef { TitleRef(id: id, type: "movie", name: id) }
    private func show(_ id: String) -> TitleRef { TitleRef(id: id, type: "series", name: id) }

    @Test func trendingTakesTurnsAndStopsAtTen() {
        let films = (1...8).map { film("f\($0)") }, shows = (1...8).map { show("s\($0)") }
        let all = SearchTrending.mix(movies: films, shows: shows, scope: .all, locked: [])
        #expect(all.map(\.id) == ["f1", "s1", "f2", "s2", "f3", "s3", "f4", "s4", "f5", "s5"])
        #expect(SearchTrending.mix(movies: films, shows: shows, scope: .movies, locked: []).map(\.id) == films.map(\.id))
        #expect(SearchTrending.mix(movies: films, shows: shows, scope: .shows, locked: []).map(\.id) == shows.map(\.id))
    }

    @Test func trendingLeavesOutWhatIsLockedAndRepeated() {
        let list = SearchTrending.mix(movies: [film("a"), film("a"), film("b")], shows: [show("c")], scope: .all, locked: [.shows])
        #expect(list.map(\.id) == ["a", "b"])
        #expect(SearchTrending.mix(movies: [], shows: [], scope: .all, locked: []).isEmpty)
    }

    @Test func noPillsWhereThereIsNothingToNarrow() {
        let offered: [SearchScope] = [.all, .movies, .shows, .people]
        #expect(SearchTrending.pills(offered, movies: [], shows: [], locked: []).isEmpty)
        #expect(SearchTrending.pills(offered, movies: [], shows: [show("s")], locked: [.shows]).isEmpty)
        #expect(SearchTrending.pills(offered, movies: [film("f")], shows: [], locked: []) == [.all, .movies, .shows])
    }

    @Test func changesAreKeptNewestFirstAndPerProfile() {
        let store = MemoryStore()
        let mine = RecentChanges(store, profile: "a")
        mine.record(["one"]); mine.record(["two"]); mine.record(["one"])
        #expect(mine.ids == ["one", "two"])
        for i in 0..<9 { mine.record(["r\(i)"]) }
        #expect(mine.ids == ["r8", "r7", "r6", "r5", "r4"])
        #expect(RecentChanges(store, profile: "b").ids.isEmpty)
        #expect(RecentChanges(store, profile: "a").ids == mine.ids)
    }

    @Test func onlyWordsThatFindSomethingAreOffered() {
        #expect(SettingsChips.offered(["a", "b", "c"]) { $0 != "b" } == ["a", "c"])
    }
}
