import Foundation
import Testing
@testable import HarborKit

/// Who is asked for skip times under which number, and what is kept of the answers (skip-intro/index.ts, aniskip.ts, cooldown.ts).
@Suite struct SkipServicesTests {
    private static func ok(_ s: String) -> HTTPResponse { HTTPResponse(200, s) }
    private static let mal = #"{"data":[{"attributes":{"externalSite":"myanimelist/anime","externalId":"77"}}]}"#
    private static func times(_ length: Int) -> String { #"{"found":true,"results":[{"interval":{"startTime":10,"endTime":100},"skipType":"op","episodeLength":\#(length)}]}"# }
    private let intro = SkipSegment(.intro, 10_000, 100_000)

    private func se(_ s: Int, _ e: Int) -> SeasonEpisode { SeasonEpisode(season: s, episode: e) }

    @Test func anEpisodeIsAskedForWhereImdbHasIt() {
        let shown = SkipPlace(titleId: "tt1", numbers: se(2, 5), aired: nil, imdb: nil)!
        #expect(SkipTimes.theIntroDbURL(shown) == "https://api.theintrodb.org/v4/media?imdb_id=tt1&season=2&episode=5")
        let elsewhere = SkipPlace(titleId: "tt1", numbers: se(1, 30), aired: se(2, 5), imdb: nil)
        #expect(elsewhere == shown)
        // An anime listing's own count says nothing of the season.
        #expect(SkipPlace(titleId: "kitsu:9", numbers: se(1, 5), aired: nil, imdb: "tt1") == nil)
        #expect(SkipPlace(titleId: "kitsu:9", numbers: se(1, 5), aired: se(2, 5), imdb: "tt1") == shown)
        #expect(SkipPlace(titleId: "kitsu:9", numbers: nil, aired: nil, imdb: "tt1") == SkipPlace(titleId: "tt1", numbers: nil, aired: nil, imdb: nil))
        #expect(SkipPlace(titleId: "kitsu:9", numbers: se(1, 5), aired: se(2, 5), imdb: nil) == nil && SkipPlace(titleId: "own:1", numbers: nil, aired: nil, imdb: nil) == nil)
        let tmdb = SkipPlace(titleId: "tmdb:tv:1399", numbers: se(1, 2), aired: nil, imdb: "tt0944947")!
        #expect(tmdb.imdb == "tt0944947" && SkipTimes.theIntroDbURL(tmdb) == "https://api.theintrodb.org/v4/media?tmdb_id=1399&season=1&episode=2")
        #expect(SkipEntry("kitsu:1:3") == SkipEntry(kitsu: 1, episode: 3) && SkipEntry("kitsu:1") == nil && SkipEntry(nil) == nil && SkipEntry("mal:1:3") == nil)
    }

    @Test func whatCameWhileTheSourceOpenedIsUsed() async throws {
        let http = StubHTTP { r in
            if r.url.contains("/mappings") { return Self.ok(Self.mal) }
            if r.url.contains("aniskip") { return Self.ok(Self.times(1440)) }
            if r.url.contains("theintrodb") { return Self.ok(#"{"credits":[{"start_ms":1300000,"end_ms":null}]}"#) }
            return HTTPResponse(404, "")
        }
        let services = SkipServices(http: http)
        let place = Task { SkipPlace(titleId: "tt1", numbers: SeasonEpisode(season: 1, episode: 3), aired: nil, imdb: nil) }, entry = Task { SkipEntry("kitsu:5:3") }
        _ = await services.aniSkip(await entry.value!, durationMs: 0)
        _ = await services.theIntroDb(await place.value!, durationMs: 0, key: "k")
        _ = await services.introDbApp(await place.value!)
        #expect(http.sent.first { $0.url.contains("theintrodb") }?.headers["Authorization"] == "Bearer k")
        let before = http.sent.count
        let asks = services.asks(place: place, entry: entry, durationMs: 1_442_000, introDbKey: "k")
        #expect(try await asks[.aniSkip]!().segments == [intro])
        // Open-ended credits run to the end, now that it is known.
        #expect(try await asks[.theIntroDb]!().segments == [SkipSegment(.outro, 1_300_000, 1_442_000)])
        #expect(try await asks[.introDbApp]!() == SourceAnswer())
        #expect(http.sent.count == before)
        _ = try await asks[.skipDb]!()
        #expect(http.sent.last?.url == "https://api.skipdb.tv/api/segments?imdb_id=tt1&season=1&episode=3&duration=1442")
        // Times sent in for another length: asked again, with this file's, however near.
        #expect(await services.aniSkip(SkipEntry(kitsu: 5, episode: 3), durationMs: 1_446_000).elsewhere == [])
        #expect(http.sent.last?.url.hasSuffix("episodeLength=1446") == true)
        #expect(await services.aniSkip(SkipEntry(kitsu: 5, episode: 3), durationMs: 1_500_000).elsewhere == [intro])
        #expect(http.sent.last?.url.hasSuffix("episodeLength=1500") == true)
    }

    @Test func aRefusalIsLetBeForAWhile() async {
        let clock = TestClock()
        let http = StubHTTP { r in
            if r.url.contains("tt3") { throw Unreachable() }
            return HTTPResponse(status: 429, body: Data(), retryAfter: r.url.contains("tt2") ? 5 : nil)
        }
        let services = SkipServices(http: http, now: clock.read)
        func ask(_ id: String) async -> Bool {
            let before = http.sent.count
            #expect(await services.introDbApp(SkipPlace(titleId: id, numbers: SeasonEpisode(season: 1, episode: 1), aired: nil, imdb: nil)!).failed)
            return http.sent.count > before
        }
        #expect(await ask("tt1"))
        #expect(await !ask("tt1"))
        #expect(await ask("tt2"))
        clock.advance(5_000)
        #expect(await ask("tt2"))
        #expect(await !ask("tt1"))
        clock.advance(55_000)
        #expect(await ask("tt1"))
        // Not reached at all: the next ask tries again.
        #expect(await ask("tt3"))
        #expect(await ask("tt3"))
    }

    @Test func findsAnEntrysEpisodeOnImdb() async {
        let http = StubHTTP { r in
            r.url.contains("kitsu_id=20") ? Self.ok(#"{"mappings":{"imdb_id":"tt1"},"episodes":{"2":{"seasonNumber":2,"episodeNumber":14},"3":{}}}"#) : HTTPResponse(404, "")
        }
        let entries = AnimeSourceNames(http: http, store: MemoryStore())
        let two = await entries.imdb(kitsu: 20, episode: 2), film = await entries.imdb(kitsu: 20, episode: nil)
        #expect(two?.id == "tt1" && two?.at == SeasonEpisode(season: 2, episode: 14) && film?.id == "tt1" && film?.at == nil)
        let unnumbered = await entries.imdb(kitsu: 20, episode: 3), unknown = await entries.imdb(kitsu: 21, episode: 1)
        #expect(unnumbered == nil && unknown == nil)
    }

    /// The better one hangs: the weaker one's times wait their while, and no longer.
    @Test func aHangingServiceHoldsTheOthersBackForSoLong() async {
        let intro = intro
        var seen: [[SkipSegment]] = []
        let start = ContinuousClock.now
        for await m in lookUp(key: "k", cache: SkipCache(), durationMs: 1_440_000, patience: .milliseconds(300), asks: {
            [.aniSkip: { try await Task.sleep(for: .seconds(60)); return SourceAnswer() }, .introDbApp: { SourceAnswer([intro]) }]
        }) {
            seen.append(m)
            if !m.isEmpty { break }
        }
        let took = start.duration(to: .now)
        #expect(seen.last == [intro] && took >= .milliseconds(300) && took < .seconds(20))
    }

    @Test func theButtonsTimeWaitsUnderThePointer() {
        let t = Date(timeIntervalSince1970: 0)
        #expect(HideClock(seconds: 0, now: t) == nil)
        var c = HideClock(seconds: 10, now: t)!
        #expect(c.filled(t + 4) == 0.4 && c.left(t + 4) == 6 && !c.over(t + 9) && c.over(t + 10))
        c.hold(true, now: t + 4)
        c.hold(true, now: t + 6)
        #expect(c.held && c.filled(t + 60) == 0.4 && !c.over(t + 60))
        c.hold(false, now: t + 60)
        #expect(c.left(t + 61) == 5 && c.over(t + 66))
    }
}
