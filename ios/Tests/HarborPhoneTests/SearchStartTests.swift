import Foundation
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

    @Test func aPillThatIsNoLongerOfferedFallsBackToAll() {
        #expect(SearchScope.shows.within([.all, .movies]) == .all)
        #expect(SearchScope.movies.within([.all, .movies]) == .movies)
    }

    @Test func trendingIsNeverShownUnderOtherRules() {
        let kept = SearchTrending.Lists().taking(movies: [film("f")], shows: [show("s")], under: "open")
        #expect(kept.under("open").movies.map(\.id) == ["f"])
        #expect(kept.under("anime locked").movies.isEmpty && kept.under("anime locked").shows.isEmpty)
        // A fetch that fails keeps what is shown, but only what was fetched under the same rules.
        #expect(kept.taking(movies: [], shows: [], under: "open") == kept)
        #expect(kept.taking(movies: [], shows: [], under: "anime locked").movies.isEmpty)
    }

    /// `hits` leaves out a row that is switched off, so "Recently changed" can't lead to one.
    @Test func aRowThatIsOffIsNotAmongThoseToFind() async {
        let app = AppModel(store: MemoryStore())
        let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true)
        app.takeProfiles([me])
        app.enter(me)
        for _ in 0..<6000 where app.phase != .main { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(SettingsCatalog.hits(app).contains { $0.row.id == "resumePrompt" })
        app.change("resumePlayback", false)
        #expect(app.setting("resumePlayback")?.looseBool == false)
        #expect(!SettingsCatalog.hits(app).contains { $0.row.id == "resumePrompt" })
    }

    @Test func aRemovedProfileLeavesNoChangesOrSearches() async {
        let app = AppModel(store: MemoryStore()), gone = "t_\(UUID().uuidString)"
        RecentChanges(app.store, profile: gone).record(["instantPlay"])
        RecentSearches(app.store, profile: gone).add("dune")
        RecentChanges(app.store, profile: "stays").record(["instantPlay"])
        await app.forget([gone])
        #expect(RecentChanges(app.store, profile: gone).ids.isEmpty)
        #expect(RecentSearches(app.store, profile: gone).list.isEmpty)
        #expect(RecentChanges(app.store, profile: "stays").ids == ["instantPlay"])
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
