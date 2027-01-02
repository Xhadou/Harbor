import AVFAudio
import Foundation
import HarborKit
@testable import HarborPlayer
import Testing
import UIKit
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

    @Test func leavingAgainWhileTheWindowClosesRestsTheFilm() {
        var f = Film()
        f.hear(.leaves, .windowOpens, .gone, .returns, .front, .windowClosing, .windowRestores)
        #expect(f.hear(.gone, .windowClosed) == [.save, .pause, .save])
        #expect(f.who.unseen)
        #expect(f.hear(.returns, .front).contains(.play))
    }

    @Test func aWindowThatOpensLateGoesOnWithTheFilm() {
        var f = Film()
        f.hear(.leaves, .gone)
        #expect(!f.playing)
        #expect(f.hear(.windowOpens) == [.play])
        #expect(!f.who.unseen)
    }

    @Test func aButtonThatOpensNoWindowGivesTheScreenItsPictureBack() {
        var f = Film()
        #expect(f.hear(.windowAsked) == [.openWindow])
        #expect(f.hear(.windowFailed) == [.showOnScreen])
        // The next time the window has to be given its picture again.
        #expect(f.hear(.leaves) == [.showInWindow])
    }

    @Test func aFilmWhosePageDidNotComeBackRests() {
        var f = Film()
        f.who.aside = true
        f.hear(.windowOpens, .windowClosing, .windowRestores)
        f.who.aside = false
        #expect(f.hear(.pageMissing, .windowClosed) == [.pause, .save, .showOnScreen])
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

    @Test func aPhoneUnlockedAfterTheReturnRenewsOnce() {
        var f = Film()
        f.hear(.leaves, .gone, .locked)
        #expect(!f.hear(.returns, .front).contains(.renewDecoder))
        #expect(f.hear(.unlocked) == [.renewDecoder])
        #expect(f.hear(.unlocked).isEmpty)
    }

    @Test func aPhoneUnlockedBeforeTheReturnRenewsOnceToo() {
        var f = Film()
        f.hear(.leaves, .gone, .locked)
        #expect(f.hear(.unlocked).isEmpty)
        #expect(f.hear(.returns, .front).filter { $0 == .renewDecoder }.count == 1)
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

    /// iOS says it as an interruption, and may never say that it is over.
    @Test func headphonesThatDisconnectAreNoCall() throws {
        let info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
                                        AVAudioSessionInterruptionReasonKey: AVAudioSession.InterruptionReason.routeDisconnected.rawValue]
        var f = Film()
        #expect(f.hear(try #require(PlayerInput.interruption(info))) == [.pause, .save])
        f.hear(.play)
        f.hear(.leaves, .gone)
        #expect(f.hear(.returns, .front).contains(.play))
    }

    @Test func whoPlaysOnHasDoneWithTheCall() {
        var f = Film()
        f.hear(.callBegan, .play, .leaves, .gone)
        #expect(f.hear(.returns, .front).contains(.play))
    }
}

/// Which of the phone's decoders mpv is asked for.
struct DecoderCareTests {
    @Test func everyNewOneHasAnotherName() {
        var d = DecoderCare(), last: String? = DecoderCare.usual
        for _ in 0..<3 { let next = d.another(); #expect(next != nil && next != last); last = next }
        // The way over software drawing leaves it with the usual name.
        _ = d.drawing(software: true)
        last = d.drawing(software: false)
        #expect(last == DecoderCare.usual)
        let next = d.another()
        #expect(next != last)
    }

    @Test func aProfileThatWantsNoneGetsNone() {
        var d = DecoderCare()
        d.off = true
        let asked = [d.another(), d.drawing(software: true), d.drawing(software: false)], lost = d.isLost("no")
        #expect(asked == [nil, nil, nil] && !lost)
    }

    @Test func aLostOneIsAskedForTwiceAReturn() {
        var d = DecoderCare()
        var said: [Bool] = []
        for now in ["videotoolbox", nil, "no", "no", "no"] { said.append(d.isLost(now)) }
        #expect(said == [false, false, true, true, false])
        d.away()
        let again = d.isLost("no")
        #expect(again)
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
        let p = PhonePlayer(.headless)
        p.load(try Self.file(), start: 20)
        for _ in 0..<1200 where p.state.position < 20 || p.state.paused { try await Task.sleep(for: .milliseconds(25)) }
        try #require(p.state.position >= 20)
        return p
    }

    /// Silence, as long as its first bytes say. `only`: it breaks off after so many seconds.
    static func file(seconds: Int = 60, only: Int? = nil) throws -> String {
        let rate = 8000, frames = rate * seconds, file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).aiff")
        var d = Data()
        func put(_ name: String, _ numbers: (value: Int, bytes: Int)...) {
            d += Data(name.utf8)
            for n in numbers { d.append(contentsOf: (0..<n.bytes).reversed().map { UInt8(truncatingIfNeeded: n.value >> ($0 * 8)) }) }
        }
        put("FORM", (46 + frames * 2, 4))
        // The rate as AIFF writes it, in 80 bits: 8000 is 0xFA0 times a power of two.
        put("AIFFCOMM", (18, 4), (1, 2), (frames, 4), (16, 2), (0x400B, 2), (0xFA00, 2), (0, 6))
        put("SSND", (8 + frames * 2, 4), (0, 8))
        try (d + Data(count: rate * (only ?? seconds) * 2)).write(to: file)
        return file.path
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<1200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(done())
    }

