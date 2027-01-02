import SwiftUI
import Testing
@testable import HarborKit
@testable import HarborPhone

@MainActor
struct BecauseTests {
    private func film(_ id: String, _ type: String = "movie") -> TitleRef { TitleRef(id: id, type: type, name: id) }
    private func seenAt(_ id: String, _ date: Int, _ type: String = "movie") -> LibraryEntry { LibraryEntry(LibItem(id: id, name: id, type: type), date: date, watched: true, point: nil) }
    private func row(_ id: String, ranked: Bool = false) -> HomePart {
        var r = ShelfRow(id: id, title: id, addon: nil, type: "movie", items: [film("\(id)0")], key: id)
        r.ranked = ranked ? true : nil
        return .row(r)
    }

    @Test func seedsAreNewestFirstOncePerTitle() {
        let history = [seenAt("a", 1), seenAt("b", 3), seenAt("b", 2), seenAt("c", 4), seenAt("d", 0)]
        #expect(Because.seeds(history, held: []).map(\.id) == ["c", "b", "a"])
    }

    @Test func heldSeedsAreSkipped() {
        let history = [seenAt("film", 2), seenAt("show", 1, "series")]
        #expect(Because.seeds(history, held: [.movies]).map(\.id) == ["show"])
    }

    @Test func picksDropTheSeedTheWatchedAndTheHeld() {
        let liked = ["seed", "seen", "a", "b", "c", "d", "e"].map { film($0) } + [film("s", "series")]
        let picks = Because.picks(liked, seed: "seed", seen: SeenTitles(ids: ["seen"]), held: [.shows])
        #expect(picks.map(\.id) == ["a", "b", "c", "d", "e"])
    }

    @Test func underFivePicksIsNoRow() {
        #expect(Because.picks(["a", "b", "c", "d"].map { film($0) }, seed: "x", seen: SeenTitles(ids: []), held: []).isEmpty)
    }

    @Test func placedAfterTheFirstUnrankedRow() {
        let parts = [.hero, row("top", ranked: true), row("first"), .series, row("second"), row(Because.key)]
        #expect(Because.place(parts, look: HomeArrangement(JSON.Object())).map(\.id) == ["hero", "top", "first", Because.key, "series", "second"])
    }

    @Test func theProfilesOrderWins() {
        let app = AppModel()
        app.center.homeDoc = ["order": [.string(Because.key), "a"]]
        app.allRows = ["a", Because.key].map { ShelfRow(id: $0, title: $0, addon: nil, type: "movie", items: [film("\($0)0")], key: $0, whole: true) }
        app.arrangeRows()
        #expect(app.homeParts.map(\.id) == [Because.key, "a"])
    }

    @Test func aHiddenRowIsNotShown() {
        let app = AppModel()
        app.center.homeDoc = ["hidden": [.string(Because.key)]]
        app.allRows = ["a", Because.key].map { ShelfRow(id: $0, title: $0, addon: nil, type: "movie", items: [film("\($0)0")], key: $0, whole: true) }
        app.arrangeRows()
        #expect(app.homeParts.map(\.id) == ["a"])
    }

    @Test func itIsNotStoredForTheNextLaunch() {
        var content = HomeContent()
        content.rows = ["a", Because.key].map { ShelfRow(id: $0, title: $0, addon: nil, type: "movie", items: [film($0)], key: $0) }
        let who = "because-test"
        content.write(who)
        defer { try? FileManager.default.removeItem(at: HomeContent.file(who)) }
        #expect(HomeContent.cached(who)?.rows.map(\.id) == ["a"])
    }

    @Test func aChildGetsNone() {
        let app = AppModel()
        app.browse = BrowseSession(profile: Profile(syncId: "k", name: "Kid", color: "#fff", isPrimary: false, kid: true), profiles: [], settings: nil, descriptors: [], tmdbKey: "key", watched: [], model: app,
                                   service: "http://127.0.0.1:1", http: Held(open: true))
        #expect(BecauseRow.asked(app) == nil)
    }
}
