import AVFoundation
import CoreVideo
import Foundation
@testable import HarborKit
import Testing
import UIKit
@testable import HarborPhone

/// Trailers kept in memory; `nil` is there for nobody, and one that isn't listed fails.
private actor Reels: TrailerSource {
    private let has: [String: String?]
    private let lasts: TimeInterval, takes: Duration
    private(set) var asked: [String] = []
    /// Each question as it comes, and what a `held` answer waits for.
    nonisolated let asks: AsyncStream<String>
    private let ask: AsyncStream<String>.Continuation, gate: AsyncStream<Void>, opens: AsyncStream<Void>.Continuation
    init(_ has: [String: String?], lasts: TimeInterval = 3600, takes: Duration = .zero, held: Bool = false) {
        self.has = has; self.lasts = lasts; self.takes = takes
        (asks, ask) = AsyncStream.makeStream()
        (gate, opens) = AsyncStream.makeStream()
        if !held { opens.finish() }
    }
    func answers() { opens.finish() }
    func address(of id: String) async throws -> TrailerAddress? {
        asked.append(id)
        ask.yield(id)
        for await _ in gate {}
        if takes > .zero { try await Task.sleep(for: takes) }
        guard let found = has[id] else { throw URLError(.badServerResponse) }
        return found.map { TrailerAddress(id: id, url: URL(string: "\($0)?n=\(asked.count)")!, until: .now.addingTimeInterval(lasts)) }
    }
}

@MainActor
struct TrailerBookTests {
    @Test func theFirstThatCanBeHadIsTaken() async {
        let shelf = Reels(["b": nil, "c": "https://t.example/c"]), book = TrailerBook(shelf, limit: .seconds(60))
        #expect(await book.address(["a", "b", "c", "d"])?.id == "c")
        #expect(await shelf.asked == ["a", "b", "c"])
        // The one that failed may be there now; the one that is there for nobody isn't asked for again.
        #expect(await book.address(["a", "b"]) == nil)
        #expect(await shelf.asked == ["a", "b", "c", "a"])
    }

    @Test func anAddressIsKeptUntilItRunsOut() async {
        var now = Date.now
        let shelf = Reels(["a": "https://t.example/a"]), book = TrailerBook(shelf, limit: .seconds(60)) { now }
        let first = await book.address(["a"])
        #expect(await book.address(["a"]) == first)
        #expect(await shelf.asked.count == 1)
        now = now.addingTimeInterval(4000)
        #expect(await book.address(["a"]) != first)
        #expect(await shelf.asked.count == 2)
    }

    @Test func oneThatLedToNothingIsAskedForAnew() async throws {
        let shelf = Reels(["a": "https://t.example/a"]), book = TrailerBook(shelf, limit: .seconds(60))
        let bad = try #require(await book.address(["a"]))
        let next = await book.another(for: bad, ["a"])
        #expect(next?.id == "a" && next != bad)
        #expect(await book.address(["a"]) == next)
        book.moved()
        #expect(await book.address(["a"]) != next)
    }

    @Test func whatIsForNobodyHereIsAskedForAgainOnAnotherNetwork() async {
        let shelf = Reels(["a": nil]), book = TrailerBook(shelf, limit: .seconds(60))
        for _ in 0..<2 { #expect(await book.address(["a"]) == nil) }
        #expect(await shelf.asked.count == 1)
        book.moved()
        #expect(await book.address(["a"]) == nil)
        #expect(await shelf.asked.count == 2)
    }

    @Test func itGivesUpInTime() async {
        let shelf = Reels(["a": "https://t.example/a"], takes: .seconds(60)), book = TrailerBook(shelf, limit: .milliseconds(150)), from = ContinuousClock.now
        #expect(await book.address(["a"]) == nil)
        #expect(ContinuousClock.now - from < .seconds(30))
    }

    @Test func twoWhoAskAtOnceAskOnce() async {
        let shelf = Reels(["a": "https://t.example/a"], takes: .milliseconds(60)), book = TrailerBook(shelf, limit: .seconds(60))
        async let x = book.address(["a"]), y = book.address(["a"])
        #expect(await x == y)
        #expect(await shelf.asked.count == 1)
    }
}

struct YouTubeTrailersTests {
    private static func says(_ body: String) -> Loopback.Response { .init(headers: ["Content-Type": "application/json", "Set-Cookie": "who=1; Path=/"], body: Data(body.utf8)) }
    private static let visitor = #"{"responseContext":{"visitorData":"v1"}}"#