    private func settled(_ p: PhonePlayer, paused: Bool) async throws {
        for _ in 0..<1200 where p.state.paused != paused { try await Task.sleep(for: .milliseconds(25)) }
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

    /// Play pressed on a slow link, and the app left before the film came.
    @Test func aFilmThatComesWhileNobodyWatchesWaitsForTheReturn() async throws {
        let file = try Self.file(), p = PhonePlayer(.headless)
        p.hear(.leaves); p.hear(.gone)
        p.load(file, start: 20)
        try await until { p.state.started }
        try await settled(p, paused: true)
        p.hear(.returns); p.hear(.front)
        try await settled(p, paused: false)
        #expect(p.state.files == 1)
        await p.shutdown()
    }

    @Test func aQuestionOverTheNextFilmIsNotPlayedPast() async throws {
        let p = try await playing()
        p.hear(.leaves); p.hear(.gone)
        p.load(try Self.file(), paused: true)
        try await until { p.state.files == 2 && p.state.started }
        p.hear(.returns); p.hear(.front)
        try await Task.sleep(for: .milliseconds(300))
        #expect(p.state.paused)
        await p.shutdown()
    }

    @Test func aPhoneReadsOnlySoFarAhead() async throws {
        // A sound of its own: a film in another test would hold the load back.
        let p = PhonePlayer(PlayerConfiguration(), sound: FilmSound {})
        func kept() async -> [Int?] { [await p.property("demuxer-max-bytes").flatMap(Int.init), await p.property("demuxer-max-back-bytes").flatMap(Int.init)].map { $0.map { $0 >> 20 } } }
        p.set("demuxer-max-bytes", "1GiB"); p.set("demuxer-max-back-bytes", "256MiB")
        #expect(await kept() == [128, 32])
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        #expect(await kept() == [32, 8])
        p.set("demuxer-max-bytes", "768MiB")
        #expect(await kept() == [32, 8])
        p.load(try Self.file())
        #expect(await kept() == [128, 32])
        await p.shutdown()
    }

    @Test func theNextFilmWaitsTillTheLastHasLetGoOfTheSound() async throws {
        var off = 0
        let sound = FilmSound { off += 1 }, file = try Self.file()
        let a = PhonePlayer(PlayerConfiguration(), sound: sound), b = PhonePlayer(PlayerConfiguration(), sound: sound)
        a.load(file)
        try await until { a.state.started }
        a.goes()
        b.load(file)
        try await Task.sleep(for: .milliseconds(400))
        #expect(b.state.files == 0)
        await a.shutdown()
        try await until { b.state.started }
        #expect(off == 0)
        await b.shutdown()
        #expect(off == 1)
    }

    /// The film before still has the sound, for as long as `meanwhile` takes.
    private func held(_ load: (PhonePlayer) -> Void, meanwhile: (PhonePlayer) -> Void) async throws -> PhonePlayer {
        let sound = FilmSound {}, a = PhonePlayer(PlayerConfiguration(), sound: sound), b = PhonePlayer(PlayerConfiguration(), sound: sound)
        a.load(try Self.file())
        try await until { a.state.started }
        a.goes()
        load(b)
        meanwhile(b)
        await a.shutdown()
        return b
    }

    @Test func pauseAndPlayReachAFilmThatStillWaits() async throws {
        let file = try Self.file()
        let b = try await held { $0.load(file) } meanwhile: { $0.pause() }
        try await until { b.state.started }
        try await settled(b, paused: true)
        await b.shutdown()
        let c = try await held { $0.load(file, paused: true) } meanwhile: { $0.play() }
        try await until { c.state.started }
        try await settled(c, paused: false)
        await c.shutdown()
    }

    @Test func aFilmClosedWhileItWaitsIsNeverLoaded() async throws {
        let file = try Self.file()
        let b = try await held { $0.load(file) } meanwhile: { $0.goes() }
        try await Task.sleep(for: .milliseconds(400))
        #expect(b.state.files == 0)
        await b.shutdown()
    }

    /// mpv puts back what a file changed for itself alone, once that file goes.
    @Test func aFilmBegunPausedLeavesNoPauseToTheNext() async throws {
        let p = PhonePlayer(.headless), file = try Self.file()
        p.pause()
        try await settled(p, paused: true)
        p.load(file, paused: true)
        try await until { p.state.started }
        p.play()
        try await settled(p, paused: false)
        p.load(file)
        try await until { p.state.files == 2 && p.state.started }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!p.state.paused)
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

    /// iOS's sound service began anew: a running film has a new output at once, a resting one as it goes on.
    @Test func soundThatIOSStartedAnewIsOpenedAgain() async throws {
        let p = PhonePlayer(PlayerConfiguration(), sound: FilmSound {}), log = PlayerLog(FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).log"))
        var opened: Int { log.heard.count { $0.text.hasPrefix("AO: [") } }
        func reset() { NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil) }
        p.keep(log)
        p.load(try Self.file(), start: 20)
        try await until { p.state.position >= 20 && opened == 1 }
        reset()
        try await until { opened == 2 }
        let at = p.state.position, since = ContinuousClock.now
        try await until { p.state.position > at + 0.3 }
        // It goes on from where it was: no further than the time that passed allows, which on a busy machine is seconds.
        let passed = (ContinuousClock.now - since) / .seconds(1)
        #expect(p.state.files == 1 && p.state.position < at + passed + 3 && !p.state.paused)
        p.pause()
        try await settled(p, paused: true)
        reset()
        try await Task.sleep(for: .milliseconds(300))
        #expect(opened == 2)
        p.play()
        try await until { opened == 3 && !p.state.paused }
        // Once for each time.
        p.pause(); p.play()
        try await Task.sleep(for: .milliseconds(300))
        #expect(opened == 3 && p.state.files == 1)
        await p.shutdown()
    }
}

