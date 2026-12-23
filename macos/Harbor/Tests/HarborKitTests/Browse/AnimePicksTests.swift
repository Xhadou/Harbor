import Foundation
import Testing
@testable import HarborKit

private func entry(_ id: Int, _ name: String) -> JSON {
    .object(["mal_id": JSON(id), "title": .string(name), "type": "TV", "images": .object(["jpg": .object(["large_image_url": .string("https://x/\(id).jpg")])]), "score": 8])
}
private func data(_ l: [JSON]) -> JSON { .object(["data": .array(l)]) }

struct AnimePicksTests {
    @Test func tuningReadsAndWritesTheReleasedFields() {
        var t = AnimeTuning(nil)
        #expect(t.hiddenOrigins == ["CN"] && t.hideWatched && t.genres.isEmpty)
        t.toggle(genre: 22); t.toggle(genre: 1); t.toggle(genre: 22); t.toggle(origin: "CN"); t.toggle(origin: "KR"); t.hideWatched = false
        let o = t.changes(now: 5).reduce(into: JSON.Object()) { $0[$1.0] = $1.1 }
        #expect(AnimeTuning(o) == t)
        #expect(o["animeFavoriteGenres"] == [1] && o["animeExcludeOrigins"] == ["KR"] && o["animePicksDismissedAt"] == 5)
    }

    @Test func picksFollowGenresAndWhatWasWatched() async {
        let http = StubHTTP { r in
            let a = WebAsk(r.url)
            if a.host.contains("anilist") {
                return HTTPResponse(200, JSON.object(["data": .object(["Page": .object(["media": .array([.object(["idMal": 31, "countryOfOrigin": "CN"])])])])]).serialized)
            }
            if a.path.hasSuffix("/anime/9/recommendations") { return HTTPResponse(200, data([.object(["entry": entry(20, "Liked After"), "votes": 5]), .object(["entry": entry(9, "Part Way"), "votes": 9])]).serialized) }
            if a.query["genres"] == "22" { return HTTPResponse(200, data([entry(30, "Love One"), entry(31, "From China"), entry(32, "Seen Love")]).serialized) }
            if a.path.hasSuffix("/top/anime"), a.query["filter"] == "airing" { return HTTPResponse(200, data([entry(30, "Love One"), entry(40, "On Air"), entry(41, "In The Hero")]).serialized) }
            return HTTPResponse(200, data([]).serialized)
        }
        var t = AnimeTuning(nil)
        t.toggle(genre: 22)
        let got = await browsing(http).animePicks(t, watching: [meta("mal:9", "Part Way", type: "series")], hero: [meta("mal:41", "In The Hero")], seen: SeenTitles(ids: ["mal:32"]))
        #expect(got.map(\.name) == ["Liked After", "Love One", "On Air"])
        #expect(await browsing(http, profile: child(7)).animePicks(t, watching: [], hero: [], seen: SeenTitles()).isEmpty)
    }

    @Test func nothingShownInTheLastThreeDaysComesBack() async {
        let http = StubHTTP { r in
            let a = WebAsk(r.url)
            if a.path.hasSuffix("/top/anime"), a.query["filter"] == "bypopularity" { return HTTPResponse(200, data((50..<90).map { entry($0, "Show Number \($0)") }).serialized) }
            if a.path.hasSuffix("/top/anime"), a.query["filter"] == "airing" { return HTTPResponse(200, data([entry(40, "On Air")]).serialized) }
            return HTTPResponse(200, data([]).serialized)
        }
        let b = browsing(http), now = b.clock.now()
        var shown = ShownPicks()
        let first = await b.animePicks(AnimeTuning(nil), watching: [], hero: [], seen: SeenTitles(), shown: shown)
        #expect(first.count == 24)
        shown.show(first.map(\.name), at: now - 2 * dayLength)
        let second = await b.animePicks(AnimeTuning(nil), watching: [], hero: [], seen: SeenTitles(), shown: shown)
        // Seventeen others; what is on air now fills up, as there is nothing else.
        #expect(Set(second.map(\.id)).intersection(first.map(\.id)).subtracting(["mal:40"]).isEmpty && second.count >= 16)
        // Three days on they may come again, in another order than the last visit's.
        var old = ShownPicks()
        old.show(first.map(\.name), at: now - 3 * dayLength)
        #expect(old.recent(now).isEmpty)
        let later = await b.animePicks(AnimeTuning(nil), watching: [], hero: [], seen: SeenTitles(), shown: old)
        #expect(later.count == 24 && later.map(\.id) != first.map(\.id))
        // Twelve visits are remembered.
        for i in 0..<20 { old.show(["Title \(i)"], at: now) }
        #expect(old.visits == 21 && old.turns.count == 12)
    }
}
