import Foundation
import Testing
@testable import HarborKit

/// Answers beside `//` come from the released app's own functions.
struct EpisodeExtrasTests {
    private static let clock = BrowseClock(now: { 1_766_577_600_000 }, zone: .gmt) // 2025-12-24, noon

    @Test func theNumbersUnderALongSeason() {
        // windowPages, with a gap as 0
        let theirs: [(Int, Int, [Int])] = [(0, 1, [1]), (0, 2, [1, 2]), (0, 8, [1, 2, 0, 8]), (1, 8, [1, 2, 3, 0, 8]), (3, 8, [1, 0, 3, 4, 5, 0, 8]), (4, 8, [1, 0, 4, 5, 6, 0, 8]), (7, 8, [1, 0, 7, 8]), (2, 4, [1, 2, 3, 4])]
        for (page, count, wanted) in theirs { #expect(EpisodePages.window(page, count).map { $0.map { $0 + 1 } ?? 0 } == wanted) }
        #expect(EpisodePages.count(50) == 1 && EpisodePages.count(51) == 2 && EpisodePages.count(0) == 1)
        #expect(EpisodePages.range(1, of: 73) == 50..<73 && EpisodePages.range(9, of: 73) == 50..<73 && EpisodePages.range(0, of: 3) == 0..<3)
        #expect(EpisodePages.page(at: 49) == 0 && EpisodePages.page(at: 50) == 1 && EpisodePages.page(at: nil) == 0)
    }

    @Test func fillersAreReadAsTheReleasedAppReadsThem() {
        #expect(AnimeFillers.read(#"<div class="filler"><span class="Label">Filler Episodes:</span><span class="Episodes"><a href="/a">33</a>, <a>50</a>,&nbsp;<a>64-66</a>, 0, x, 9-7</span></div>"#) == [33, 50, 64, 65, 66])
        #expect(AnimeFillers.read("<html/>").isEmpty)
        let theirs = ["attack-on-titan-2013", "attack-on-titan-tv", "attack-on-titan", "shingeki-no-kyojin-2013", "shingeki-no-kyojin-tv", "shingeki-no-kyojin", "rezero-starting-life-in-another-world-2013", "rezero-starting-life-in-another-world-tv",
                      "rezero-starting-life-in-another-world", "jojos-bizarre-adventure-2013", "jojos-bizarre-adventure-tv", "jojos-bizarre-adventure"]
        #expect(AnimeFillers.slugs(["Attack on Titan", "Shingeki no Kyojin", "Re:ZERO -Starting Life in Another World-", "進撃の巨人", "JoJo’s Bizarre Adventure!"], year: 2013) == theirs)
        #expect(AnimeFillers.slugs(["Bleach"], year: nil) == ["bleach-tv", "bleach"])
    }

    @Test func fillersAreKeptTwoWeeksAndNoAnswerADay() async {
        let clock = TestClock(), kept = MemoryStore(), page = #"<div class="filler"><span class="Label">Filler Episodes:</span><span class="Episodes">3-4</span></div>"#
        let http = StubHTTP { r in r.url.hasSuffix("/bleach") ? HTTPResponse(200, page) : HTTPResponse(404, "") }
        let f = AnimeFillers(http: http, kept: kept, clock: clock.read)
        #expect(await f.of(["Bleach"], year: nil) == [3, 4] && http.sent.count == 2)
        clock.advance(13 * 86_400_000)
        #expect(await f.of(["Bleach"], year: nil) == [3, 4] && http.sent.count == 2)
        clock.advance(2 * 86_400_000)
        _ = await f.of(["Bleach"], year: nil)
        #expect(http.sent.count == 4)
        #expect(await f.of(["Nobody"], year: nil).isEmpty && http.sent.count == 6)
        clock.advance(25 * 3_600_000)
        _ = await f.of(["Nobody"], year: nil)
        #expect(http.sent.count == 8)
        #expect(await f.of([], year: 2013).isEmpty && http.sent.count == 8)
    }

    @Test func aSeasonIsNewForAWhile() {
        func v(_ s: Int, _ e: Int, _ day: String) -> Video { var v = Video(id: "\(s):\(e)", season: s, episode: e); v.released = "\(day)T00:00:00.000Z"; return v }
        // The third began ten days ago; the second's last came five days ago, but isn't the show's latest.
        let all = [v(1, 1, "2020-01-01"), v(2, 1, "2024-01-01"), v(3, 1, "2025-12-14"), v(3, 2, "2025-12-21"), v(3, 3, "2025-12-28"), v(0, 1, "2025-12-23")]
        #expect(SeasonDays.isNew(3, in: all, Self.clock) && !SeasonDays.isNew(2, in: all, Self.clock) && !SeasonDays.isNew(1, in: all, Self.clock))
        // Long since begun, with an episode this week.
        #expect(SeasonDays.isNew(1, in: [v(1, 1, "2020-01-01"), v(1, 900, "2025-12-20")], Self.clock))
        #expect(!SeasonDays.isNew(1, in: [v(1, 1, "2026-02-01")], Self.clock) && !SeasonDays.isNew(1, in: [], Self.clock))
        #expect(SeasonDays.isRunning(until: "2025-12-01", Self.clock) && SeasonDays.isRunning(until: "2026-03-01", Self.clock) && !SeasonDays.isRunning(until: "2025-11-30", Self.clock) && !SeasonDays.isRunning(until: nil, Self.clock))
    }

    @Test func aStoryIsTakenInTheLanguageThenInEnglish() {
        let de = SeasonStory("Auf Deutsch", "de"), en = SeasonStory(" In English ", "en"), ja = SeasonStory("日本語", "ja"), bare = SeasonStory("No word on it")
        // selectSeasonSynopsis: a language nobody asked for is left out, one without a label comes last.
        #expect(SeasonStory.best([ja, bare, en, de], in: "de") == de && SeasonStory.best([ja, bare, en], in: "de") == en && SeasonStory.best([ja, bare], in: "de") == bare && SeasonStory.best([ja, nil], in: "de") == nil)
        #expect(SeasonStory("  ") == nil && SeasonStory(nil) == nil && en?.text == "In English")
    }

    @Test func aSeasonsPosterAndWidePicture() async {
        func art(_ image: String, _ more: String) -> String { #"{"image":"https://a.test/\#(image)","seasonId":11,\#(more)}"# }
        let list = [art("eng.jpg", #""type":7,"language":"eng","score":9"#), art("deu.jpg", #""type":7,"language":"deu","score":1"#), art("bare.jpg", #""type":7,"language":null,"includesText":false,"score":3"#),
                    art("wide.jpg", #""type":7,"language":"deu","score":99,"width":1920,"height":1080"#), art("banner.jpg", #""type":6,"score":99,"width":1000,"height":185"#)].joined(separator: ",")
        let http = StubHTTP { r in
            if r.url.contains("/search/remoteid/") { return HTTPResponse(200, #"{"data":[{"series":{"id":7}}]}"#) }
            if r.url.contains("/series/7/extended") {
                return HTTPResponse(200, #"{"data":{"seasons":[{"id":11,"number":1,"image":"https://a.test/own.jpg","type":{"type":"official"}},{"id":12,"number":2,"image":"https://a.test/two.jpg","type":{"type":"official"}},{"id":13,"number":1,"type":{"type":"dvd"}}],"artworks":[\#(list)]}}"#)
            }
            return HTTPResponse(404, "{}")
        }
        func looks(_ l: String) async -> [Int: SeasonLook] { await Tvdb(http: http, key: "", service: "https://harbor.test", kept: MemoryStore(), pause: {}).looks("tt0000001", .aired, language: l) }
        let de = await looks("deu"), fr = await looks("fra")
        #expect(de[1] == SeasonLook(poster: "https://a.test/deu.jpg", backdrop: "https://a.test/wide.jpg") && de[2]?.poster == "https://a.test/two.jpg" && de.count == 2)
        #expect(fr[1]?.poster == "https://a.test/eng.jpg")
    }

    @Test func theServicesStoryIsOnlyTakenInALanguageItHas() async {
        let http = StubHTTP { r in
            if r.url.contains("/search/remoteid/") { return HTTPResponse(200, #"{"data":[{"series":{"id":7}}]}"#) }
            let words = r.url.contains("overviewLang=eng") ? "In English" : "日本語で"
            return HTTPResponse(200, #"{"data":{"seasons":[{"id":11,"number":1,"overview":"\#(words)","overviewTranslations":["eng,jpn"],"type":{"type":"official"}}]}}"#)
        }
        let t = Tvdb(http: http, key: "", service: "https://harbor.test", kept: MemoryStore(), pause: {})
        #expect(await t.story("tt0000001", .aired, season: 1, language: "de") == SeasonStory("In English", "en"))
        #expect(await t.story("tt0000001", .aired, season: 1, language: "ja")?.text == "日本語で")
        #expect(await t.story("tt0000001", .aired, season: 2, language: "en") == nil)
    }

    @Test func announcedSeasonsComeSoonestFirst() {
        func e(_ id: String, _ start: String?, _ format: String? = "TV", up: Bool = true, current: Bool = false) -> FranchiseEntry {
            var f = FranchiseEntry(meta: Meta(id: id, type: "series", name: id), start: start, format: format, isCurrent: current)
            f.isUpcoming = up
            return f
        }
        #expect(FranchiseEntry.ahead([e("none", nil), e("later", "2028"), e("sooner", "2027-04-01"), e("film", "2026", "MOVIE"), e("out", "2020", up: false), e("own", "2026", current: true)]).map(\.meta.id) == ["sooner", "later", "none"])
    }
}
