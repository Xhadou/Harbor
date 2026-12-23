import Foundation
import Testing
@testable import HarborKit

struct TitleBackgroundTests {
    private let golden: JSON
    init() throws { golden = try fixture("title-background") }

    @Test func episodesArePickedAsTheCurrentAppPicksThem() {
        for r in golden["risky"]!.array! { #expect(PodcastRank.isRisky(r["title"]!.string!) == r["risky"]!.bool!, "\(r["title"]!.string!)") }
        for s in golden["searches"]!.array! {
            let got = PodcastRank.kept(s["raw"]!.array!.compactMap(\.object), titles: s["titles"]!.array!.compactMap(\.string), year: s["year"]?.looseInt, directors: s["directors"]!.array!.compactMap(\.string))
            #expect(got.map(\.id) == s["kept"]!.array!.compactMap(\.string))
        }
    }

    @Test func pagesAreReadAsTheCurrentAppReadsThem() {
        for s in golden["slugs"]!.array! { #expect(ProductionPage.slugs(s["title"]!.string!, s["original"]?.string, s["year"]!.looseInt!) == s["slugs"]!.array!.compactMap(\.string)) }
        for p in golden["pages"]!.array! {
            let e = p["expect"]!, year = Int(e["year"]!.string!)!
            let got = ProductionPage(p["html"]!.string!)?.facts("https://s/x", imdb: e["imdbId"]?.string, titles: e["titles"]!.array!.compactMap(\.string), year: year)
            func list(_ k: String) -> [String] { p["facts"]?[k]?.array?.compactMap(\.string) ?? [] }
            guard let want = p["facts"], want.object != nil else { #expect(got == nil || got!.isEmpty); continue }
            #expect(got?.acquisition == want["acquisition"]?.string && got?.cameras == list("cameras") && got?.lenses == list("lenses") && got?.stock == list("filmStock"))
            #expect(got?.width == want["negativeWidth"]?.string && got?.aperture == want["aperture"]?.string && got?.ratio == want["aspectRatio"]?.string && got?.finish == want["finish"]?.string)
        }
    }

    private static func rows(_ all: [[String: String]]) -> String {
        "{\"results\":{\"bindings\":[" + all.map { r in "{" + r.sorted { $0.key < $1.key }.map { "\"\($0.key)\":{\"value\":\"\($0.value)\"}" }.joined(separator: ",") + "}" }.joined(separator: ",") + "]}}"
    }

    @Test func theWorkWithTheMostOtherVersionsIsKeptForAMonth() async throws {
        let http = StubHTTP { r in
            HTTPResponse(200, r.url.contains("srcLabel")
                ? Self.rows([["src": "w/Q1", "srcLabel": "Do Androids Dream", "authors": "Philip K. Dick & Q77", "pub": "1968"], ["src": "w/Q2", "srcLabel": "The Other", "authors": "A", "olId": "x", "gutId": "1"], ["src": "w/Q3", "srcLabel": "http://x"]])
                : Self.rows([["src": "w/Q1", "tmdb": "78", "otherLabel": "Late", "kind": "movie", "year": "2017"], ["src": "w/Q1", "tmdb": "78", "otherLabel": "Late", "kind": "movie", "year": "2017"], ["src": "w/Q1", "tmdb": "9", "otherLabel": "Early", "kind": "tv", "year": "1990"], ["src": "w/Q1", "tmdb": "5", "otherLabel": "http://y"]]))
        }
        let clock = TestClock(), b = TitleBackgrounds(http: http, kept: MemoryStore(), version: "1", clock: clock.read)
        let a = try #require(await b.adaptation(of: "tt1"))
        #expect(a.title == "Do Androids Dream" && a.authors == ["Philip K. Dick"] && a.year == 1968)
        #expect(a.versions.map(\.id) == ["tmdb:tv:9", "tmdb:movie:78"])
        #expect(await b.adaptation(of: "tt1") == a && http.sent.count == 2)
        clock.advance(31 * 24 * 3_600_000)
        _ = await b.adaptation(of: "tt1")
        #expect(http.sent.count == 4)
        #expect(await b.adaptation(of: "tt1\" } #") == nil && http.sent.count == 4)
    }

    @Test func aFailureIsAskedAgain() async {
        let http = StubHTTP { _ in throw Unreachable() }
        let b = TitleBackgrounds(http: http, kept: MemoryStore(), version: "1")
        #expect(await b.adaptation(of: "tt1") == nil)
        #expect(await b.production(title: "Her", original: nil, year: 2013, imdb: "tt2") == nil)
        #expect(await b.talks(title: "Her", original: nil, year: 2013, directors: []).isEmpty)
        let first = http.sent.count
        _ = await b.adaptation(of: "tt1"); _ = await b.production(title: "Her", original: nil, year: 2013, imdb: "tt2"); _ = await b.talks(title: "Her", original: nil, year: 2013, directors: [])
        #expect(http.sent.count == first * 2)
    }

    @Test func theLinesStandWhereTheReleasedAppHasThem() {
        let facts = TitleFacts(["status": "Released", "budget": 5_000_000, "vote_average": 7.5, "vote_count": 3, "genres": [["id": 1, "name": "Drama"]]], kind: "movie", region: "US")
        var b = TitleBackground()
        b.adaptation = Adaptation(title: "A", authors: ["B"], year: nil, versions: [])
        b.production = ProductionFacts(acquisition: "Celluloid", cameras: ["C"], width: "65mm", page: "p")
        b.talks = [PodcastTalk(id: "1", title: "t", show: "s", minutes: 40)]
        #expect(facts.lines(with: b).map(\.label) == ["Status", "Based on", "Genres", "Budget", "Shot on", "Camera", "Discussed on", "Rating"])
        #expect(facts.lines(with: b)[4].value == .made(["Film", "65mm"], page: "p") && facts.lines(with: nil) == facts.lines)
    }
}
