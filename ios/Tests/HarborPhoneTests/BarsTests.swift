import Foundation
@testable import HarborKit
@testable import HarborPlayer
import Testing
import UIKit
@testable import HarborPhone

/// Where the buttons and the subtitles stand while the controls are up.
struct BarsRoomTests {
    /// Where the words are then, from the top of the screen.
    private func words(_ r: BarsRoom) -> ClosedRange<CGFloat> {
        let end = r.height - max(r.cover * r.height + r.height / 100, r.pills > 0 ? r.pills + BarsRoom.gap : 0, r.low)
        return end - r.words...end
    }
    private func play(_ r: BarsRoom) -> ClosedRange<CGFloat> { let at = r.height / 2 + r.middle; return at - 42...at + 42 }
    private func line(_ size: CGFloat, _ height: CGFloat) -> CGFloat { size / 720 * height }

    @Test func withoutSubtitlesTheButtonsStandHalfway() {
        let r = BarsRoom(height: 402, roof: 20, foot: 120)
        #expect(play(r).lowerBound - 70 == 402 - 120 - play(r).upperBound)
        #expect(BarsRoom(height: 0, roof: 20, foot: 0).middle == 0)
    }

    @Test(arguments: [16, 32, 60, 90, 120] as [CGFloat], [402, 375, 440] as [CGFloat]) func nothingLiesOnTheSubtitles(_ size: CGFloat, _ height: CGFloat) {
        let r = BarsRoom(height: height, roof: 20, foot: 120, words: line(size, height) * 2, low: 40)
        #expect(!words(r).overlaps(play(r)))
        #expect(words(r).upperBound < height - r.foot)
        #expect(play(r).lowerBound >= 20)
    }

    @Test func aboveSkipIntroAndUpNextToo() {
        for pills: CGFloat in [160, 195] {
            let r = BarsRoom(height: 402, roof: 20, foot: 120, pills: pills, words: line(32, 402) * 2, low: 40)
            #expect(!words(r).overlaps(play(r)))
            #expect(words(r).upperBound <= 402 - pills)
        }
    }

    /// Upright the film is a strip in the middle, and its words stand far above the controls.
    @Test func uprightTheButtonsStandAboveThem() {
        let r = BarsRoom(height: 874, roof: 80, foot: 130, words: line(32, 874) * 2, low: 370)
        #expect(!words(r).overlaps(play(r)))
        #expect(play(r).upperBound < words(r).lowerBound)
    }

    @Test func wordsPutHighUpLeaveTheButtonsUnderThem() {
        let r = BarsRoom(height: 402, roof: 80, foot: 120, words: 36, low: 280)
        #expect(!words(r).overlaps(play(r)))
        #expect(play(r).lowerBound > words(r).upperBound)
    }
}

/// How long the controls stay, on a film that runs.
@MainActor
@Suite(.serialized)
struct BarsStayTests {
    private let app = AppModel()

    private func running() async throws -> PlayerModel {
        var s = AddonStream(addonId: "test", addonName: "Test")
        s.url = try AwayAndBackTests.file(seconds: 300); s.title = "Film 1080p"
        let m = PlayerModel(request: PlaybackRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: "tt1", source: StreamParser.parse(s), startMs: 0, others: nil), app: app)
        m.start()
        for _ in 0..<240 where !m.state.started || m.state.paused || m.awaitingFrame { try await Task.sleep(for: .milliseconds(25)) }
        try #require(m.state.started && !m.state.paused)
        m.activity()
        return m
    }

    /// Up, unless the test itself was held up till their time was over.
    private func stillUp(_ m: PlayerModel) -> Bool { m.controlsShown || Date().timeIntervalSince(m.lastActivity) > PlayerInput.controlsStay(paused: false) }

    /// Nothing was done for so long; the player looks four times a second.
    private func idle(_ seconds: Double, _ m: PlayerModel) async throws {
        m.lastActivity = Date().addingTimeInterval(-seconds)
        try await Task.sleep(for: .milliseconds(600))
    }

    @Test func byThemselvesTheyStayFourSeconds() async throws {
        #expect(PlayerInput.controlsStay(paused: false) == 4)
        let m = try await running()
        try await idle(3.2, m)
        #expect(stillUp(m))
        try await idle(4, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test(arguments: [PlayerInput.Hold.menu, .line, .volume]) func theyStayForWhatIsOpenAndTheWholeTimeAfter(_ what: PlayerInput.Hold) async throws {
        let m = try await running()
        m.input.hold(what, true, m)
        try await idle(60, m)
        #expect(m.controlsShown)
        m.input.hold(what, false, m)
        #expect(m.controlsShown && Date().timeIntervalSince(m.lastActivity) < 0.2)
        try await idle(4, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test func aFingerOnTheLineWhileAMenuGoesStillHoldsThem() async throws {
        let m = try await running()
        m.input.hold(.menu, true, m); m.input.hold(.line, true, m); m.input.hold(.menu, false, m)
        try await idle(60, m)
        #expect(m.controlsShown)
        m.close()
    }

    @Test(arguments: [PlayerModel.Panel.subtitles, .audio, .sources, .episodes]) func theyStayBesideAPanel(_ p: PlayerModel.Panel) async throws {
        let m = try await running()
        m.open(p)
        try await idle(60, m)
        #expect(m.panel == p && m.controlsShown)
        m.closePanels()
        try await idle(3.2, m)
        #expect(stillUp(m))
        try await idle(4, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test func aFilmThatRestsKeepsThem() async throws {
        let m = try await running()
        m.rest()
        for _ in 0..<80 where !m.state.paused { try await Task.sleep(for: .milliseconds(25)) }
        try await idle(60, m)
        #expect(m.controlsShown)
        m.close()
    }

    /// The tap beside a menu is that menu's, and reaches the film as well.
    @Test func theTapThatClosesAMenuIsNoOther() async throws {
        let m = try await running()
        #expect(!m.input.tapIsMenus)
        m.input.hold(.menu, true, m)
        #expect(m.input.tapIsMenus)
        m.input.hold(.menu, false, m)
        #expect(m.input.tapIsMenus)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!m.input.tapIsMenus)
        m.close()
    }

    /// A menu that goes with its button, or is told of twice, holds nothing for ever.
    @Test func aMenuSaysOnceThatItCameAndWent() {
        var said: [Bool] = []
        let b = MenuSign.Press(type: .system)
        b.up = { said.append($0) }
        b.tell(false); b.tell(true); b.tell(true)
        #expect(b.isUp)
        b.didMoveToWindow()
        #expect(said == [true, false] && !b.isUp)
    }
}
