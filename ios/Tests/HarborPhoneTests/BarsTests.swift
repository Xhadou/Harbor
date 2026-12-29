import Foundation
@testable import HarborKit
@testable import HarborPlayer
import SwiftUI
import Testing
import UIKit
@testable import HarborPhone

/// Where the buttons and the subtitles stand while the controls are up, on the screens there are.
@MainActor
struct BarsRoomTests {
    nonisolated static let screens = [CGSize(width: 812, height: 375), CGSize(width: 844, height: 390), CGSize(width: 852, height: 393), CGSize(width: 874, height: 402), CGSize(width: 932, height: 430), CGSize(width: 956, height: 440)]
    nonisolated static let sizes: [Double] = [16, 32, 40, 60, 80, 100, 110, 120]
    /// A film's name alone, and an episode's with its number and what is known of the file (theFootIsAsTallAsReckoned).
    nonisolated static let feet: [CGFloat] = [118, 136]
    /// Skip Intro, Up Next, both; as PlayerPills reckons them.
    nonisolated static let pills = [CGSize.zero, CGSize(width: 163, height: 50), CGSize(width: 214, height: 90), CGSize(width: 214, height: 152)]

    /// Everything of the controls that stands on the screen, from their own places, not from what the words were told.
    private func controls(_ r: BarsRoom, _ size: CGSize, _ foot: CGFloat, _ pills: CGSize, panel: Bool) -> [CGRect] {
        let edge = size.width - 60, half = r.play / 2, y = r.at.y
        var all = [CGRect(x: 60, y: 20, width: 162, height: 50), CGRect(x: 60, y: size.height - foot, width: size.width - 120, height: foot), CGRect(x: r.at.x - half, y: y - half, width: r.play, height: r.play)]
        if !panel { all.append(CGRect(x: edge - 194, y: 20, width: 194, height: 50)) }
        if r.skip > 0 {
            all.append(CGRect(x: r.at.x - half - r.gap - r.skip, y: y - r.skip / 2, width: r.skip, height: r.skip))
            all.append(CGRect(x: r.at.x + half + r.gap, y: y - r.skip / 2, width: r.skip, height: r.skip))
        }
        if pills.height > 0, !r.inRow { all.append(CGRect(x: edge - pills.width, y: size.height - foot - 8 - pills.height, width: pills.width, height: pills.height)) }
        return all
    }

    /// Where mpv puts two lines of them, by what the player tells it.
    private func words(_ r: BarsRoom, _ size: CGSize, _ foot: CGFloat, _ pills: CGSize, _ look: SubtitleLook, lines: Double = 2) -> CGRect {
        let share = max(r.cover, pills.height > 0 && !r.inRow ? (foot + 8 + pills.height + 8) / size.height : 0)
        let end = size.height * look.position(coverShare: share, area: nil, styled: false) / 100 * (1 - look.marginY / 720), tall = BarsRoom.line(look.size, size.height) * lines * r.shrink
        return CGRect(x: 0, y: end - tall, width: size.width, height: tall)
    }

    private func room(_ size: CGSize, _ foot: CGFloat, _ pills: CGSize, _ look: SubtitleLook, lines: CGFloat = 2, panel: Bool = false) -> BarsRoom {
        BarsRoom(size, foot: foot, pills: pills, words: BarsRoom.line(look.size, size.height) * lines, low: size.height * (look.marginY / 100 + (1 - look.marginY / 100) * look.marginY / 720), panel: panel)
    }

