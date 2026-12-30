import Foundation
import Testing
@testable import HarborKit

struct OpenCardsTests {
    private func film(_ id: String, _ day: String?) -> Meta {
        Meta(id: id, type: "movie", name: id, releaseInfo: day.map { String($0.prefix(4)) }, released: day)
    }

    @Test func aCollectionPlaysTheNextFilmNotWatched() {
        let parts = [film("a", "2001-01-01"), film("b", "2003-01-01"), film("c", "2030-01-01"), film("d", nil)]
        func pick(_ seen: Set<String>) -> String? { CollectionPick.film(parts, today: "2026-12-24") { seen.contains($0.id) }?.id }
        #expect(pick([]) == "a")
        #expect(pick(["a"]) == "b")
        // All that are out: from the beginning again.
        #expect(pick(["a", "b"]) == "a")
        #expect(CollectionPick.film([film("c", "2030-01-01")], today: "2026-12-24") { _ in false } == nil)
        #expect(CollectionPick.film([film("t", "2026-12-24")], today: "2026-12-24") { _ in false }?.id == "t")
        #expect(CollectionPick.years(parts) == "2001–2030")
        #expect(CollectionPick.years([parts[0]]) == "2001")
        #expect(CollectionPick.years([parts[3]]) == nil)
    }

    @Test func theWordsBesideACardKeepTheirMeasure() {
        #expect(CardPreviewRules.side(300) == (280, 240))
        #expect(CardPreviewRules.side(200) == (180, 216))
        #expect(CardPreviewRules.side(500) == (480, 288))
    }

    @Test func aShowsFreshEpisodesAreThoseSinceItWasLastWatched() {
        let now = isoMs("2026-12-20T12:00:00.000Z")
        func v(_ day: String?) -> Video { Video(id: "x", season: 1, episode: 1, released: day.map { $0 + "T00:00:00.000Z" }) }
        let item = LibItem(id: "tt1", name: "S", type: "series", poster: nil, mtime: "2026-01-01T00:00:00.000Z", state: LibState(lastWatched: "2026-12-10T00:00:00.000Z"))
        #expect(NewEpisodes.fresh(item, [v("2026-12-09"), v("2026-12-11"), v("2026-12-18"), v("2026-12-25"), v(nil)], now: now, zone: .gmt) == 2)
        var old = item
        old.state = nil // never played here: from when it was last touched, but never further back than 45 days
        #expect(NewEpisodes.fresh(old, [v("2026-02-01"), v("2026-11-20")], now: now, zone: .gmt) == 1)
        old.type = "movie"
        #expect(NewEpisodes.fresh(old, [v("2026-12-18")], now: now, zone: .gmt) == 0)
    }

    @Test func whoWatchedATitleLast() {
        var doc: JSON.Object = ["tt1": "old-way", "tt2": ["p": "mum", "t": 5, "new": "kept"], "tt3": 7]
        #expect(WatchedBy.read(doc) == ["tt1": "old-way", "tt2": "mum"])
        #expect(!WatchedBy.note(&doc, title: "tt2", profile: "mum", at: 5))
        #expect(doc["tt2"]?.object?["new"] == "kept")
        #expect(WatchedBy.note(&doc, title: "tt2", profile: "dad", at: 9))
        #expect(doc["tt2"]?.object?["p"] == "dad" && doc["tt2"]?.object?["t"] == 9)
        for i in 0..<400 { _ = WatchedBy.note(&doc, title: "x\(i)", profile: "dad", at: 100 + i) }
        #expect(doc.count == WatchedBy.most)
        #expect(doc["tt2"] == nil && doc["x399"] != nil && doc["x100"] != nil && doc["x99"] == nil)
    }

    @Test func itsFaceShowsOnlyWhereTheProfilesWatchTogether() {
        func p(_ id: String, main: Bool = false, with share: String? = nil) -> Profile { Profile(syncId: id, name: id, color: "#fff", isPrimary: main, shareWith: share) }
        let all = [p("a", main: true), p("b", with: "a"), p("c")]
        let together: JSON.Object = ["libraryPerProfile": false, "_libraryPerProfileV1": true]
        #expect(WatchedBy.onCard("b", active: all[0], profiles: all, settings: together)?.syncId == "b")
        #expect(WatchedBy.onCard("a", active: all[1], profiles: all, settings: together)?.syncId == "a")
        #expect(WatchedBy.onCard("a", active: all[0], profiles: all, settings: together) == nil)
        #expect(WatchedBy.onCard("c", active: all[0], profiles: all, settings: together) == nil)
        #expect(WatchedBy.onCard("b", active: all[0], profiles: all, settings: nil) == nil)
        #expect(WatchedBy.onCard("gone", active: all[0], profiles: all, settings: together) == nil)
    }
}
