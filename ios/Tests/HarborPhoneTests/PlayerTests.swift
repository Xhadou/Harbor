import Foundation
import HarborKit
import HarborPlayer
import Testing
@testable import HarborPhone

/// What becomes of the film when nobody, somebody, or only the small window looks at it.
struct FilmAudienceTests {
    /// The film as it would be after the player did what it was told.
    struct Film {
        var who = FilmAudience(), playing = true, orders: [FilmAudience.Order] = []
        @discardableResult mutating func hear(_ all: FilmAudience.Event...) -> [FilmAudience.Order] {
            orders = []
            for e in all {
                for o in who.hear(e, playing: playing) {
                    if o == .play { playing = true } else if o == .pause { playing = false }
                    orders.append(o)
                }
            }
            return orders
        }
    }

    @Test func leavingARunningFilmGivesTheWindowItsPictureFirst() {
        var f = Film()
        #expect(f.hear(.leaves) == [.showInWindow])
        #expect(f.hear(.windowOpens, .gone) == [.save])
        #expect(f.playing)
    }

    @Test func aRestingFilmOpensNoWindow() {
        var f = Film(playing: false)
        #expect(f.hear(.leaves, .gone) == [.save])
        #expect(f.hear(.returns, .front).contains(.play) == false)
    }

    @Test func leavingWithoutAWindowRestsAndGoesOnAfter() {
        var f = Film()
        #expect(f.hear(.leaves, .gone) == [.showInWindow, .pause, .save])
        #expect(f.hear(.returns, .front) == [.renewDecoder, .showOnScreen, .play])
    }

    @Test func aWindowThatCannotOpenRestsTheFilm() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(f.hear(.windowFailed) == [.pause, .save])
        #expect(f.who.unseen)
    }

    @Test func soundAloneOnlyWhenAskedFor() {
        var f = Film()
        f.hear(.leaves, .gone)
        #expect(!f.playing)
        #expect(f.hear(.play) == [.soundOnly, .play])
        #expect(f.hear(.pause, .play) == [.pause, .play])
        #expect(f.hear(.returns, .front) == [.pictureBack, .showOnScreen, .play])
    }

    @Test func soundPausedOnTheLockScreenStaysPaused() {
        var f = Film()
        f.hear(.leaves, .gone, .play, .pause)
        #expect(f.hear(.returns, .front) == [.pictureBack, .showOnScreen])
    }

    @Test func closingTheWindowPausesAndKeepsThePlace() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(f.hear(.windowClosing, .windowClosed) == [.pause, .save])
        let back = f.hear(.returns, .front)
        #expect(back.contains(.showOnScreen))
        #expect(!back.contains(.play))
    }

    @Test func closingItOverAnotherPageEndsTheFilm() {
        var f = Film()
        f.who.aside = true
        f.hear(.windowOpens)
        #expect(f.hear(.windowClosing, .windowClosed) == [.pause, .save, .end])
    }

    @Test func openingTheAppBringsTheFilmOutOfItsWindow() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(f.hear(.returns, .front) == [.closeWindow])
        #expect(f.hear(.windowClosing, .windowRestores, .windowClosed) == [.showOnScreen])
        #expect(f.playing)
    }

    @Test func aFilmPutAsideStaysInItsWindow() {
        var f = Film()
        f.who.aside = true
        f.hear(.windowOpens, .leaves, .gone)
        #expect(f.hear(.returns, .front).isEmpty)
    }

    @Test func aLookAtTheControlCentreComesStraightBack() {
        var f = Film()
        #expect(f.hear(.leaves, .front) == [.showInWindow, .showOnScreen])
    }

    // MARK: A locked phone

    @Test func lockingRestsTheFilmInItsWindow() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(f.hear(.drawingRefused, .locked, .drawingRefused, .windowHidden).filter { $0 != .drawInSoftware } == [.pause, .save])
    }

    /// The owner's phone, 24 December: two seconds from the return to the first picture, as mpv only
    /// noticed at the next frame that its decoder was gone.
    @Test func theDecoderIsNewBeforeAnythingHasToBeShown() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone, .locked, .windowHidden)
        #expect(f.hear(.unlocked) == [.renewDecoder])
        #expect(f.hear(.windowSeen).isEmpty)
        #expect(f.hear(.returns, .front) == [.play, .closeWindow])
    }

    @Test func theFirstSignIsEnoughWhicheverItIs() {
        for sign in [FilmAudience.Event.windowSeen, .returns] {
            var f = Film()
            f.hear(.leaves, .windowOpens, .gone, .windowHidden)
            #expect(f.hear(sign).first == .renewDecoder)
            #expect(!f.hear(.returns, .front).contains(.renewDecoder))
        }
    }

    @Test func aRefusalWhileAwayCountsAsALostDecoder() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone, .locked, .drawingRefused, .unlocked)
        f.hear(.locked)
        #expect(f.hear(.returns).isEmpty)
        #expect(f.hear(.unlocked) == [.renewDecoder])
    }

    @Test func aShortTripKeepsItsDecoder() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(!f.hear(.returns, .front, .windowRestores, .windowClosed).contains(.renewDecoder))
    }

    @Test func whereTheGPUIsRefusedTheWindowDrawsWithoutIt() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone)
        #expect(f.hear(.drawingRefused, .drawingRefused) == [.drawInSoftware])
        #expect(f.hear(.returns) == [.drawOnGPU])
    }

    // MARK: Calls and headphones

    @Test func aCallPausesAndAFinishedOneGoesOn() {
        var f = Film()
        #expect(f.hear(.callBegan) == [.pause, .save])
        #expect(f.hear(.callEnded(goOn: true)) == [.play])
    }

    @Test func aFilmThatRestedBeforeTheCallStaysSo() {
        var f = Film(playing: false)
        #expect(f.hear(.callBegan, .callEnded(goOn: true)).isEmpty)
    }

    @Test func whoPausesDuringACallIsLeftAlone() {
        var f = Film()
        f.hear(.callBegan, .pause)
        #expect(f.hear(.callEnded(goOn: true)).isEmpty)
    }

    @Test func aCallTakenOverTheWholeScreenWaitsForTheReturn() {
        var f = Film()
        f.hear(.leaves, .callBegan, .gone)
        #expect(f.hear(.callEnded(goOn: true)).isEmpty)
        #expect(f.hear(.returns, .front).contains(.play))
        // Coming back in the middle of it plays nothing over the call.
        var g = Film()
        g.hear(.leaves, .gone, .callBegan)
        #expect(!g.hear(.returns, .front).contains(.play))
        #expect(g.hear(.callEnded(goOn: true)) == [.play])
    }

    @Test func pulledHeadphonesPauseAndNothingResumes() {
        var f = Film()
        #expect(f.hear(.headphonesOut) == [.pause, .save])
        #expect(f.hear(.leaves, .gone, .returns, .front).contains(.play) == false)
    }
}