    @Test(arguments: screens, sizes) func nothingLiesOnTheSubtitlesNorOnAnythingElse(_ size: CGSize, _ letters: Double) {
        for foot in Self.feet { for pills in Self.pills { for margin in [0.0, 12, 40] { for panel in [false, true] where !panel || pills == .zero {
            var look = SubtitleLook()
            look.size = letters; look.marginY = margin
            let r = room(size, foot, pills, look, panel: panel), all = controls(r, size, foot, pills, panel: panel), said: Comment = "\(size) letters \(letters) margin \(margin) foot \(foot) pills \(pills) panel \(panel): \(r)"
            for lines in [1.0, 2] { let w = words(r, size, foot, pills, look, lines: lines); #expect(!all.contains { $0.intersects(w) }, said) }
            for (i, a) in all.enumerated() { for b in all[(i + 1)...] { #expect(!a.intersects(b), said) } }
            #expect(all.allSatisfy { $0.minX >= 59.9 && $0.minY >= 19.9 && $0.maxX <= size.width - (panel ? 424 : 59.9) || panel && $0.width > 400 }, said)
            #expect(r.play >= 44 && (r.skip == 0 || r.skip >= 44), said)
            // The words give way last, and with the controls of a film never.
            #expect(r.shrink == 1, said)
        } } } }
    }

    /// Long lines at large sizes break: what then stands there is kept clear as well, smaller where it has to be.
    @Test(arguments: screens, sizes) func threeAndFourLinesAreClearToo(_ size: CGSize, _ letters: Double) {
        for foot in Self.feet { for pills in Self.pills { for lines in [3.0, 4] { for panel in [false, true] where !panel || pills == .zero {
            var look = SubtitleLook()
            look.size = letters
            let r = room(size, foot, pills, look, lines: lines, panel: panel), all = controls(r, size, foot, pills, panel: panel), said: Comment = "\(size) letters \(letters) lines \(lines) foot \(foot) pills \(pills) panel \(panel): \(r)"
            let w = words(r, size, foot, pills, look, lines: lines)
            #expect(!all.contains { $0.intersects(w) } && r.play >= 44 && r.shrink > 0.5, said)
        } } } }
    }

    /// As they were seen on a phone 812 wide, in Helvetica Neue at 110.
    @Test func aLineIsAsLongAsItsLetters() {
        let size = CGSize(width: 812, height: 375)
        var look = SubtitleLook()
        look.font = "system"
        #expect(BarsRoom.lines("", look, size) == 0)
        #expect(BarsRoom.lines("There is a boat at six.\nWe should be on it before anyone wakes up.", look, size) == 2)
        look.size = 110
        #expect(BarsRoom.lines("- Did you hear that?\n- It came from the harbour.", look, size) == 2)
        #expect(BarsRoom.lines("There is a boat at six.\nWe should be on it before anyone wakes up.", look, size) == 3)
        // Inside a picture that is narrower than the screen.
        #expect(BarsRoom.lines("- Did you hear that?\n- It came from the harbour.", look, CGSize(width: 500, height: 375)) == 3)
        #expect(BarsRoom.lines(String(repeating: "\u{6E2F}", count: 40), look, size) == 3)
    }

    /// The phone is upright when a film opens: what broke into nine lines there stands on three once it lies down.
    @Test func linesAreKeptOnlyWhileTheyBreakAtTheSamePlaces() {
        let upright = BarsRoom.Said(lines: 9, wide: 402, line: 60), across = BarsRoom.Said(lines: 3, wide: 874, line: 60)
        var short = across, small = across
        short.lines = 1; small.line = 30; small.lines = 1
        #expect(upright.kept(2, since: nil) == 9)
        #expect(across.kept(9, since: upright) == 3)
        #expect(short.kept(3, since: across) == 3)
        // The controls were away meanwhile.
        #expect(short.kept(3, since: nil) == 2)
        #expect(small.kept(3, since: across) == 2)
    }

    /// Another language stands over the first by a part of the screen, however small the words are.
    @Test func whatStaysBetweenTwoLanguagesIsNotReckonedToShrink() {
        let size = CGSize(width: 812, height: 375), line = BarsRoom.line(120, 375) * 2
        let r = BarsRoom(size, foot: 185, pills: CGSize(width: 163, height: 50), words: line + 30, fixed: 30, low: 51)
        #expect(r.shrink < 1)
        let top = r.at.y + r.play / 2 + BarsRoom.gap, end = 375 - (185 + BarsRoom.gap + 3.75)
        #expect(abs(end - (line * r.shrink + 30) - top) < 0.1)
    }

    /// The order in which things give way.
    @Test func theButtonsGiveWayFirstThenSkipIntroThenTheWords() {
        let size = CGSize(width: 812, height: 375), skip = CGSize(width: 163, height: 50)
        var look = SubtitleLook()
        let plain = room(size, 118, .zero, look)
        #expect(plain.play == 84 && plain.skip == 62 && !plain.inRow && plain.shrink == 1)
        let usual = room(size, 118, skip, look)
        #expect(!usual.inRow && usual.shrink == 1 && usual.play >= 44)
        look.size = 120
        let large = room(size, 118, skip, look)
        #expect(large.inRow && large.shrink == 1)
        // A foot as tall as the largest words make it, and another language over the first.
        let full = BarsRoom(size, foot: 185, pills: skip, words: BarsRoom.line(120, 375) * 2 + 30, low: 51)
        #expect(full.inRow && full.play == 44 && full.shrink < 1 && full.shrink > 0.4)
    }

    /// Beside a panel the words are as large as before it came; the buttons in the middle go where that leaves no room.
    @Test(arguments: screens) func besideAPanelTheWordsStayAsLarge(_ size: CGSize) {
        var look = SubtitleLook()
        let easy = room(size, 118, .zero, look, lines: 3, panel: true)
        #expect(easy.keeping(1) == easy && easy.play >= 44)
        look.size = 120
        let full = room(size, 136, .zero, look, lines: 6, panel: true), kept = full.keeping(1)
        #expect(full.shrink < 1 && kept.shrink == 1 && kept.play == 0 && kept.skip == 0 && kept.cover == full.cover)
        #expect(full.keeping(0) == full)
    }

    @Test(arguments: screens + [CGSize(width: 667, height: 375)]) func theWordsStandInWhatThePanelLeaves(_ size: CGSize) {
        let free = BarsRoom.beside(size), panel = size.width - 44 - PlayerPanel.width, r = room(size, 118, .zero, SubtitleLook(), panel: true)
        #expect(free.upperBound <= panel - 12 && free.lowerBound >= 16 && free.upperBound - free.lowerBound >= 200)
        // Under the buttons, on phones with a camera at the side.
        if size.width > 800 { #expect(abs((free.lowerBound + free.upperBound) / 2 - r.at.x) < 1 && free.lowerBound == 60) }
        let there = free.upperBound - free.lowerBound, short = WordWidths("Yes.\nNo.", SubtitleLook(), size.height), long = WordWidths("There is a boat at six, and we should be on it before anyone here wakes up.", SubtitleLook(), size.height)
        #expect(short.own == 2 && short.lines(in: there) == 2 && short.even(in: there) == there)
        // As few lines as there have to be, and no lonely word on the last.
        let even = long.even(in: there)
        #expect(long.own == 1 && long.lines(in: there) > 1 && long.lines(in: even) == long.lines(in: there) && even < there && long.lines(in: even - 12) > long.lines(in: there))
    }

    /// A script's margins count in its own width, inside the picture.
    @Test func marginsAreTheScriptsOwn() {
        #expect(StyledMargins.width("[Script Info]\nPlayResX: 1920\nPlayResY: 1080") == 1920)
        #expect(StyledMargins.width("[Script Info]\nTitle: x") == 384 && StyledMargins.width("PlayResX: 0") == 384)
        // A picture of 640 in the middle of 800, seen at a third of its script's size.
        let m = StyledMargins(60...360, picture: 640, room: 800, script: 1920)
        #expect(m.left == 0 && m.right == 1080)
        // Filled, it goes over both edges.
        #expect(StyledMargins(60...360, picture: 1000, room: 800, script: 1000).left == 160)
        #expect(LinesBeside.isPicture("hdmv_pgs_subtitle") && !LinesBeside.isPicture("subrip") && !LinesBeside.isPicture(nil))
    }

    /// Another styled track picked in the open panel has margins of its own.
    @Test func eachStyledTrackIsReckonedForItself() {
        func track(_ n: Int64, _ codec: String, on: Bool = false, second: Bool = false) -> Track { Track(.map(["type": .string("sub"), "id": .int(n), "codec": .string(codec), "selected": .flag(on || second), "main-selection": .int(second ? 1 : 0)]))! }
        let one = LinesBeside.Kind([track(1, "ass", on: true), track(2, "ass")], styled: true)
        let other = LinesBeside.Kind([track(1, "ass"), track(2, "ass", on: true)], styled: true)
        #expect(one == .styled(1) && other == .styled(2) && one.isStyled)
        // Plain ones are only drawn: the next one goes on where the last one was.
        #expect(LinesBeside.Kind([track(1, "subrip", on: true)], styled: false) == LinesBeside.Kind([track(2, "subrip", on: true)], styled: false))
        #expect(LinesBeside.Kind([track(1, "ass")], styled: true) == .none && LinesBeside.Kind([track(1, "ass", on: true), track(2, "hdmv_pgs_subtitle", second: true)], styled: true) == .none)
    }

    /// A sign can stay for a whole scene: the wait for it to go has an end.
    @Test func theWaitForOneLineHasAnEnd() async {
        var asked = 0
        #expect(await LinesBeside.wait(for: .milliseconds(300)) { asked += 1; return false } && asked > 0 && asked < 5)
        asked = 0
        #expect(await LinesBeside.wait { asked += 1; return asked == 2 } && asked == 2)
        let stopped = Task { await LinesBeside.wait { false } }
        stopped.cancel()
        #expect(await stopped.value == false)
    }

    /// mpv draws the other language at 32 whatever the main one has, eight percent over that one's foot.
    @Test(arguments: sizes) func theOtherLanguageHasRoomForTwoLines(_ letters: Double) {
        let h: CGFloat = 375, words = BarsRoom.line(letters, h) * 2, room = words + BarsRoom.second(over: words, h)
        #expect(room >= h * 0.08 + BarsRoom.line(32, h) * 2 - 0.01)
        #expect(letters < 32 || BarsRoom.second(over: words, h) == h * 0.08)
    }

    /// In the moment a panel comes the foot is still the old one, with the buttons in it.
    @Test func theFootIsLowerBesideAPanelFromItsFirstMoment() {
        var foot = BarsFoot()
        #expect(foot.height(beside: false) == 118 && foot.height(beside: true) == 92)
        foot.height = 70
        #expect(foot.height(beside: true) == foot.row)
        foot.beside = true; foot.height = 96
        #expect(foot.height(beside: true) == 96)
    }

    /// Drawn here they are exactly as large as mpv has them, or they jump when a panel opens.
    @Test func lettersAreMeasuredAsMpvDoes() {
        var look = SubtitleLook()
        look.font = "system"
        #expect(look.family == "Helvetica Neue" && abs(SubtitleFace(look).line - 1.165) < 0.01 && abs(SubtitleFace(look).share - 1) < 0.01)
        // Without its own typeface it is Helvetica, whose lines Windows is told are taller.
        look.font = "inter"
        let face = SubtitleFace(look)
        #expect(abs(face.line - 1.175) < 0.01 && abs(face.share - 0.851) < 0.01 && face.between < 0.1)
    }

    @Test func withoutSubtitlesTheButtonsStandHalfway() {
        let r = BarsRoom(CGSize(width: 874, height: 402), foot: 120)
        #expect(r.at.y - 42 - 70 == 402 - 120 - (r.at.y + 42) && r.at.x == 437 && r.gap == 54)
        #expect(BarsRoom(.zero, foot: 118).cover == 0)
    }

    /// Upright the film is a strip in the middle, and its words stand far above the controls.
    @Test func uprightTheButtonsStandAboveThem() {
        let size = CGSize(width: 744, height: 1133), r = BarsRoom(size, foot: 130, words: BarsRoom.line(32, 1133) * 2, low: 480)
        #expect(r.at.y + 42 < 1133 - 480 - BarsRoom.line(32, 1133) * 2 && r.play == 84)
    }

    @Test func wordsPutHighUpLeaveTheButtonsUnderThem() {
        let r = BarsRoom(CGSize(width: 874, height: 402), foot: 120, words: 36, low: 280)
        #expect(r.at.y - r.play / 2 > 402 - 280)
    }

    /// What is reckoned with is what stands there: the foot of a film's controls on each of these screens.
    @Test(arguments: screens) func theFootIsAsTallAsReckoned(_ size: CGSize) async throws {
        let app = AppModel(), held = Held()
        var s = AddonStream(addonId: "test", addonName: "Test")
        s.url = "http://127.0.0.1:1/film.mkv"; s.title = "Film"
        let m = PlayerModel(request: PlaybackRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), meta: nil, videoId: "tt1", source: StreamParser.parse(s), startMs: 0, others: nil), app: app)
        let host = UIHostingController(rootView: PlayerBars(model: m, app: app, stands: BarsRoom(size, foot: 118), beside: 0, foot: Binding { held.foot } set: { held.foot = $0 }).ignoresSafeArea())
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        held.foot = BarsFoot(height: 0, row: 0, buttons: 0)
        host.view.layoutIfNeeded()
        for _ in 0..<3000 where held.foot.height == 0 || held.foot.row == 0 || held.foot.buttons == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(abs(held.foot.height - 118) < 1 && abs(held.foot.row - 68) < 1 && held.foot.buttons >= 150 && held.foot.buttons <= 198, "\(held.foot)")
        window.isHidden = true
        m.close()
    }
    @MainActor private final class Held { var foot = BarsFoot() }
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
        for _ in 0..<1200 where !m.state.started || m.state.paused || m.awaitingFrame { try await Task.sleep(for: .milliseconds(25)) }
        try #require(m.state.started && !m.state.paused)
        m.activity()
        return m
    }

    /// Looks at them so many seconds after the last thing done, without waiting for it.
    private func after(_ seconds: Double, _ m: PlayerModel) { m.letControlsGo(at: m.lastActivity.addingTimeInterval(seconds)) }

    @Test func byThemselvesTheyStayFourSeconds() async throws {
        #expect(PlayerInput.controlsStay(paused: false) == 4)
        let m = try await running()
        after(3.9, m)
        #expect(m.controlsShown)
        after(4.1, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test(arguments: [PlayerInput.Hold.menu, .line, .volume]) func theyStayForWhatIsOpenAndTheWholeTimeAfter(_ what: PlayerInput.Hold) async throws {
        let m = try await running()
        m.input.hold(what, true, m)
        after(60, m)
        #expect(m.controlsShown)
        m.input.hold(what, false, m)
        #expect(m.lastActivity <= Date())
        after(3.9, m)
        #expect(m.controlsShown)
        after(4.1, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test func aFingerOnTheLineWhileAMenuGoesStillHoldsThem() async throws {
        let m = try await running()
        m.input.hold(.menu, true, m); m.input.hold(.line, true, m); m.input.hold(.menu, false, m)
        after(60, m)
        #expect(m.controlsShown)
        m.close()
    }

    /// The film is drawn down, fails or ends with a finger on the line: the time runs on, the film stays where it is, and the controls go again.
    @Test func aLineTakenAwayUnderTheFingerHoldsNothing() async throws {
        let m = try await running(), at = m.at
        m.input.bars(up: true, m)
        m.input.hold(.line, true, m)
        m.scrubbing = 200
        m.input.bars(up: false, m)
        #expect(m.scrubbing == nil && m.input.holds.isEmpty && !m.input.barsUp && !m.state.seeking)
        #expect(abs(m.at - at) < 30)
        m.input.bars(up: true, m)
        after(3.9, m)
        #expect(m.controlsShown)
        after(4.1, m)
        #expect(!m.controlsShown)
        // One that was let go before waits for its picture as ever.
        m.scrubbing = 100
        m.input.bars(up: false, m)
        #expect(m.scrubbing == 100)
        m.close()
    }

    @Test(arguments: [PlayerModel.Panel.subtitles, .audio, .sources, .episodes]) func theyStayBesideAPanel(_ p: PlayerModel.Panel) async throws {
        let m = try await running()
        m.open(p)
        after(60, m)
        #expect(m.panel == p && m.controlsShown)
        m.closePanels()
        after(3.9, m)
        #expect(m.controlsShown)
        after(4.1, m)
        #expect(!m.controlsShown)
        m.close()
    }

    @Test func aFilmThatRestsKeepsThem() async throws {
        let m = try await running()
        m.rest()
        for _ in 0..<1200 where !m.state.paused { try await Task.sleep(for: .milliseconds(25)) }
        after(60, m)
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
