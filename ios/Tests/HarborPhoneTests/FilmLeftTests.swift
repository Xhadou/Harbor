import Foundation
@testable import HarborKit
@testable import HarborPlayer
import Testing
@testable import HarborPhone

/// The whole player, as a page has it, left and come back to. Its films are sound alone, from files that stand for links.
@MainActor
@Suite(.serialized)
final class FilmLeftTests {
    /// The player only borrows it.
    private let app = AppModel()

    private static func source(_ file: String) -> ParsedStream {
        var s = AddonStream(addonId: "test", addonName: "Test")
        s.url = file; s.title = "Film 1080p"
        return StreamParser.parse(s)
    }

    private func request(_ file: String, _ videoId: String = "tt1", at sec: Int = 20, others: [ScoredStream]? = nil) -> PlaybackRequest {
        PlaybackRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: videoId, source: Self.source(file), startMs: sec * 1000, others: others)
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<1200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(done())
    }

    private func running(_ r: PlaybackRequest) async throws -> PlayerModel {
        let m = PlayerModel(request: r, app: app)
        m.start()
        try await until { m.state.started && !m.state.paused && m.state.position >= 20 }
        // A gap is one between two ticks of the player.
        try await Task.sleep(for: .milliseconds(600))
        return m
    }

    /// iOS stops the app for so long.
    private func gap(_ seconds: Double, _ m: PlayerModel) { m.now = { PlayerModel.clock + seconds } }

    @Test func aMinuteAwayLoadsNothingAgain() async throws {
        let m = try await running(request(try AwayAndBackTests.file(seconds: 300))), files = m.state.files
        m.player.hear(.leaves); m.player.hear(.gone)
        try await until { m.state.paused }
        let at = m.state.position
        gap(60, m)
        m.player.hear(.returns); m.player.hear(.front)
        try await Task.sleep(for: .seconds(1.5))
        #expect(m.state.files == files)
        #expect(!m.state.paused && abs(m.state.position - at) < 3)
        m.close()
    }

    /// The server dropped it meanwhile: the file's end comes long before the film's.
    @Test func aFilmThatBreaksOffAfterwardsIsLoadedOnceWhereItWas() async throws {
        let m = try await running(request(try AwayAndBackTests.file(seconds: 300, only: 24))), files = m.state.files
        m.player.hear(.leaves); m.player.hear(.gone)
        gap(60, m)
        try await until { m.state.paused }
        m.player.hear(.returns); m.player.hear(.front)
        try await until { m.state.files > files }
        #expect(m.state.files == files + 1)
        try await until { !m.state.paused }
        m.close()
    }

    @Test func soundAloneIsNotJudgedByItsPicture() async throws {
        let file = try AwayAndBackTests.file(seconds: 300)
        let other = ScoredStream(parsed: Self.source(try AwayAndBackTests.file(seconds: 300)), score: 1, reasons: [], tier: .p1080)
        let m = try await running(request(file, others: [other]))
        m.player.hear(.leaves); m.player.hear(.gone)
        m.run()
        // The next episode, with the phone still in the pocket.
        m.load(request(file, "tt1:1:2", others: [other]))
        try await until { m.current && m.state.started && !m.state.paused }
        for by in [7.0, 14, 21] { gap(by, m); try await Task.sleep(for: .milliseconds(600)) }
        #expect(m.gaveWay == 0)
        #expect(m.request.others.count == 1)
        // Seen again it is judged, from then on.
        m.player.hear(.returns); m.player.hear(.front)
        try await Task.sleep(for: .milliseconds(600))
        #expect(m.gaveWay == 0)
        gap(28, m)
        try await until { m.gaveWay == 1 }
        m.close()
    }

    /// Reloaded, and its source is gone just then.
    @Test func tryingAgainAfterAFailedReloadGoesOnWhereItWas() async throws {
        let file = try AwayAndBackTests.file(seconds: 300), away = file + ".away"
        let m = try await running(request(file))
        m.player.seek(to: 100)
        try await until { m.state.position >= 100 && !m.state.seeking }
        try FileManager.default.moveItem(atPath: file, toPath: away)
        m.reload()
        try await until { m.failure != nil }
        try FileManager.default.moveItem(atPath: away, toPath: file)
        m.retry()
        try await until { m.failure == nil && m.state.started && m.state.position > 0 }
        #expect(m.state.position >= 99)
        m.close()
    }

    /// Asked for with its button; leaving the app opens it another time, by itself.
    @Test func aWindowThatFailedIsNoLongerAskedFor() async throws {
        let m = try await running(request(try AwayAndBackTests.file(seconds: 300)))
        m.pip.enter()
        m.player.windowChanged?(false)
        m.player.windowChanged?(true)
        #expect(!app.playingAside)
        m.close()
    }

    /// Hidden for the window, and wanted there before it closed.
    @Test func subtitlesComeBackWithThePage() async throws {
        app.settings = ["subShowInPip": false]
        let m = try await running(request(try AwayAndBackTests.file(seconds: 300)))
        m.player.windowChanged?(true)
        #expect(await m.player.property("sub-visibility") == "no")
        app.settings = ["subShowInPip": true]
        m.player.windowChanged?(false)
        #expect(await m.player.property("sub-visibility") == "yes")
        m.close()
    }

    @Test func aClosedFilmHoldsTheNextOneBack() async throws {
        let m = try await running(request(try AwayAndBackTests.file(seconds: 300))), next = NSObject()
        m.close()
        #expect(!FilmSound.shared.isFree(for: ObjectIdentifier(next)))
        try await until { FilmSound.shared.isFree(for: ObjectIdentifier(next)) }
    }

    // MARK: The next one, with nobody looking

    /// A show whose addon has every episode as a file of its own.
    private func show() async throws -> (web: Loopback, request: PlaybackRequest) {
        let film = try Data(contentsOf: URL(filePath: AwayAndBackTests.file(seconds: 300))), port = Locked("")
        let web = try await Loopback { q in
            if let n = q.path.removingPercentEncoding?.firstMatch(of: /\/stream\/.*:(\d+)\.json/)?.1 {
                return .text(#"{"streams":[{"name":"Show 1080p","title":"Show S01E0\#(n) 1080p WEB-DL","url":"\#(port.withLock { $0 })/film.aiff"}]}"#, type: "application/json")
            }
            return q.path.contains("film.aiff") ? .video(film, q) : .text("{}", status: 404)
        }
        port.withLock { $0 = web.origin }
        app.addons = [Addon(base: web.origin, name: "One", resources: [.init(name: "stream", types: nil, prefixes: nil)], id: "one")]
        app.settings = ["autoPlayNextEpisode": true, "stillWatching": false]
        var meta = Meta(id: "tt1", type: "series", name: "Show")
        meta.videos = (1...3).map { Video(id: "tt1:1:\($0)", season: 1, episode: $0) }
        return (web, PlaybackRequest(title: TitleRef(id: "tt1", type: "series", name: "Show"), meta: meta, videoId: "tt1:1:1", source: Self.source(web.origin + "/film.aiff"), startMs: 20_000))
    }

    private func asked(_ web: Loopback, _ episode: Int) -> Int { web.requests.filter { $0.path.contains("/stream/") && $0.path.removingPercentEncoding?.contains("tt1:1:\(episode)") == true }.count }

    @Test func theNextOneIsThereBeforeThisOneEndsAndBeginsOnce() async throws {
        let (web, r) = try await show(), m = try await running(r)
        m.unseen = { true }
        try await Task.sleep(for: .milliseconds(600))
        #expect(m.ahead == nil && !m.isBetween)
        m.player.seek(to: 200)
        try await until { m.ahead != nil }
        #expect(m.ahead?.id == "tt1:1:2")
        try await until { asked(web, 2) == 1 }
        try await Task.sleep(for: .milliseconds(600))
        m.player.seek(to: 299)
        try await until { m.starting != nil || m.request.videoId == "tt1:1:2" }
        #expect(m.isBetween)
        try await until { m.request.videoId == "tt1:1:2" && !m.awaitingFrame && !m.state.paused }
        #expect(asked(web, 2) == 1 && m.ahead == nil && !m.isBetween)
        m.close()
    }

    @Test func nobodyLooksAheadWhereTheEndIsNotTheNextOnes() async throws {
        let (web, r) = try await show(), m = try await running(r)
        // Seen, it is asked for at the end, as ever.
        m.unseen = { false }
        m.lookAhead(250_000, 300_000)
        #expect(m.ahead == nil)
        m.unseen = { true }
        m.lookAhead(179_000, 300_000)
        #expect(m.ahead == nil)
        for no: JSON.Object in [["autoPlayNextEpisode": false], ["stillWatching": true, "stillWatchingAfter": 1]] {
            app.settings = no
            m.lookAhead(250_000, 300_000)
            #expect(m.ahead == nil)
        }
        app.settings = ["autoPlayNextEpisode": true, "stillWatching": false]
        m.lookAhead(250_000, 300_000)
        #expect(m.ahead?.id == "tt1:1:2")
        // Another one was picked meanwhile.
        let work = try #require(m.ahead?.work)
        m.load(request(try AwayAndBackTests.file(seconds: 300)))
        #expect(m.ahead == nil && work.isCancelled)
        m.close()
        withExtendedLifetime(web) {}
    }

    @Test func nothingFoundAheadIsLookedForOnceMore() async throws {
        let (web, r) = try await show()
        let had = app.addons
        app.addons = []
        let m = try await running(r)
        m.unseen = { true }
        m.lookAhead(250_000, 300_000)
        #expect(await m.ahead?.work.value == nil && m.ahead != nil)
        app.addons = had
        m.playNext()
        try await until { m.request.videoId == "tt1:1:2" && !m.awaitingFrame }
        #expect(asked(web, 2) == 1)
        m.close()
    }

    /// No next one to be had: the app isn't held any longer.
    @Test func withoutASourceNothingIsHeld() async throws {
        let (web, r) = try await show()
        app.addons = []
        let m = try await running(r)
        m.playNext()
        #expect(m.isBetween)
        try await until { !m.isBetween }
        #expect(m.request.videoId == "tt1:1:1")
        m.close()
        withExtendedLifetime(web) {}
    }
}
