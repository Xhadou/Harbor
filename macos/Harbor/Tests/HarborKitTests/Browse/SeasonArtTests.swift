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
}
