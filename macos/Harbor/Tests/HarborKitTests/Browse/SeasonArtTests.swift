import Foundation
import Testing
@testable import HarborKit

struct SeasonArtTests {
    private func entry(_ id: String, _ start: String?, _ format: String? = "TV", art: Bool = true, current: Bool = false) -> FranchiseEntry {
        FranchiseEntry(meta: Meta(id: id, type: "series", name: id, background: art ? "b" : nil), start: start, format: format, isCurrent: current)
    }

    @Test func aChosenSeasonIsTheEntryThatBeganThen() {
        let all = [entry("one", "2013-04-07", current: true), entry("two", "2017-04-01"), entry("film", "2017-04-02", "MOVIE"), entry("three", "2018"), entry("bare", "2020-12-07", art: false)]
        func of(_ day: String?) -> String? { FranchiseEntry.of(season: day, in: all, anchor: "x")?.meta.id }
        #expect(of("2017-04-02T00:00:00Z") == "two" && of("2018-07-23") == "three")
        // The page's own entry, one too far off, one without a picture, and no day at all.
        #expect(of("2013-04-07") == nil && of("2019-04-29") == nil && of("2020-12-07") == nil && of(nil) == nil)
        #expect(FranchiseEntry.of(season: "2017-04-01", in: all, anchor: "two") == nil)
        #expect(FranchiseEntry.of(season: "2017-04-01", in: [all[1]], anchor: "x") == nil)
    }

    @Test func theWalkGoesSixStepsAndNamesAnAnnouncedSeasonsYear() async {
        let http = StubHTTP { q in
            if q.url.contains("ani.zip") { return HTTPResponse(status: 200, body: Data(#"{"mappings":{"anilist_id":1}}"#.utf8)) }
            guard q.url.contains("anilist"), let ids = (try? JSON(parsing: String(decoding: q.body ?? Data(), as: UTF8.self)))?["variables"]?["ids"]?.array?.compactMap(\.looseInt) else { return HTTPResponse(status: 404, body: Data()) }
            let media = ids.map { id in
                #"{"id":\#(id),"format":"TV","title":{"romaji":"Part \#(id)"},"status":"\#(id == 7 ? "NOT_YET_RELEASED" : "FINISHED")","startDate":{"year":\#(2000 + id)},"relations":{"edges":[{"relationType":"\#(id == 2 ? "SIDE_STORY" : "SEQUEL")","node":{"id":\#(id + 1),"type":"ANIME"}},{"relationType":"CHARACTER","node":{"id":99,"type":"ANIME"}}]}}"#
            }
            return HTTPResponse(status: 200, body: Data(#"{"data":{"Page":{"media":[\#(media.joined(separator: ","))]}}}"#.utf8))
        }
        let b = browsing(http)
        let all = await b.franchise(of: Meta(id: "anilist:1", type: "series", name: "Part 1"), facts: nil)
        #expect(all.map(\.meta.name) == (1...7).map { "Part \($0)" } && all.first?.isCurrent == true)
        #expect(FranchiseEntry.ahead(all).map(\.meta.releaseInfo) == ["2007"])
    }
}
