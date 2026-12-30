import Foundation
import Synchronization
import Testing
@testable import HarborKit

/// What each addon is asked and how the answers are checked, against the released app (scripts/native-source-question.mjs).
@Suite struct SourceQuestionTests {
    private let nothing = HTTPResponse(status: 200, body: Data(#"{"streams":[]}"#.utf8))

    @Test func asksWhatTheReleasedAppAsks() async throws {
        let file = try Golden.load("source-question")
        let addons = file["addons"]!.array!.map { Stremio.addonOf($0.object!)! }
        #expect(addons.count == 12)
        for (n, c) in file["cases"]!.array!.enumerated() {
            let e = c["ep"]?.object.map {
                StreamEpisode(season: $0.int("season")!, episode: $0.int("episode")!, imdbSeason: $0.int("imdbSeason"), imdbEpisode: $0.int("imdbEpisode"),
                              kitsuStreamId: $0.string("kitsuStreamId"), videoId: $0.string("videoId"))
            }
            let id = c["meta"]!.string!, origin = c["origin"]?.string.flatMap(Addon.origin)
            var m = Meta(id: id, type: c["type"]!.string!)
            m.origin = origin
            var f = AskedFacts(id: id, type: m.type, episode: e, imdb: c["imdb"]?.string, verified: c["verified"]!.bool!, entry: c["entry"]?.string,
                               defaultVideo: c["defaultVideo"]?.string, prefersImdb: c["prefer"]!.bool!, native: m.isAddonOwn)
            f.question.origin = origin
            #expect(f.question.ids == c["ids"]!.array!.map { $0.string! }, "#\(n) \(id)")
            let http = StubHTTP { [nothing] _ in nothing }
            let search = AddonClient(http: http).answers(addons, f.question, choices: StreamChoices())
            for await _ in search.answers {}
            #expect(Set(http.sent.map(\.url)).sorted() == c["asked"]!.array!.map { $0.string! }, "#\(n) \(id)")
            #expect(f.season == c["season"]?.int && f.episode == c["episode"]?.int, "#\(n) \(id) \(String(describing: f.season)) \(String(describing: f.episode))")
            #expect(f.isAnime == c["anime"]!.bool! && f.absolute == c["absolute"]?.double && f.aliases == c["aliases"]?.array?.compactMap(\.double), "#\(n) \(id)")
            #expect(f.native == c["disabled"]!.bool!, "#\(n) \(id)")
        }
    }

    @Test func findsTheEpisodeInAnEntry() throws {
        let file = try Golden.load("source-question"), maps = file["maps"]!.array!
        for c in file["numbers"]!.array! {
            let e = c["ep"]!.object!
            let pairs = AnimeCore.coordPairs(season: e.double("season"), episode: e.double("episode"), imdbSeason: e.double("imdbSeason"), imdbEpisode: e.double("imdbEpisode"))
            #expect(AnimeSourceNames.number(maps[c["map"]!.int!], pairs) == c["number"]?.int, "\(c)")
        }
    }

    @Test func anAddonThatFailsIsSaidSoAndSlowOnesGetLonger() async {
        let addons = ["ok", "bad", "gone"].map { Addon(base: "https://\($0).test", name: $0, resources: [.init(name: "stream", types: ["movie"], prefixes: ["tt"])], id: $0) }
        let http = StubHTTP { r in
            if r.url.contains("bad") { return HTTPResponse(status: 500, body: Data()) }
            if r.url.contains("gone") { throw Unreachable() }
            return HTTPResponse(status: 200, body: Data(#"{"streams":[{"url":"https://a.test/1"}]}"#.utf8))
        }
        let search = AddonClient(http: http).answers(addons, SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices())
        var said: [String: AddonAnswer] = [:]
        for await a in search.answers { said[a.id] = a }
        #expect(search.asked == ["ok", "bad", "gone"] && said["ok"]?.streams.count == 1 && said["bad"]?.failure == .refused && said["gone"]?.failure == .unreachable)
        func wait(_ name: String, _ setting: Double) -> Double { AddonRanking.wait(Addon(base: "https://x.test", name: name, resources: [], id: name).ranked, setting: setting) }
        #expect(wait("AIOStreams", 30) == 60 && wait("AIOStreams", 90) == 90 && wait("Torrentio", 8) == 22 && wait("Torrentio", 30) == 30 && wait("Other", 8) == 8)
    }

    @Test func readsSourcesThatComeWithTheDetails() {
        let json = try! JSON(parsing: #"{"id":"own:9","type":"movie","name":"Own","videos":[{"id":"own:9","title":"x","streams":[{"url":"https://a.test/1","name":"HD"}]}]}"#)
        var m = Meta(json: json)!
        m.origin = "o"
        let got = m.embedded(nil, nil, addon: Addon(base: "https://own.test", name: "Own TV", resources: [], id: "org.own"))
        #expect(m.isAddonOwn && got.count == 1 && got[0].url == "https://a.test/1" && got[0].addonId == "org.own" && got[0].addonName == "Own TV")
        m.origin = nil
        #expect(!m.isAddonOwn)
    }

    // MARK: Anime entries

    @Test func looksAnimeUpOnceAndThroughItsSeasons() async {
        let clock = TestClock(), store = MemoryStore()
        let http = StubHTTP { r in
            func ok(_ s: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(s.utf8)) }
            if r.url.contains("imdb_id=tt1") { return ok(#"{"mappings":{"kitsu_id":10,"anidb_id":100,"thetvdb_id":500,"imdb_id":"tt1"},"episodes":{"1":{"seasonNumber":1,"episodeNumber":1}}}"#) }
            if r.url.contains("kitsu_id=20") { return ok(#"{"mappings":{"kitsu_id":20},"episodes":{"1":{"seasonNumber":2,"episodeNumber":1},"2":{"seasonNumber":2,"episodeNumber":2}}}"#) }
            if r.url.contains("relations.yuna.moe") { return ok(#"{"kitsu":20,"anidb":200}"#) }
            if r.url.hasSuffix(".xml") { return ok(#"<anime anidbid="100" tvdbid="500" defaulttvdbseason="1" imdbid="tt1"><name>a</name></anime><anime anidbid="200" tvdbid="500" defaulttvdbseason="2" imdbid=""></anime>"#) }
            if r.url.contains("imdb_id=tt9") { throw Unreachable() }
            return HTTPResponse(status: 404, body: Data())
        }
        let entries = AnimeSourceNames(http: http, store: store, now: clock.read)
        func find(_ id: String, _ s: Int, _ e: Int) async -> String? { await entries.entry(id, imdb: nil, StreamEpisode(season: s, episode: e), title: "A", known: true) }
        #expect(await find("tt1", 1, 1) == "kitsu:10:1")
        #expect(await find("tt1", 2, 2) == "kitsu:20:2")
        let before = http.sent.count
        #expect(await find("tt1", 2, 2) == "kitsu:20:2")
        #expect(await AnimeSourceNames(http: http, store: store, now: clock.read).entry("tt1", imdb: nil, StreamEpisode(season: 2, episode: 2), title: "A", known: true) == "kitsu:20:2")
        #expect(http.sent.count == before)
        // A miss is believed for six hours, and one that nobody answered not at all.
        #expect(await find("tt5", 1, 1) == nil)
        let missed = http.sent.count
        #expect(await find("tt5", 1, 1) == nil && http.sent.count == missed)
        clock.advance(7 * 60 * 60 * 1000)
        #expect(await find("tt5", 1, 1) == nil && http.sent.count > missed)
        #expect(await find("tt9", 1, 1) == nil)
        let failed = http.sent.count
        #expect(await find("tt9", 1, 1) == nil && http.sent.count > failed)
        #expect(!AnimeSourceNames.eligible("tt1", StreamEpisode(season: 0, episode: 1)) && !AnimeSourceNames.eligible("own:1", StreamEpisode(season: 1, episode: 1)))
    }
}
