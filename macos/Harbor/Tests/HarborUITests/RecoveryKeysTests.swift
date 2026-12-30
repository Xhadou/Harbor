import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

/// A new recovery key takes the old one's place at once, so it is never lost sight of. Run on the Mac and on the phone.
@MainActor
struct RecoveryKeysTests {
    @Test func aKeyIsShownThoughThePageThatAskedForItIsGone() async throws {
        let store = MemoryStore(), keys = RecoveryKeys(store: store) { "ann" }, (gate, open) = AsyncStream.makeStream(of: Void.self), made = Locked(0)
        func later(_ seal: String) -> RecoveryKeys { let k = RecoveryKeys(store: store) { "ann" }; k.seal = seal; return k }
        keys.seal = "old"
        let work: (@escaping @Sendable (String) async -> Void) async throws -> String? = { sends in
            made.withLock { $0 += 1 }
            await sends("new")
            for await _ in gate {}
            return "KEY"
        }
        let page = Task { try await keys.make(work) }
        while store.string("recoverySeals") == nil { try await Task.sleep(for: .milliseconds(2)) }
        // Written down before the service has it: the app may end here.
        #expect(later("new").unsaved)
        #expect(!keys.unsaved, "the old one still counts")
        page.cancel()
        // Asked for again on the page opened anew, it is the same one.
        let again = Task { try await keys.make(work) }
        try await Task.sleep(for: .milliseconds(20))
        open.finish()
        #expect(try await again.value)
        #expect(keys.fresh == "KEY" && made.withLock { $0 } == 1)
        keys.seal = "new"
        #expect(keys.unsaved && !store.keys.contains { store.string($0)?.contains("KEY") == true })
        // One made on another device since is the good one, and nothing here talks anybody into replacing it.
        #expect(!later("theirs").unsaved)
        keys.saved()
        #expect(keys.fresh == nil && !keys.unsaved && !later("new").unsaved)
    }

    @Test func aKeyIsNeverShownToAnotherAccount() async throws {
        let who = Locked("ann"), keys = RecoveryKeys(store: MemoryStore()) { who.withLock { $0 } }
        #expect(try await !keys.make { _ in nil })
        await #expect(throws: Unreached.self) { try await keys.make { _ in throw Unreached() } }
        #expect(try await keys.make { _ in who.withLock { $0 = "ben" }; return "KEY" })
        #expect(keys.fresh == nil)
        who.withLock { $0 = "ann" }
        #expect(keys.fresh == "KEY")
    }

    private struct Unreached: Error {}
}

extension Households {
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct LostRecoveryKeyTests {
        /// The connection goes for good right after the account took the key: nobody can be shown it, so another is offered.
        @Test func aKeyNobodySawIsMadeAnew() async throws {
            let house = Household(), cloud = house.cloud, web = try await house.serve(), app = try await house.app(web, on: house.me), keys = app.extras.recoveryKeys, gone = Locked(false)
            cloud.withLock {
                $0.also = { r in
                    if r.path.hasSuffix("/sync/v1/push"), let w = (try? JSON(parsing: r.body))?["writes"]?[0], w["key"]?.text == "account:vaultkeys", !gone.withLock({ $0 }) {
                        gone.withLock { $0 = true }
                        cloud.withLock { $0.docs["account:vaultkeys"] = (1, w["value"] ?? .null) }
                    }
                    return gone.withLock { $0 } ? .text("{}", status: 503) : nil
                }
            }
            await app.newRecoveryKey()
            #expect(keys.fresh == nil && app.center.note?.bad == true && cloud.withLock { $0.docs["account:vaultkeys"] } != nil)
            cloud.withLock { $0.also = { _ in nil } }
            await app.refreshAccount()
            #expect(keys.unsaved)
            await app.newRecoveryKey()
            let code = try #require(keys.fresh), other = try await house.tv(web)
            #expect(keys.unsaved)
            #expect(await other.vault.unlockWithRecovery(code))
            keys.saved()
            #expect(!keys.unsaved)
            withExtendedLifetime(web) {}
        }
    }
}