/// The way out of a film.
@MainActor
struct WayOutTests {
    @Test func calledOffItDoesNothingMore() async {
        var did: [Int] = [], waits: CheckedContinuation<Void, Never>?
        let way = Task { await PlayerPage.through({ did.append(1) }, { did.append(2); await withCheckedContinuation { waits = $0 } }, { did.append(3) }) }
        while waits == nil { await Task.yield() }
        way.cancel()
        waits?.resume()
        #expect(await way.value == false)
        #expect(did == [1, 2])
    }

    @Test func calledOffInItsLastStepItIsNotThrough() async {
        var waits: CheckedContinuation<Void, Never>?
        let way = Task { await PlayerPage.through({ await withCheckedContinuation { waits = $0 } }) }
        while waits == nil { await Task.yield() }
        way.cancel()
        waits?.resume()
        #expect(await way.value == false)
    }

    @Test func leftAloneItGoesToItsEnd() async {
        var did: [Int] = []
        #expect(await PlayerPage.through({ did.append(1) }, { await Task.yield(); did.append(2) }, { did.append(3) }))
        #expect(did == [1, 2, 3])
    }
}

/// How large mpv is told to draw.
struct FilmSurfaceTests {
    private let stands = CGSize(width: 402, height: 874), lies = CGSize(width: 874, height: 402)

    /// A phone's film lies down from its first frame, though the page passes through other sizes while it turns.
    @Test @MainActor func lyingWhileTheScreenTurns() { #expect(PhoneVideo.surface(page: stands, screen: stands, phone: true, turning: true) == lies) }
    /// Where the screen never turned, the picture is as large as the page, not stretched for one that lies.
    @Test @MainActor func uprightWhereItStayedUpright() { #expect(PhoneVideo.surface(page: stands, screen: stands, phone: true, turning: false) == stands) }
    @Test @MainActor func lyingOnceTurned() { #expect(PhoneVideo.surface(page: lies, screen: lies, phone: true, turning: false) == lies) }
    @Test @MainActor func aTabletsIsItsPage() { #expect(PhoneVideo.surface(page: CGSize(width: 500, height: 900), screen: CGSize(width: 820, height: 1180), phone: false, turning: true) == CGSize(width: 500, height: 900)) }
}
