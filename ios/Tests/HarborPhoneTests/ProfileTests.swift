import Foundation
@testable import HarborKit
import LocalAuthentication
import SwiftUI
import Synchronization
import Testing
@testable import HarborPhone

/// The keychain's part, in memory. `known`: the phone still has the faces it had.
private final class FaceMemory: FaceKeys {
    private let all = Mutex<[String: Int]>([:])
    let known = Mutex(true)
    var kept: [String: Int] { all.withLock { $0 } }
    func keep(_ id: String, _ stamp: Int) -> Bool { all.withLock { $0[id] = stamp }; return true }
    func open(_ id: String, with face: LAContext) -> Int? { known.withLock { $0 } ? kept[id] : nil }
    func drop(_ id: String) { all.withLock { $0[id] = nil } }
    func clear() { all.withLock { $0 = [:] } }
}

/// One after another: there is one film, and one place that holds it.
@MainActor
@Suite(.serialized)
struct ProfileTests {
    /// Its own: who was on last is kept there, and every suite that goes into a profile writes it in the shared one.
    private let app = AppModel(store: MemoryStore())
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true)
    private let child = Profile(syncId: "t_\(UUID().uuidString)", name: "Child", color: "#60a5fa", isPrimary: false, kid: true)
    private let keys = FaceMemory()

    /// The dots for it stand only where a pick can be seen.
    @Test func aColourIsOfferedOnlyWhereItShows() {
        func drawn(_ part: CGFloat) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 60, height: 60)).image { $0.cgContext.setFillColor(UIColor.gray.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 60, height: 60 * part)) }
        }
        #expect(Face.showsColour(me))
        #expect(!Face.letsThrough(drawn(1)) && Face.letsThrough(drawn(0.7)))
        var linked = me
        linked.avatar = "https://pictures.example/me.jpg"
        #expect(!Face.showsColour(linked))
    }

    private func door(looks: Bool = true) -> FaceDoor { FaceDoor(keys: keys) { _ in looks } }
    @discardableResult private func allow(_ door: FaceDoor, _ p: Profile) -> Bool { door.allow(app, p, typed: door.stamp(app, p)) }

    // MARK: PINs

    @Test func wrongTriesMakeThePinWait() {
        app.pins.set(me.syncId, "1234")
        for _ in 0..<4 { #expect(app.provePin(me, "0000") == .wrong) }
        guard case .wait(let ms) = app.provePin(me, "0000") else { Issue.record("no wait"); return }
        #expect(ms > 25_000)
        // Nor does the right one open while it lasts.
        guard case .wait = app.provePin(me, "1234") else { Issue.record("opened in the wait"); return }
        #expect(app.pinWaitMs(me) > 0)
    }

    @Test func aRightPinForgetsTheWrongOnes() {
        app.pins.set(me.syncId, "1234")
        for _ in 0..<4 { _ = app.provePin(me, "0000") }
        #expect(app.provePin(me, "1234") == .right)
        #expect(app.provePin(me, "0000") == .wrong)
    }

    // MARK: Face ID

    @Test func aFaceOpensOnlyWhatItWasAllowedTo() async {
        app.pins.set(me.syncId, "1234")
        let door = door()
        #expect(!door.isOn(app, me))
        #expect(await !door.opens(app, me))
        allow(door, me)
        #expect(door.isOn(app, me))
        #expect(await door.opens(app, me))
    }

    @Test func withoutAPinThereIsNothingToStandInFor() {
        #expect(!allow(door(), me))
        #expect(keys.kept.isEmpty)
    }

    @Test func anUnknownFaceOpensNothing() async {
        app.pins.set(me.syncId, "1234")
        let door = door(looks: false)
        allow(door, me)
        #expect(await !door.opens(app, me))
        #expect(door.isOn(app, me))
    }

    @Test func anotherFaceEnrolledTakesItAway() async {
        app.pins.set(me.syncId, "1234")
        let door = door()
        allow(door, me)
        keys.known.withLock { $0 = false }
        #expect(await !door.opens(app, me))
        #expect(!door.isOn(app, me))
        #expect(keys.kept.isEmpty)
    }

    @Test func aChangedPinTakesItAway() async {
        app.pins.set(me.syncId, "1234")
        app.takeProfiles([me])
        let door = door()
        allow(door, me)
        app.pins.set(me.syncId, "4321")
        #expect(!door.isOn(app, me))
        #expect(await !door.opens(app, me))
        door.settle(app, signedIn: true)
        #expect(keys.kept.isEmpty)
    }

    @Test func aDeletedProfileAndASignOutTakeItAway() {
        let other = Profile(syncId: "t_\(UUID().uuidString)", name: "Other", color: "#60a5fa", isPrimary: false)
        for p in [me, other] { app.pins.set(p.syncId, "1234") }
        app.takeProfiles([me, other])
        let door = door()
        allow(door, me)
        allow(door, other)
        door.settle(app, signedIn: true)
        #expect(keys.kept.count == 2)
        app.takeProfiles([me])
        door.settle(app, signedIn: true)
        #expect(Set(keys.kept.keys) == [me.syncId])
        // Also one the door itself knows nothing of.
        _ = keys.keep("t_gone", 1)
        door.settle(app, signedIn: false)
        #expect(keys.kept.isEmpty && door.kept.isEmpty)
    }

    /// Another device set a new PIN between the old one being typed here and the offer being taken up.
    @Test func aPinChangedBeforeTheOfferIsTakenUpAllowsNothing() async {
        app.pins.set(me.syncId, "1234")
        let door = door(), typed = door.stamp(app, me)
        app.pins.set(me.syncId, "4321")
        #expect(!door.allow(app, me, typed: typed))
        #expect(keys.kept.isEmpty && !door.isOn(app, me))
        #expect(await !door.opens(app, me))
        app.pins.clear(me.syncId)
        #expect(!door.allow(app, me, typed: typed))
    }

    /// Kept beside the keychain, which may say nothing without a face: which profiles have one, and since when.
    @Test func whoHasOneIsKnownWithoutTheKeychain() throws {
        let place = "t_\(UUID().uuidString)", names = try #require(UserDefaults(suiteName: place))
        defer { names.removePersistentDomain(forName: place) }
        names.set(["t_one": 7, "t_two": 8], forKey: "facePins")
        #expect(FaceKeychain(names: names).kept == ["t_one": 7, "t_two": 8])
        FaceKeychain(names: names).drop("t_one")
        #expect(FaceKeychain(names: names).kept == ["t_two": 8])
        FaceKeychain(names: names).clear()
        #expect(FaceKeychain(names: names).kept.isEmpty)
    }

    @Test func theOfferComesOnceAndLeavesNothingBehind() {
        app.pins.set(me.syncId, "1234")
        app.takeProfiles([me])
        let door = door()
        #expect(door.asksFirst(app, me))
        #expect(!door.asksFirst(app, me))
        door.settle(app, signedIn: true)
        #expect(!door.asksFirst(app, me))
        door.settle(app, signedIn: false)
        #expect(app.store.string("faceAsked") == nil)
    }

    @Test func noFaceWhileThePinWaits() async {
        app.pins.set(me.syncId, "1234")
        let door = door()
        allow(door, me)
        for _ in 0..<5 { _ = app.provePin(me, "0000") }
        #expect(await !door.opens(app, me))
    }

    @Test func whatIsKeptSaysNothingOfThePin() {
        let pin = app.pins.set(me.syncId, "1234")
        allow(door(), me)
        #expect(keys.kept == [me.syncId: pin.t])
    }

    /// A child's PIN is its parent's, and that one is typed.
    @Test func aFaceNeverStandsInForAParentsPin() async {
        app.pins.set(PinStore.parent(child.syncId), "1234")
        app.pins.set(child.syncId, "1234")
        let door = door()
        #expect(door.stamp(app, child) == nil && !allow(door, child))
        #expect(!door.isOn(app, child))
        #expect(await !door.opens(app, child))
        #expect(keys.kept.isEmpty)
    }

    @Test func switchingBackFromEitherProfileReturnsToTheList() async {
        let locked = Profile(syncId: "t_\(UUID().uuidString)", name: "Locked", color: "#60a5fa", isPrimary: false)
        app.takeProfiles([me, locked])
        app.pins.set(locked.syncId, "1234")
        app.go(.who)
        await until { app.phase == .who }

        app.choose(me)
        await until { app.phase == .main }
        #expect(app.phase == .main && app.active?.syncId == me.syncId)
        app.switchProfile()
        await until { app.phase == .who }
        #expect(app.phase == .who)

        app.choose(locked)
        await until { app.phase == .pin(locked) }
        #expect(app.phase == .pin(locked))
        app.cancelPin()
        await until { app.phase == .who }
        #expect(app.phase == .who)
        app.choose(locked)
        await until { app.phase == .pin(locked) }
        #expect(app.provePin(locked, "1234") == .right)
        app.comeIn(locked)
        await until { app.phase == .main }
        #expect(app.phase == .main && app.active?.syncId == locked.syncId)
        app.switchProfile()
        await until { app.phase == .who }
        #expect(app.phase == .who && WhoOrder.front(app)?.syncId == locked.syncId)
    }

    // MARK: A child

    @Test func aChildHasNoSettingsAndNoWayOutWithoutThePin() {
        app.pins.set(PinStore.parent(child.syncId), "1234")
        app.takeProfiles([me, child])
        app.enter(child)
        app.openSettings()
        #expect(!app.canOpenSettings && !app.center.isOpen && !app.center.asksPin)
        app.switchProfile()
        #expect(app.center.asksParent)
        #expect(app.active?.syncId == child.syncId)
    }

    // MARK: A child's daily limit

    private let limited = Profile(syncId: "t_\(UUID().uuidString)", name: "Limited", color: "#60a5fa", isPrimary: false, kid: true, curfewMinutes: 30)
    private func plays(_ app: AppModel) {
        let film = AddonStream(json: .object(["name": .string("Film 1080p"), "url": .string("https://example.com/film.mkv")]))
        app.play(ScoredStream(parsed: StreamParser.parse(film), score: 0, reasons: [], tier: .rough), for: SourcesRequest(title: TitleRef(id: "tt1", type: "movie", name: "Film"), videoId: "tt1"), meta: nil, others: [])
        #expect(app.playback != nil)
    }
    private func used(_ seconds: Int, _ app: AppModel) { app.store.set(CurfewRecord(day: CurfewCount.today(), seconds: seconds, unlocked: false).write(), for: "curfew.\(limited.syncId)") }
    private func isIn(_ app: AppModel, _ kid: Profile? = nil) async {
        let kid = kid ?? limited
        app.takeProfiles([me, kid])
        app.enter(kid)
        await until { app.phase == .main }
    }
    private func until(_ so: () -> Bool) async { for _ in 0..<1500 where !so() { try? await Task.sleep(for: .milliseconds(20)) } }
    private func shown(_ app: AppModel, _ curfew: Curfew) -> Drawn { Drawn(CurfewDoor(app: app, count: curfew.count) { Color(red: 1, green: 0, blue: 0) }.environment(app), CGSize(width: 160, height: 240)) }

    /// Asked while a page is drawn: it says what is kept and writes no day.
    @Test func askingWhetherTheDayIsUsedUpOnlyReads() async {
        await isIn(app)
        let key = "curfew.\(limited.syncId)", kept = CurfewRecord(day: "2000-1-1", seconds: 5, unlocked: true).write()
        app.store.set(kept, for: key)
        #expect(!CurfewCount(app).isUp && app.store.string(key) == kept)
        used(1800, app)
        #expect(CurfewCount(app).isUp)
    }

    @Test func onlyAFilmThatIsOpenCounts() async {
        await isIn(app)
        let count = CurfewCount(app)
        count.begin(limited)
        count.tick(limited)
        #expect(count.record.seconds == 0)
        plays(app)
        count.tick(limited)
        #expect(count.record.seconds == 1 && !count.over)
        used(1799, app)
        count.tick(limited)
        #expect(count.over)
        count.unlock(limited)
        #expect(!count.over)
    }

    @Test func theLimitEndsTheFilmAndStandsOverEverything() async {
        await isIn(app)
        used(1799, app)
        var left = 0
        app.leavePlayer = { left += 1 }
        plays(app)
        app.desk.tell("A word", "")
        let curfew = Curfew(app), page = shown(app, curfew)
        #expect(await page.shows { $0.red > 1000 })
        await until { app.playback == nil }
        #expect(app.playback == nil && left == 1 && app.desk.question == nil)
        #expect(await page.shows { $0.red == 0 })
        // Whatever starts one after that ends it again.
        plays(app)
        await until { app.playback == nil }
        #expect(app.playback == nil)
    }

    /// The day as the test sets it, with a film open and a minute allowed.
    private func counts(on day: String) async -> (CurfewCount, Profile, (String, Int) -> Void) {
        var kid = limited
        kid.curfewMinutes = 1
        await isIn(app, kid)
        plays(app)
        var now = day
        let count = CurfewCount(app) { now }
        return (count, kid, { to, seconds in
            now = to
            for _ in 0..<seconds { count.tick(kid) }
        })
    }

    /// Loaf open on another day, but nothing playing: that day has no time used, and a grown-up's unlocking of the one before is over.
    @Test func aDaySeenWithNoFilmOpenCountsNothingAndEndsAnUnlocking() async {
        var kid = limited, now = "2026-12-25"
        kid.curfewMinutes = 1
        await isIn(app, kid)
        app.store.set(CurfewRecord(day: now, seconds: 60, unlocked: true).write(), for: "curfew.\(kid.syncId)")
        let count = CurfewCount(app) { now }
        count.begin(kid)
        #expect(!count.over && count.record.unlocked)
        now = "2026-12-26"
        for _ in 0..<5 { count.tick(kid) }
        #expect(!count.over && count.record.seconds == 0 && !count.record.unlocked)
        now = "2026-12-25"
        count.tick(kid)
        #expect(count.over && count.record.seconds == 60)
    }

    @Test func aClockSetBackBringsNoNewDay() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 60)
        #expect(count.over && count.record.seconds == 60)
        goes("2026-12-26", 1)
        #expect(!count.over && count.record.seconds == 1)
        goes("2026-12-25", 1)
        #expect(count.over && count.record.seconds == 61)
        // Also to one who starts again there.
        count.begin(kid)
        #expect(count.over && count.record.seconds == 61)
        // The later day goes on from what it had.
        goes("2026-12-26", 1)
        #expect(!count.over && count.record.seconds == 2)
    }

    @Test func aDayUsedUpStaysSoHoweverOftenTheClockIsSetBack() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 60)
        for _ in 0..<3 {
            goes("2026-12-24", 1)
            #expect(count.over && count.record.seconds == 60)
            goes("2026-12-25", 1)
            #expect(count.over && count.record.seconds == 60)
        }
    }

    @Test func startedAgainWithTheClockBackNothingIsTakenTwice() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 20)
        goes("2026-12-24", 1)
        #expect(count.record.seconds == 21)
        for _ in 0..<2 {
            let again = CurfewCount(app) { "2026-12-24" }
            again.begin(kid)
            #expect(again.record.seconds == 21)
        }
        goes("2026-12-25", 1)
        #expect(count.record.seconds == 21)
        // Only what came since.
        goes("2026-12-24", 1)
        #expect(count.record.seconds == 23)
    }

    /// Ten days are kept: far ones, counted before, don't push out the one just used up.
    @Test func daysCountedFarAheadDropNoneOfTheLast() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        for year in 2027...2036 { goes("\(year)-1-1", 1) }
        goes("2026-12-25", 60)
        #expect(count.over)
        goes("2026-12-26", 1)
        #expect(!count.over)
        goes("2026-12-25", 1)
        #expect(count.over && count.record.seconds == 61)
    }

    /// The same without touching the date: another time zone, where it is tomorrow already.
    @Test func anotherTimeZoneBringsNoNewDay() async throws {
        let late = Date(timeIntervalSince1970: 1_798_223_400) // 25 December 2026, 18:30 in London
        let home = CurfewCount.today(late, in: try #require(TimeZone(identifier: "Europe/London"))), east = CurfewCount.today(late, in: try #require(TimeZone(identifier: "Asia/Tokyo")))
        #expect(home == "2026-12-25" && east == "2026-12-26")
        let (count, kid, goes) = await counts(on: home)
        count.begin(kid)
        goes(home, 60)
        goes(east, 1)
        #expect(!count.over)
        goes(home, 1)
        #expect(count.over && count.record.seconds == 61)
    }

    @Test func aClockOnceYearsAheadCostsOnlyToday() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 20)
        goes("2036-1-3", 60)
        #expect(count.over)
        goes("2026-12-25", 1)
        #expect(count.over && count.record.seconds == 80)
        goes("2026-12-26", 1)
        #expect(!count.over && count.record.seconds == 1)
        goes("2036-1-3", 1)
        #expect(count.over && count.record.seconds == 60)
    }

    @Test func anUnlockingLastsItsWholeDay() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 60)
        count.unlock(kid)
        goes("2026-12-25", 90)
        #expect(!count.over && count.record.seconds == 150)
        // Also when Loaf is started again.
        let again = CurfewCount(app) { "2026-12-25" }
        again.begin(kid)
        #expect(!again.over && again.record.unlocked && again.record.seconds == 150)
    }

    @Test func anUnlockingStaysWithItsDay() async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        count.begin(kid)
        goes("2026-12-25", 60)
        count.unlock(kid)
        #expect(!count.over)
        goes("2026-12-26", 60)
        #expect(count.over)
        goes("2026-12-25", 1)
        // Over once the clock has shown another day: a grown-up is asked again.
        #expect(count.over && !count.record.unlocked && count.record.seconds == 120)
        count.unlock(kid)
        #expect(!count.over)
        // Unlocked on a day the clock has left again: nothing of it comes along.
        goes("2026-12-27", 60)
        count.unlock(kid)
        goes("2026-12-26", 1)
        #expect(count.over && !count.record.unlocked)
    }

    /// Kept before there were several days, or before it was known what an earlier one had taken along.
    @Test(arguments: ["2026-12-25|59", "2026-12-25|59|false", "2026-12-24|60|true,2026-12-25|59|false"]) func anOldValueIsRead(old: String) async {
        let (count, kid, goes) = await counts(on: "2026-12-25")
        app.store.set(old, for: "curfew.\(kid.syncId)")
        count.begin(kid)
        #expect(!count.over && count.record.seconds == 59)
        goes("2026-12-25", 1)
        #expect(count.over)
        goes("2026-12-26", 1)
        goes("2026-12-25", 1)
        #expect(count.over)
    }

    /// Another account takes over: the model before is let go with its counting.
    @Test func aCountLetGoStops() async {
        await isIn(app)
        plays(app)
        var curfew: Curfew? = Curfew(app)
        weak var count = curfew?.count
        await until { (count?.record.seconds ?? 0) > 0 }
        #expect(count != nil)
        curfew = nil
        await until { count == nil }
        #expect(count == nil)
    }

    /// Nothing is drawn here, as with Loaf out of sight.
    enum Unseen: CaseIterable { case onItsPage, inTheWindow, heardOnly }
    @Test(arguments: Unseen.allCases) func theLimitEndsAFilmWhoseAppIsOutOfSight(how: Unseen) async throws {
        await isIn(app)
        plays(app)
        var film = try #require(app.playback)
        film.url = try AwayAndBackTests.file(seconds: 200); film.source = nil; film.startMs = 20_000
        let m = FilmKeeper.shared.film(film, app)
        await until { m.state.position >= 20 }
        // Read as it closes: this profile has no account the row could come back from.
        var place = 0
        let leave = app.leavePlayer
        app.leavePlayer = { [app] in leave?(); place = app.home.continueWatching.first { $0.title.id == "tt1" }?.offsetMs ?? 0 }
        let window = m.pip
        switch how {
        case .onItsPage: break
        case .inTheWindow:
            m.player.windowChanged?(true)
            app.playingAside = true
            #expect(window.on)
        case .heardOnly:
            m.player.hear(.leaves); m.player.hear(.gone)
            await until { m.state.paused }
            m.player.play()
            await until { !m.state.paused }
            #expect(m.player.soundAlone && !m.state.paused)
        }
        used(1799, app)
        let curfew = Curfew(app)
        await until { m.closed }
        #expect(m.closed && app.playback == nil && FilmKeeper.shared.model == nil && !app.playingAside && curfew.count.over)
        #expect((20_000...40_000).contains(place))
        await until { m.state.closed }
        #expect(m.state.closed)
        if !m.closed { m.close() }
    }

    /// The film itself, as the player's page runs it: gone, with its place kept.
    @Test func theFilmThatEndsKeepsItsPlace() async throws {
        await isIn(app)
        plays(app)
        var film = try #require(app.playback)
        film.url = try AwayAndBackTests.file(seconds: 200); film.source = nil; film.startMs = 20_000
        let m = FilmKeeper.shared.film(film, app)
        await until { m.state.position >= 20 }
        #expect(m.state.position >= 20, "\(m.state.position) of \(m.state.duration ?? 0), \(String(describing: m.failure))")
        app.timeIsUp()
        #expect(m.closed && app.playback == nil && FilmKeeper.shared.model == nil)
        let left = app.home.continueWatching.first { $0.title.id == "tt1" }
        #expect((20_000...40_000).contains(left?.offsetMs ?? 0))
    }

    @Test func aLimitUsedUpStillStandsAfterARestart() async {
        used(1800, app)
        let next = AppModel(store: app.store)
        await isIn(next)
        let curfew = Curfew(next), page = shown(next, curfew)
        #expect(await page.shows { $0.red == 0 })
        plays(next)
        await until { next.playback == nil }
        #expect(next.playback == nil)
        next.enter(me)
        await until { next.phase == .main && next.active?.syncId == me.syncId }
        #expect(await page.shows { $0.red > 1000 })
    }

    // MARK: Signing out

    @Test func signingOutHidesEverything() async {
        app.takeProfiles([me, child])
        app.enter(me)
        await app.signOut(.deleted)
        #expect(app.profiles.isEmpty && app.active == nil && app.home.isEmpty && app.browse == nil)
        #expect(app.gate != nil)
    }
}
