import Foundation
import Testing
@testable import HarborKit

struct LaterRowsTests {
    private func rows(_ language: String, _ day: String, key: String? = "k") async -> (rows: [RowSpec], http: StubHTTP) {
        let http = web { _ in results((1...3).map { film($0) }) }
        return (browsing(http, key: key, clock: clock("\(day)T12:00:00Z")).homeLanguageRows(language), http)
    }

    @Test func arabicHasItsOwnCinema() async throws {
        let (rows, http) = await rows("ar", "2026-12-24")
        #expect(rows.map(\.key) == ["arabic-ramadan", "arabic-drama", "arabic-movies", "arabic-classics", "arabic-khaleeji", "arabic-comedy", "arabic-trending"])
        #expect(try await rows[4].fetch(1).count == 3)
        let q = try #require(http.sent.last.map { WebAsk($0.url) }).query
        #expect(q["with_original_language"] == "ar" && q["with_origin_country"] == "SA|AE|KW|QA|BH|OM" && q["language"] == "ar-SA" && q["sort_by"] == "popularity.desc")
        _ = try await rows[6].fetch(1)
        #expect(http.sent.last.map { WebAsk($0.url).query }?["primary_release_date.gte"] == "2025-06-24")
        // Ten films looked up by name; one found twice is there once.
        #expect(try await rows[3].fetch(1).map(\.id) == ["tmdb:movie:1"] && http.sent.count { $0.url.contains("search/movie") } == 10)
        #expect(await self.rows("de", "2026-12-24").rows.isEmpty)
        #expect(await self.rows("ar", "2026-12-24", key: nil).rows.isEmpty)
    }

    @Test(arguments: [("2026-12-09", false), ("2026-12-10", true), ("2027-01-14", true), ("2027-01-15", false), ("2026-06-01", false)])
    func russiansNewYearFilmsAreForTheHolidays(_ day: String, _ there: Bool) async {
        let keys = await rows("ru", day).rows.map(\.key)
        #expect((keys.first == "russian-new-year") == there)
        #expect(keys.suffix(6) == ["russian-modern-series", "russian-movies", "russian-soviet", "russian-drama", "russian-animation", "russian-trending"])
    }

    @Test func myListIsKeptAsTheCurrentAppKeepsIt() throws {
        var list = MyList(#"["tmdb:tv:7",{"id":"tt1","type":"movie","name":"One","addedAt":10,"addonOrigin":{"id":"x"}},{"no":"id"},4]"#)
        #expect(list.titles.map(\.id) == ["tt1", "tmdb:tv:7"] && list.titles[1].type == "series")
        list.set(Meta(id: "tt2", type: "series", name: "Two", poster: "p"), true, now: 20)
        list.set(Meta(id: "tt1", type: "movie", name: "Again"), true, now: 30)
        #expect(list.titles.map(\.name) == ["Two", "One", ""])
        #expect(list.text.contains(#""addonOrigin":{"id":"x"}"#))
        list.set(Meta(id: "tmdb:tv:7", type: "series", name: ""), false)
        #expect(!list.has("tmdb:tv:7") && list.has("tt2"))
        #expect(MyList(list.text).titles == list.titles && MyList("broken").titles.isEmpty)
    }
}