    @Test func itAsksWithoutCookiesOrAWordOnWhoAsks() async throws {
        let web = try await Loopback { r in
            Self.says(r.path.contains("visitor_id") ? Self.visitor : #"{"playabilityStatus":{"status":"OK"},"streamingData":{"expiresInSeconds":"21540","hlsManifestUrl":"https://t.example/a.m3u8"}}"#)
        }
        let now = Date(timeIntervalSince1970: 1_000_000), yt = YouTubeTrailers(base: web.origin) { now }
        let a = try await yt.address(of: "abc")
        #expect(a == TrailerAddress(id: "abc", url: URL(string: "https://t.example/a.m3u8")!, until: now.addingTimeInterval(21240)))
        _ = try await yt.address(of: "def")
        // Its number once, then a question for each.
        #expect(web.requests.map { $0.path.contains("visitor_id") } == [true, false, false])
        for r in web.requests {
            #expect(r.headers["cookie"] == nil && r.headers["authorization"] == nil && r.headers["referer"] == nil)
            let all = (r.headers.map { "\($0.key): \($0.value)" } + [r.path, r.body]).joined(separator: "\n").lowercased()
            for word in ["harbor", "stremio", "darwin", "cfnetwork", Locale.current.identifier.lowercased()] { #expect(!all.contains(word), "\(word)") }
        }
    }

    /// Refused twice is a failure, not a trailer that is there for nobody: that would be kept for an hour.
    @Test func aNumberThatIsNoLongerTakenIsRenewedOnce() async throws {
        let web = try await Loopback { r in Self.says(r.path.contains("visitor_id") ? Self.visitor : #"{"playabilityStatus":{"status":"LOGIN_REQUIRED"}}"#) }
        await #expect(throws: (any Error).self) { try await YouTubeTrailers(base: web.origin).address(of: "abc") }
        #expect(web.requests.count { $0.path.contains("visitor_id") } == 2)
        #expect(web.requests.count { $0.path.contains("/player") } == 2)
    }

    @Test func oneThatIsNotShownHereIsNone() async throws {
        let web = try await Loopback { r in Self.says(r.path.contains("visitor_id") ? Self.visitor : #"{"playabilityStatus":{"status":"UNPLAYABLE"}}"#) }
        #expect(try await YouTubeTrailers(base: web.origin).address(of: "abc") == nil)
        #expect(web.requests.count == 2)
    }

    @Test func anAnswerWithoutAPictureIsAFailure() async throws {
        let web = try await Loopback { r in Self.says(r.path.contains("visitor_id") ? Self.visitor : #"{"playabilityStatus":{"status":"OK"},"streamingData":{}}"#) }
        await #expect(throws: (any Error).self) { try await YouTubeTrailers(base: web.origin).address(of: "abc") }
    }
}

@MainActor
struct TrailerStageTests {
    private let spot = TrailerStage.Spot(place: UUID(), title: "tt1")

    /// The button was pressed before the page came to rest, and both wait for the same trailer.
    @Test func theOneAskedForKeepsTheOneBehindThePictureFromStarting() async {
        let shelf = Reels(["a": "https://t.example/a"], takes: .milliseconds(150)), book = TrailerBook(shelf), stage = TrailerStage(book: book)
        let button = Task { _ = await book.address(["a"]); stage.drop() }
        for _ in 0..<6000 where await shelf.asked.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        // It ends by itself: nothing ends its task here, as a page that is covered would a moment later.
        await stage.play(in: spot, after: .zero, loud: false) { ["a"] }
        await button.value
        #expect(stage.spot == nil && stage.player == nil && !stage.seen)
        #expect(await shelf.asked == ["a"])
        // Nor while the one asked for is still open.
        await stage.play(in: spot, after: .zero, loud: false) { ["a"] }
        #expect(stage.spot == nil && stage.player == nil)
    }

    /// The big picture stands still for as long as one may still come, and no longer.
    @Test func oneOnItsWayIsWaitedFor() async {
        let shelf = Reels(["a": nil], held: true), stage = TrailerStage(book: TrailerBook(shelf, limit: .seconds(60)))
        let play = Task { await stage.play(in: spot, after: .zero, loud: false) { ["a"] } }
        for _ in 0..<6000 where await shelf.asked.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(stage.awaited == spot)
        await shelf.answers()
        await play.value
        #expect(stage.awaited == nil && !stage.seen)
        stage.saw("tt1")
        await stage.play(in: spot, after: .zero, loud: false) { ["a"] }
        #expect(stage.awaited == nil)
        // It comes round again.
        stage.again("tt1")
        #expect(stage.ended.isEmpty)
    }

    /// Addons are asked one after another, and one of them can take most of a minute.
    @Test func aSlowAddonIsNotWaitedForOnceThereAreSome() async {
        let t = TitleRef(id: "tt1", type: "movie", name: "One"), never: @MainActor () async throws -> Meta = { try await Task.sleep(for: .seconds(600)); return Meta(id: "tt1", type: "movie", name: "One") }
        let got = await TrailerFinder.gather(t, nil, addonFirst: false, patience: .milliseconds(20), videos: { _ in ["a", "b"] }, told: never)
        #expect(got.ids == ["a", "b"] && got.keeps)
        // One that fails takes nothing from the others.
        let failed = await TrailerFinder.gather(t, nil, addonFirst: false, patience: .seconds(60), videos: { _ in ["a"] }) { throw URLError(.timedOut) }
        #expect(failed.ids == ["a"] && failed.keeps)
        let none = await TrailerFinder.gather(t, nil, addonFirst: false, patience: .seconds(60), videos: { _ in [] }) { throw URLError(.timedOut) }
        #expect(none.ids.isEmpty && !none.keeps && none.failed)
        // Known to TMDB only by the number the addon has for it.
        let found = await TrailerFinder.gather(TitleRef(id: "kitsu:1", type: "series", name: "One"), nil, addonFirst: false, patience: .seconds(60), videos: { $0.id == "tt9" ? ["c"] : [] }) { Meta(id: "tt9", type: "series", name: "One") }
        #expect(found.ids == ["c"])
    }

    @Test func oneSeenToItsEndInThePlayerIsNotPlayedAgainBehindItsPage() async {
        let stage = TrailerStage(book: TrailerBook(Reels(["a": "https://t.example/a"])))
        stage.saw("tt1")
        var asked = false
        await stage.play(in: spot, after: .zero, loud: false) { asked = true; return ["a"] }
        #expect(!asked && stage.ended == ["tt1"])
    }

    /// A menu keeps its place for one until it is known that there is none, which is true for that age alone.
    @Test func aMenuKnowsWhatWasFoundForThisAge() async {
        let app = AppModel(), stage = TrailerStage(), t = TitleRef(id: "tt1", type: "movie", name: "One")
        func child(_ age: Int) -> Profile { Profile(syncId: "t_kid", name: "Kid", color: "#60a5fa", isPrimary: false, kid: true, age: age) }
        // Whose age a title is for can't be asked without a key.
        app.active = child(7)
        #expect(stage.known(t, app) == nil)
        for _ in 0..<1500 where stage.known(t, app) == nil { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(stage.known(t, app) == [])
        app.active = child(12)
        #expect(stage.known(t, app) == nil)
    }

    /// None is what was found with that TMDB key: one added, replaced or removed asks again.
    @Test func aMenuAsksAnewWithAnotherKey() async {
        let app = AppModel(), stage = TrailerStage(), t = TitleRef(id: "tt1", type: "movie", name: "One")
        app.active = Profile(syncId: "t_\(UUID().uuidString)", name: "Kid", color: "#60a5fa", isPrimary: false, kid: true, age: 7)
        for typed in [nil, "one", "two", nil] {
            app.center.keys["tmdbKey"] = typed.map { KeyState(own: true, value: $0, primaryHas: false) }
            #expect(stage.known(t, app) == nil)
            for _ in 0..<1500 where stage.known(t, app) == nil { try? await Task.sleep(for: .milliseconds(20)) }
            #expect(stage.known(t, app) == [])
        }
    }

    /// What the sign was pressed to is one profile's, and gives way to a new choice in Settings.
    @Test func theSignIsForgottenWithTheChoiceAndTheProfile() {
        let app = AppModel(), stage = TrailerStage.shared, way = Way(), before = app.active
        defer { app.active = before; stage.forget() }
        app.active = Profile(syncId: "t_\(UUID().uuidString)", name: "A", color: "#60a5fa", isPrimary: true)
        stage.sound(true)
        #expect(stage.loud == true)
        TrailerChoice.shared.set(.muted, app)
        #expect(stage.loud == nil)
        stage.sound(true)
        app.trailer = TrailerRequest(title: TitleRef(id: "tt1", type: "movie", name: "One"), ids: ["a"])
        way.app = app
        way.startOver()
        #expect(stage.loud == nil && app.trailer == nil)
    }
}

@MainActor @Suite(.timeLimit(.minutes(1)))
struct TrailerPressTests {
    private func who(_ name: String) -> Profile { Profile(syncId: "t_\(UUID().uuidString)", name: name, color: "#60a5fa", isPrimary: name == "A") }

    /// Pressed on a page or in a menu, and `then` this happens while an address is looked for, which is found or not.
    private func pressed(found: Bool, menu: Bool = false, by p: Profile? = nil, _ then: (AppModel, UIView) async -> Void) async -> AppModel {
        let shelf = Reels(found ? ["a": "file:///nothing/a.m3u8"] : [:], held: true), player = TrailerPlayer(book: TrailerBook(shelf, limit: .seconds(60)))
        let app = AppModel(), window = UIWindow(), button = UIView()
        app.active = p ?? who("A")
        app.go(.main)
        while app.phase != .main, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        window.addSubview(button)
        async let over: Void = player.press(TitleRef(id: "tt1", type: "movie", name: "One"), on: "tt1", from: menu ? nil : button, app) { ["a"] }
        for await _ in shelf.asks { break }
        await then(app, button)
        await shelf.answers()
        await over
        return app
    }

    @Test(arguments: [true, false]) func whoeverStaysIsTold(menu: Bool) async {
        #expect(await pressed(found: false, menu: menu) { _, _ in }.desk.question != nil)
    }

    /// A press in a menu has no button that would be gone: what stands in the place of the tabs is asked for itself.
    @Test(arguments: [true, false]) func nothingOpensOverWhatStandsInTheTabsPlace(found: Bool) async {
        let left = await pressed(found: found, menu: true) { app, _ in
            app.switchProfile()
            while app.phase == .main, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        }
        #expect(left.phase == .who && left.trailer == nil && left.desk.question == nil)
        let asked = await pressed(found: found, menu: true) { app, _ in app.center.asksParent = true }
        #expect(asked.trailer == nil && asked.desk.question == nil)
        let kid = Profile(syncId: "t_\(UUID().uuidString)", name: "Limited", color: "#60a5fa", isPrimary: false, kid: true, curfewMinutes: 30)
        let over = await pressed(found: found, menu: true, by: kid) { app, _ in
            #expect(!app.liesUnder)
            app.store.set(CurfewRecord(day: CurfewCount.today(), seconds: 1800, unlocked: false).write(), for: "curfew.\(kid.syncId)")
        }
        #expect(over.phase == .main && over.trailer == nil && over.desk.question == nil)
    }

    /// The lookup is still out.
    @Test func theNoteGoesAsSoonAsWhoeverPressedHasGoneOn() async {
        var said = false, still = true
        _ = await pressed(found: false, menu: true) { app, _ in
            while app.saying == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            said = app.saying != nil
            app.active = who("B")
            for _ in 0..<1500 where app.saying != nil { try? await Task.sleep(for: .milliseconds(20)) }
            still = app.saying != nil
        }
        #expect(said && !still)
    }

    @Test func aPressInAMenuShowsThatItIsLooking() async {
        var said: String?
        let app = await pressed(found: false, menu: true) { app, _ in
            while app.saying == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            said = app.saying?.text
        }
        #expect(said == tr("Loading trailer"))
        while app.saying != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(app.saying == nil)
    }

    @Test(arguments: [true, false]) func whoeverHasGoneOnIsLeftAlone(found: Bool) async {
        let gone = await pressed(found: found) { _, button in button.removeFromSuperview() }
        #expect(gone.trailer == nil && gone.desk.question == nil)
        let other = await pressed(found: found) { app, _ in app.active = who("B") }
        #expect(other.trailer == nil && other.desk.question == nil)
        var s = AddonStream(addonId: "test", addonName: "Test")
        s.url = "file:///nothing.mkv"; s.title = "Two 1080p"
        let source = ScoredStream(parsed: StreamParser.parse(s), score: 0, reasons: [], tier: .rough)
        let film = await pressed(found: found) { app, _ in app.play(source, for: SourcesRequest(title: TitleRef(id: "tt2", type: "movie", name: "Two"), videoId: "tt2"), meta: nil, others: []) }
        #expect(film.playback != nil)
        #expect(film.trailer == nil && film.desk.question == nil)
        film.closePlayer()
    }

    @MainActor private final class Page { var up = true }

    /// Its address leads to nothing, and another one takes its time.
    @Test func itIsLetGoOfWhileAnotherAddressIsLookedFor() async throws {
        let first = TrailerAddress(id: "a", url: try #require(URL(string: "file:///nothing/a.m3u8")), until: .distantFuture)
        let shelf = Reels(["a": nil], held: true), player = TrailerPlayer(book: TrailerBook(shelf, limit: .seconds(60))), film = AVPlayer(playerItem: AVPlayerItem(url: first.url))
        let page = Page()
        async let failed = player.fails(film, first, ["a"], on: "tt1", Patience(first: .milliseconds(50))) { page.up }
        for await _ in shelf.asks { break }
        page.up = false
        #expect(await !failed)
        await shelf.answers()
    }

    /// An address takes the question and never says a word: there is no other, or it is no better, and had as long.
    @Test(arguments: [false, true]) func itSaysSoWhereNoAddressAnswers(another: Bool) async throws {
        let server = try await SlowFilm(.init(mute: true)), first = TrailerAddress(id: "a", url: try #require(URL(string: server.address)), until: .distantFuture)
        let player = TrailerPlayer(book: TrailerBook(Reels(["a": another ? server.address : nil]), limit: .seconds(60))), film = AVPlayer(playerItem: AVPlayerItem(url: first.url)), from = ContinuousClock.now
        film.play()
        #expect(await player.fails(film, first, ["a"], on: "tt1", Patience(first: .milliseconds(400))) { true })
        #expect(ContinuousClock.now - from > .milliseconds(another ? 800 : 400))
    }

    @Test func aTrailerThatStandsStillIsWaitedForOnlySoLong() {
        let from = ContinuousClock.now
        func at(_ s: Double) -> ContinuousClock.Instant { from + .seconds(s) }
        // Ready alone is no picture: it has to move.
        var w = Patience()
        _ = w.goesOn(at: 0, held: false, at(0))
        #expect(!w.isOver(at(9)) && w.isOver(at(11)) && !w.begun)
        // Midway it has longer, and moving on starts it over.
        #expect(w.goesOn(at: 4, held: false, at(11)) && w.begun)
        #expect(!w.goesOn(at: 4, held: false, at(25)) && !w.isOver(at(25)) && w.isOver(at(27)))
        // Whoever has paused it may take their time.
        #expect(w.goesOn(at: 4, held: true, at(500)) && !w.isOver(at(510)))
    }
}

@MainActor
struct TrailerLeaveTests {
    @Test func oneStartsByItselfOnlyWhereNothingSpeaksAgainstIt() {
        let free = TrailerLeave()
        #expect(free.given)
        for stop in [\TrailerLeave.still, \.spoken, \.saving, \.calling, \.film] {
            var l = free
            l[keyPath: stop] = true
            #expect(!l.given)
        }
        #expect(!TrailerLeave(mode: .off).given && !TrailerLeave(rests: false).given && !TrailerLeave(net: .none).given)
        #expect(!TrailerLeave(net: .mobile).given && TrailerLeave(net: .mobile, mobile: true).given)
        #expect(!TrailerLeave(net: .mobile, mobile: true, spent: true).given && TrailerLeave(spent: true).given)
    }

    @Test func eachProfileHasItsOwnChoice() {
        let app = AppModel(), choice = TrailerChoice.shared, before = app.active
        defer { app.active = before }
        let a = Profile(syncId: "t_\(UUID().uuidString)", name: "A", color: "#60a5fa", isPrimary: true), b = Profile(syncId: "t_\(UUID().uuidString)", name: "B", color: "#60a5fa", isPrimary: false)
        app.active = a
        #expect(choice.mode(app) == .muted && !choice.mobile(app))
        choice.set(.sound, app); choice.set(mobile: true, app)
        app.active = b
        #expect(choice.mode(app) == .muted && !choice.mobile(app))
        choice.set(.off, app)
        app.active = a
        #expect(choice.mode(app) == .sound && choice.mobile(app))
    }

    @Test func aChildIsNeverSentToYouTube() async {
        let app = AppModel(), before = app.active
        defer { app.active = before }
        app.active = Profile(syncId: "t_\(UUID().uuidString)", name: "A", color: "#60a5fa", isPrimary: true)
        app.noTrailer(["x"])
        #expect(app.desk.question?.action != nil)
        app.active = Profile(syncId: "t_\(UUID().uuidString)", name: "B", color: "#60a5fa", isPrimary: false, kid: true)
        app.noTrailer(["x"])
        #expect(app.desk.question?.action == nil)
        // Whose age a title is for can't be asked: it has no trailers.
        #expect(await TrailerFinder(app: app).candidates(TitleRef(id: "tt1", type: "movie", name: "One")) == [])
    }

    @Test func theBigPictureWaitsForItsTrailer() {
        #expect(HeroTurning(count: 5).goes && !HeroTurning(count: 5, plays: true).goes)
    }

    @Test func blackBarsAreMeasuredAndCutOff() {
        func lines(bar: Int, of n: Int = 90) -> [UInt8] { (0..<n).map { $0 < bar || $0 >= n - bar ? 16 : 180 } }
        #expect(BlackBars.zoom(BlackBars.share(lines(bar: 0))) == 1)
        // A film of 2.39:1 in a picture of 16:9.
        let wide = BlackBars.zoom(BlackBars.share(lines(bar: 12)))
        #expect(wide > 1.36 && wide < 1.42)
        // A subtitle's or a sign's bar on one side only is none.
        #expect(BlackBars.share((0..<90).map { $0 < 12 ? 16 : 180 }) == 0)
        #expect(BlackBars.share([UInt8](repeating: 20, count: 90)) == nil)
        #expect(BlackBars.share(lines(bar: 40)) == nil)
    }
}