/// The simulator plays through the speakers of the Mac it runs on.
@MainActor
struct QuietTests {
    @Test func aPlayerWithSoundMakesNoneInTheSimulator() async throws {
        #expect(Quiet.on)
        let p = PhonePlayer(PlayerConfiguration(video: .none, audio: true, extra: [("ao", "audiounit")]))
        #expect(await p.property("ao")?.contains("null") == true)
        #expect(await p.property("ao")?.contains("audiounit") == false)
        await p.shutdown()
    }
}

/// Taps on the film.
struct TapSkipsTests {
    /// What so many taps, so many seconds apart, come to.
    private func taps(_ side: TapSkips.Side, _ at: [Double]) -> [TapSkips.Act] {
        var t = TapSkips()
        return at.map { t.tap(side, at: $0) }
    }

    @Test func tapsOnOneSideAddUp() {
        #expect(taps(.forward, [1, 1.2, 1.8, 2.5]) == [.waits, .skips(.forward, total: 1), .skips(.forward, total: 2), .skips(.forward, total: 3)])
        #expect(taps(.back, [1, 1.2]) == [.waits, .skips(.back, total: 1)])
    }

    @Test func slowTapsEachAskForTheControls() { #expect(taps(.forward, [1, 1.4, 2]) == [.waits, .waits, .waits]) }
    @Test func theMiddleNeverSkips() { #expect(taps(.middle, [1, 1.1]) == [.waits, .waits]) }

    @Test func theOtherSideBeginsAnew() {
        var t = TapSkips()
        _ = t.tap(.forward, at: 1); _ = t.tap(.forward, at: 1.2)
        #expect(t.tap(.back, at: 1.4) == .waits)
        #expect(t.tap(.back, at: 1.6) == .skips(.back, total: 1))
    }

    @Test func theSidesLeaveRoomInTheMiddle() {
        #expect([100, 437, 700].map { TapSkips.side($0, of: 874) } == [.back, .middle, .forward])
    }
}

/// mpv itself, with sound alone.
@MainActor
struct AwayAndBackTests {
    private func playing() async throws -> PhonePlayer {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        try Self.silence(seconds: 60).write(to: file)
        let p = PhonePlayer(PlayerConfiguration(video: .none, audio: false))
        p.load(file.path, start: 20)
        for _ in 0..<200 where p.state.position < 20 || p.state.paused { try await Task.sleep(for: .milliseconds(25)) }
        try #require(p.state.position >= 20)
        return p
    }

    private static func silence(seconds: Int) -> Data {
        let rate = 8000, n = rate * seconds * 2
        var d = Data()
        func put(_ v: Int, _ bytes: Int) { for i in 0..<bytes { d.append(UInt8(truncatingIfNeeded: v >> (i * 8))) } }
        d += Data("RIFF".utf8); put(36 + n, 4); d += Data("WAVEfmt ".utf8); put(16, 4)
        put(1, 2); put(1, 2); put(rate, 4); put(rate * 2, 4); put(2, 2); put(16, 2)
        d += Data("data".utf8); put(n, 4)
        return d + Data(count: n)
    }

    private func settled(_ p: PhonePlayer, paused: Bool) async throws {
        for _ in 0..<80 where p.state.paused != paused { try await Task.sleep(for: .milliseconds(25)) }
        #expect(p.state.paused == paused)
    }

    @Test func comingBackGoesOnInTheSameFileWhereItWas() async throws {
        let p = try await playing(), files = p.state.files
        p.hear(.leaves); p.hear(.gone)
        try await settled(p, paused: true)
        let at = p.state.position
        p.hear(.returns); p.hear(.front)
        try await settled(p, paused: false)
        #expect(p.state.files == files)
        #expect(abs(p.state.position - at) < 1)
        await p.shutdown()
    }

    @Test func thePlaceIsKeptAsItGoesOutOfSight() async throws {
        let p = try await playing()
        var kept = 0
        p.keepsPlace = { kept += 1 }
        p.hear(.leaves)
        #expect(kept == 0)
        p.hear(.gone)
        #expect(kept == 1)
        await p.shutdown()
    }

    @Test func aCallAndPulledHeadphonesPauseIt() async throws {
        let p = try await playing()
        p.hear(.callBegan)
        try await settled(p, paused: true)
        p.hear(.callEnded(goOn: true))
        try await settled(p, paused: false)
        p.hear(.headphonesOut)
        try await settled(p, paused: true)
        await p.shutdown()
    }
}
