import Foundation
@testable import HarborKit
@testable import HarborUI
import LocalAuthentication
import Testing

/// Touch ID in place of a PIN, as this Mac keeps it.
@MainActor
struct FingerTests {
    private let place = "t_\(UUID().uuidString)"

    private func notes(_ fingers: String?) throws -> FingerNotes {
        let d = try #require(UserDefaults(suiteName: place)), mark = fingers.map { Data($0.utf8) }
        return FingerNotes(notes: d, mark: { _ in mark })
    }

    private func gone() { UserDefaults.standard.removePersistentDomain(forName: place) }

    @Test func theFingersItKnewOpenAndOthersDont() throws {
        defer { gone() }
        #expect(try notes("one").keep("me", 7))
        #expect(try notes("one").kept == ["me": 7])
        #expect(try notes("one").open("me", with: LAContext()) == 7)
        // Another finger enrolled since, or none left.
        #expect(try notes("one two").open("me", with: LAContext()) == nil)
        #expect(try notes(nil).open("me", with: LAContext()) == nil)
        #expect(try notes("one").open("other", with: LAContext()) == nil)
    }

    @Test func aMacWithoutFingersKeepsNothing() throws {
        defer { gone() }
        #expect(try !notes(nil).keep("me", 7))
        #expect(try notes(nil).kept.isEmpty)
    }

    @Test func whatIsDroppedIsGoneWithItsMark() throws {
        defer { gone() }
        let n = try notes("one")
        #expect(n.keep("me", 7) && n.keep("other", 8))
        n.drop("me")
        #expect(n.kept == ["other": 8] && n.open("me", with: LAContext()) == nil)
        n.clear()
        #expect(n.kept.isEmpty && n.open("other", with: LAContext()) == nil)
    }

    @Test func theDoorNeedsThePinItWasAllowedWith() async throws {
        defer { gone() }
        let h = Household()
        // Its own stores: the usual ones are the keychain of the person at this Mac.
        let app = AppModel(environment: ["HARBOR_SERVICE_URL": "http://127.0.0.1:9", "HARBOR_DEV_OUTSIDE": "http://127.0.0.1:9"], store: MemoryStore(), secrets: MemoryStore())
        let door = FaceDoor(keys: try notes("one")) { _ in true }
        app.pins.set(h.me.syncId, "1234")
        #expect(await !door.opens(app, h.me))
        #expect(door.allow(app, h.me, typed: door.stamp(app, h.me)))
        #expect(await door.opens(app, h.me))
        app.pins.set(h.me.syncId, "4321")
        #expect(!door.isOn(app, h.me))
        #expect(await !door.opens(app, h.me))
        // A child's PIN is its parent's.
        app.pins.set(h.child.syncId, "1234")
        #expect(!door.allow(app, h.child, typed: 1))
    }

    #if os(macOS)
    /// macOS calls a request off where its mark isn't laid out yet, some tens of milliseconds after it was made.
    @Test func aRequestTheSystemDropsAtOnceIsMadeAgain() {
        #expect(FingerPane.asksAgain(after: .milliseconds(40), tries: 0))
        #expect(FingerPane.asksAgain(after: .milliseconds(40), tries: 2))
        // Not for ever, and not one that stood and waited: wrong fingers and a lid going down come later.
        #expect(!FingerPane.asksAgain(after: .milliseconds(40), tries: 3))
        #expect(!FingerPane.asksAgain(after: .seconds(4), tries: 0))
    }
    #endif
}
