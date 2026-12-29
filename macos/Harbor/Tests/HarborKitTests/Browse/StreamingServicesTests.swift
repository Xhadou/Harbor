import Foundation
import Testing
@testable import HarborKit

struct StreamingServicesTests {
    @Test func theProfilesOwnTicksLieOverTheUsualOnes() {
        #expect(StreamingService.ticked(nil).map(\.key) == ["netflix", "disney", "hulu", "prime", "apple", "max", "paramount", "peacock", "crunchyroll", "amcplus", "starz", "shudder"])
        #expect(StreamingService.ticked(["netflix": false, "mubi": true, "unknown": true]).map(\.key).suffix(2) == ["shudder", "mubi"])
        let mubi = StreamingService.numbered(11)!, one = mubi.turned(nil)
        #expect(one["mubi"] == true && one["netflix"] == true && one["tubi"] == false)
        let kept = StreamingService.numbered(8)!.turned(["netflix": true, "own": true])
        #expect(kept["netflix"] == false && kept["own"] == true)
        #expect(StreamingService.numbered(119)?.key == "prime" && StreamingService.numbered(5) == nil)
        #expect(Set(StreamingService.all.map(\.key)).count == 27)
    }

    @Test func aPageComesFilmsAndShowsApartAndKeepsItsPlace() async throws {
        let asked = AskedPaths()
        let http = web { q in
            asked.add(q)
            let first = (q.page - 1) * 3
            if q.page > 2 { return results([]) }
            return q.path == "discover/movie" ? results((1...3).map { film(first + $0) } + [film(1)]) : results((1...3).map { show(100 + first + $0) } + [show(900, nil, ["poster_path": .null])])
        }
        let b = browsing(http, settings: ["region": "in"])
        let titles = b.titles(on: StreamingService.all[3], ServiceCategory.all[7])
        let one = await titles.more()
        #expect(one.films.map(\.id) == ["tmdb:movie:1", "tmdb:movie:2", "tmdb:movie:3"] && one.shows.count == 3 && !one.done)
        let q = asked.all.first { $0.path == "discover/movie" }!.query
        #expect(q["with_watch_providers"] == "9|119" && q["watch_region"] == "IN" && q["with_genres"] == "28" && q["with_watch_monetization_types"] == "flatrate|free|ads")
        #expect(asked.all.first { $0.path == "discover/tv" }?.query["with_genres"] == "10759")
        let two = await titles.more(shows: false)
        #expect(two.films.count == 6 && two.shows.count == 3)
        #expect(Array(two.together.prefix(6)) == one.together)
        _ = await titles.more()
        let end = await titles.more()
        #expect(end.done && end.together.count == 12)
    }

    @Test func aKindTheCategoryDoesntHaveIsNotAsked() async {
        let asked = AskedPaths()
        let b = browsing(web { q in asked.add(q); return results([show(1)]) })
        let shown = await b.titles(on: StreamingService.all[0], ServiceCategory.all.first { $0.id == "reality" }!).more()
        #expect(shown.films.isEmpty && shown.filmsDone && shown.shows.count == 1 && asked.all.map(\.path) == ["discover/tv"])
    }

    @Test func aFailedPageIsSaidAndAskedAgain() async {
        let b = browsing(StubHTTP { _ in HTTPResponse(401, "{}") })
        let t = b.titles(on: StreamingService.all[0], ServiceCategory.all[0])
        #expect(await t.more().failure == .refused(401))
        #expect(await !t.more().done)
    }

    @Test func aChildAndAProfileWithoutAKeyHaveNone() {
        #expect(browsing(web { _ in nil }, settings: [:]).services.count == 12)
        #expect(browsing(web { _ in nil }, profile: child(7), settings: [:]).services.isEmpty)
        #expect(browsing(web { _ in nil }, settings: [:], key: nil).services.isEmpty)
    }
}

/// What a stand-in was asked, in order.
final class AskedPaths: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [WebAsk] = []
    func add(_ q: WebAsk) { lock.withLock { list.append(q) } }
    var all: [WebAsk] { lock.withLock { list } }
}
