import Foundation
import Testing

@testable import HarborKit

/// What a key of the profile's own, or none, changes about a title's words and pictures.
@Suite struct KeyedSourcesTests {
    private let answer = #"""
    {"hdtvlogo":[{"url":"http://a/de.png","lang":"de","likes":"9"},{"url":"http://a/en.png","lang":"en","likes":"1"}],
     "showbackground":[{"url":"http://a/none.jpg","lang":"00","likes":"3"},{"url":"http://a/best.jpg","lang":"en","likes":"2"}],
     "seasonposter":[{"url":"http://a/s1.jpg","lang":"en","likes":"5","season":"1"},{"url":"http://a/s1b.jpg","lang":"en","likes":"1","season":"1"},{"url":"http://a/all.jpg","lang":"en","season":"all"}]}
    """#

    @Test func fanartPrefersEnglishThenWhatIsLiked() throws {
        let p = FanartPictures(try #require(try JSON.parse(answer).object), movie: false)
        #expect(p.logo == "https://a/en.png")
        #expect(p.backdrops == ["https://a/best.jpg", "https://a/none.jpg"])
        #expect(p.seasonPosters == [1: "https://a/s1.jpg"])
        #expect(p.poster == nil)
    }

    @Test func fanartNeedsAKeyAndKeepsItsAnswers() async {
        #expect(Fanart(http: StubHTTP { _ in HTTPResponse(404, "") }, key: "  ") == nil)
        let asked = Counter(), time = Counter()
        let http = StubHTTP { r in
            asked.add()
            return r.url.contains("/movies/7") ? HTTPResponse(404, "") : r.url.contains("/tv/5?api_key=k") ? HTTPResponse(200, #"{"tvposter":[{"url":"http://a/p.jpg"}]}"#) : HTTPResponse(500, "")
        }
        let f = Fanart(http: http, key: "k", clock: { time.value * 3_600_000 })!
        #expect(await f.pictures(movie: true, id: "7")?.isEmpty == true)
        #expect(await f.pictures(movie: true, id: "7")?.isEmpty == true)
        #expect(asked.value == 1)
        #expect(await f.pictures(movie: false, id: "5")?.poster == "https://a/p.jpg")
        // A service that is down is no answer, so it is asked again.
        #expect(await f.pictures(movie: false, id: "6") == nil)
        #expect(await f.pictures(movie: false, id: "6") == nil)
        #expect(asked.value == 4)
        for _ in 0..<6 { time.add() }
        _ = await f.pictures(movie: true, id: "7")
        #expect(asked.value == 5)
    }

    @Test func fanartStandsBeforeTmdbForPicturesOnly() {
        let s = MetaSources([:], addons: [], tmdb: true, fanart: true)
        #expect(s.chain(.logo).map(\.id) == ["fanart", "tmdb"])
        #expect(s.chain(.backdrop).map(\.id) == ["fanart", "tmdb"])
        #expect(s.chain(.title).map(\.id) == ["tmdb"])
        #expect(!s.isPlaced(.logo))
        let placed: JSON.Object = ["metadataSources": MetaSources.placing([:], .logo, ["tmdb", "fanart"])]
        #expect(MetaSources(placed, addons: [], tmdb: true, fanart: true).chain(.logo).map(\.id) == ["tmdb", "fanart"])
        #expect(MetaSources(placed, addons: [], tmdb: true, fanart: true).isPlaced(.logo))
        let back: JSON.Object = ["metadataSources": MetaSources.placing(placed, .logo, nil)]
        #expect(!MetaSources(back, addons: [], tmdb: true).isPlaced(.logo))
    }

    @Test func cinemetaIsAskedFirstOrAfterTheAddons() {
        let mine = Addon(base: "https://x.example", name: "X", resources: [.init(name: "meta", types: ["movie"], prefixes: ["tt"])], id: "x")
        #expect(Stremio.metaBases([mine], type: "movie", id: "tt1", cinemeta: true) == [Stremio.cinemeta, "https://x.example"])
        #expect(Stremio.metaBases([mine], type: "movie", id: "tt1", cinemeta: false) == ["https://x.example", Stremio.cinemeta])
        #expect(Stremio.metaBases([mine], type: "movie", id: "tt1", strict: true, cinemeta: true) == ["https://x.example"])
        // Off with nothing else to ask, it still answers.
        #expect(Stremio.metaBases([], type: "movie", id: "tt1", cinemeta: false) == [Stremio.cinemeta])
    }

    @Test func theFreeSourceSaysWhoWasInIt() throws {
        let title = try #require(try JSON.parse(#"{"type":"tvSeries","primaryTitle":"A","plot":"P","rating":{"aggregateRating":8.1},"directors":[{"id":"nm0000001","displayName":"D"}],"writers":[{"id":"nm2","displayName":"W"},{"id":"nm3","displayName":"V"}]}"#).object)
        let credits = try JSON.parse(#"{"credits":[{"category":"actor","name":{"id":"nm9","displayName":"Q","primaryImage":{"url":"https://p"}},"characters":["C"]},{"category":"producer","name":{"id":"nm8","displayName":"No"}},{"category":"actress","name":{"id":"nm9","displayName":"Q"}}]}"#).object
        let x = ImdbFree.read(title, credits: credits)
        #expect(x.cast.map(\.name) == ["Q"])
        #expect(x.cast.first?.character == "C")
        #expect(x.cast.first?.id == -9)
        #expect(x.rating == "8.1")
        #expect(x.facts?.kind == "tv")
        #expect(x.facts?.credits.map(\.label) == ["Director", "Writers"])
        #expect(x.overview == "P")
    }

    @Test func aCardSaysAsManyScoresAsItMay() {
        let found = [CardScore(.simkl, 80), CardScore(.imdb, 7.84), CardScore(.rt, 91)]
        var r = CardRules(["cardBadgeLimit": .number("2"), "badgePlacement": .string("top"), "hidePosterTitles": .bool(true)])
        #expect(r.scoresOnTop && r.bare && r.most == 2)
        r.scores = [.imdb, .rt, .simkl]
        #expect(CardScore.several(found, rules: r, anime: false).map(\.number) == ["7.8", "91%"])
        #expect(CardRules(["cardBadgeLimit": .number("99")]).most == 10)
        #expect(CardRules(["cardBadgeLimit": .number("0")]).most == 1)
        #expect(CardScore.shrink(3) == 1 && CardScore.shrink(4) == 0.88 && CardScore.shrink(9) == 0.7)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}
