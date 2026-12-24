import Foundation
import HarborKit
import LocalAuthentication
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
}

@MainActor
struct ProfileTests {
    private let app = AppModel()
    private let me = Profile(syncId: "t_\(UUID().uuidString)", name: "Me", color: "#60a5fa", isPrimary: true)
    private let child = Profile(syncId: "t_\(UUID().uuidString)", name: "Child", color: "#60a5fa", isPrimary: false, kid: true)
    private let keys = FaceMemory()

    private func door(looks: Bool = true) -> FaceDoor { FaceDoor(keys: keys) { looks ? LAContext() : nil } }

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
        door.allow(app, me)
        #expect(door.isOn(app, me))
        #expect(await door.opens(app, me))
    }

    @Test func withoutAPinThereIsNothingToStandInFor() {
        #expect(!door().allow(app, me))
        #expect(keys.kept.isEmpty)
    }

    @Test func anUnknownFaceOpensNothing() async {
        app.pins.set(me.syncId, "1234")
        let door = door(looks: false)
        door.allow(app, me)
        #expect(await !door.opens(app, me))
        #expect(door.isOn(app, me))
    }

    @Test func anotherFaceEnrolledTakesItAway() async {
        app.pins.set(me.syncId, "1234")
        let door = door()
        door.allow(app, me)
        keys.known.withLock { $0 = false }
        #expect(await !door.opens(app, me))
        #expect(!door.isOn(app, me))
        #expect(keys.kept.isEmpty)
    }

    @Test func aChangedPinTakesItAway() async {
        app.pins.set(me.syncId, "1234")
        app.takeProfiles([me])
        let door = door()
        door.allow(app, me)
        app.pins.set(me.syncId, "4321")
        #expect(!door.isOn(app, me))
        #expect(await !door.opens(app, me))
        door.settle(app, signedIn: true)
        #expect(keys.kept.isEmpty)
    }

    @Test func aDeletedProfileAndASignOutTakeItAway() {
        for p in [me, child] { app.pins.set(p.syncId, "1234") }
        app.takeProfiles([me, child])
        let door = door()
        door.allow(app, me)
        door.allow(app, child)
        door.settle(app, signedIn: true)
        #expect(keys.kept.count == 2)
        app.takeProfiles([me])
        door.settle(app, signedIn: true)
        #expect(Set(keys.kept.keys) == [me.syncId])
        door.settle(app, signedIn: false)
        #expect(keys.kept.isEmpty)
    }

    @Test func noFaceWhileThePinWaits() async {
        app.pins.set(me.syncId, "1234")
        let door = door()
        door.allow(app, me)
        for _ in 0..<5 { _ = app.provePin(me, "0000") }
        #expect(await !door.opens(app, me))
    }

    @Test func whatIsKeptSaysNothingOfThePin() {
        let pin = app.pins.set(me.syncId, "1234")
        door().allow(app, me)
        #expect(keys.kept == [me.syncId: pin.t])
    }

    @Test func aChildsIsItsParents() {
        app.pins.set(PinStore.parent(child.syncId), "1234")
        door().allow(app, child)
        #expect(Array(keys.kept.keys) == [PinStore.parent(child.syncId)])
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

    // MARK: Signing out

    @Test func signingOutHidesEverything() async {
        app.takeProfiles([me, child])
        app.enter(me)
        await app.signOut(.deleted)
        #expect(app.profiles.isEmpty && app.active == nil && app.home.isEmpty && app.browse == nil)
        #expect(app.gate != nil)
    }
}
