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
        for _ in 0..<240 where !done() { try await Task.sleep(for: .milliseconds(25)) }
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
        #expect(!m.state.paused)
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
}
