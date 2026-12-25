import Foundation
@testable import HarborKit
import Testing
#if os(iOS)
@testable import HarborPhone
#else
@testable import HarborUI
#endif

extension Households {
    /// What another device did to the profiles meanwhile, and what it has to hear from this one. Run on the Mac and on the phone.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(3)))
    struct ElsewhereTests {
        private let house = Household()
        private var cloud: Locked<Household.Cloud> { house.cloud }

        // MARK: PINs set without a connection

        private func vault(_ tv: Household.TV) async throws -> Vault { await tv.vault.ingest(try await tv.account.state()); return tv.vault }

        /// `app` tries again at once, as when the connection is back.
        private func sends(_ app: AppModel) async throws {
            app.watching.unlocked()
            try await house.until { !app.watching.pushing && app.watching.unsent == 0 }
        }

        @Test func aPinSetWithoutAConnectionIsSentLater() async throws {
            let web = try await house.serve(), tv = try await house.tv(web), app = try await house.app(web, on: house.me), other = house.other
            app.watching.rest = { _ in try? await Task.sleep(for: .seconds(3600)) }
            cloud.withLock { $0.down = true }
            await app.setPin(other, "1234")
            #expect(app.hasPin(other) && app.watching.unsent == 1 && app.pins.owed(other.syncId) != nil)
            // It outlives a restart: what waits is kept, not only remembered.
            #expect(PinStore(store: app.store).owed(other.syncId)?.hash == pinHash("1234"))
            cloud.withLock { $0.down = false }
            try await sends(app)
            #expect(try await vault(tv).pin(other.syncId)?.hash == pinHash("1234") && app.pins.owed(other.syncId) == nil)

            // Taken off is a change like any other.
            cloud.withLock { $0.down = true }
            await app.clearPin(other)
            #expect(app.watching.unsent == 1)
            cloud.withLock { $0.down = false }
            try await sends(app)
            let now = try await vault(tv).pin(other.syncId)
            #expect(now != nil && now?.hash == nil && !app.hasPin(other))
        }

        @Test func aChildsTwoPinsAreSentLaterUnderItsOwnName() async throws {
            let web = try await house.serve(), tv = try await house.tv(web), app = try await house.app(web, on: house.me), child = house.child
            app.watching.rest = { _ in try? await Task.sleep(for: .seconds(3600)) }
            cloud.withLock { $0.down = true }
            await app.setPin(child, "1234")
            await app.setPinOpens(child, true)
            #expect(app.watching.unsent == 1)
            cloud.withLock { $0.down = false }
            try await sends(app)
            let v = try await vault(tv)
            #expect(await v.sharedParentPin(child.syncId)?.hash == pinHash("1234"))
            #expect(await v.pin(child.syncId)?.hash == pinHash("1234"))
            for p in [house.me, house.other, house.guest] { #expect(await v.pin(p.syncId) == nil) }
        }

        @Test func aNewerPinOfAnotherDeviceStays() async throws {
            let web = try await house.serve(), tv = try await house.tv(web), app = try await house.app(web, on: house.me), other = house.other
            app.watching.rest = { _ in try? await Task.sleep(for: .seconds(3600)) }
            cloud.withLock { $0.down = true }
            await app.setPin(other, "1234")
            cloud.withLock { $0.down = false }
            let newer = SharedPin(t: nowMs() + 60_000, hash: pinHash("9999"))
            #expect(try await tv.vault.writePin(other.syncId, newer))
            // Sent before this device has heard of it, and read after.
            try await sends(app)
            #expect(try await vault(tv).pin(other.syncId) == newer)
            #expect(await app.refreshAccount())
            #expect(app.pins.entry(other.syncId) == newer && app.pins.owed(other.syncId) == nil)
        }

        /// Nothing can be sealed without the vault's key: it waits for that, and nobody is told of a sync that got stuck.
        @Test func aPinSetWhileTheVaultIsLockedGoesOnceItIsOpen() async throws {
            let web = try await house.serve(), tv = try await house.tv(web), app = try await house.app(web, on: house.me), other = house.other
            app.secrets.remove("vaultKey.acct-1")
            await app.setPin(other, "1234")
            #expect(app.pins.owed(other.syncId) != nil && app.watching.unsent == 0)
            #expect(await app.sendPins() && app.pins.owed(other.syncId) != nil)
            app.secrets.set(house.key, for: "vaultKey.acct-1")
            #expect(await app.refreshAccount())
            try await house.until { app.pins.owed(other.syncId) == nil }
            #expect(try await vault(tv).pin(other.syncId)?.hash == pinHash("1234"))
        }

        // MARK: Deleted there

        private func film(_ app: AppModel) {
            let source = StreamParser.parse(AddonStream(json: .object(["name": "Film 1080p", "url": "https://example.com/film.mkv"])))
            app.start(PlaybackRequest(title: TitleRef(id: "tt1", type: "movie", name: "tt1"), meta: nil, videoId: "tt1", source: source, startMs: nil))
        }

        /// The roster as the account has it once `gone` were deleted; they stay on it, marked.
        private func roster(without gone: [Profile]) throws {
            let list = try JSON(parsing: encodeRoster(house.all)).array ?? []
            let marked = list.map { e -> JSON in
                guard var o = e.object, gone.contains(where: { $0.syncId == o["syncId"]?.string }) else { return e }
                o["deletedAt"] = JSON(nowMs())
                return .object(o)
            }
            answer(.object(["profiles": .array(marked)]))
        }
        private func answer(_ value: JSON?) { cloud.withLock { c in c.docs["account:profiles"] = value.map { ((c.docs["account:profiles"]?.rev ?? 0) + 1, $0) } } }

        @Test func whoWasDeletedElsewhereIsLedToWhoIsWatching() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            try roster(without: [house.guest])
            #expect(await app.refreshAccount())
            #expect(app.phase == .main && app.active?.syncId == house.other.syncId)
            try roster(without: [house.guest, house.other])
            #expect(await app.refreshAccount())
            try await house.until { app.phase == .who }
            #expect(app.profiles.map(\.syncId) == [house.me.syncId, house.child.syncId])
            app.enter(house.me)
            try await house.until { app.phase == .main && app.libraryIsOurs && !app.homeLoading }
            #expect(await app.refreshAccount())
            #expect(app.phase == .main && app.active?.syncId == house.me.syncId)
        }

        /// The PIN that held a child is of no use to anybody once the child is gone.
        @Test func aDeletedChildIsNotHeld() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.child)
            app.pins.set(PinStore.parent(house.child.syncId), "1234")
            try roster(without: [house.child])
            #expect(await app.refreshAccount())
            try await house.until { app.phase == .who }
            #expect(!app.center.asksParent)
        }

        @Test func aFilmIsSeenToItsEndFirst() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            film(app)
            #expect(app.playback != nil)
            try roster(without: [house.other])
            #expect(await app.refreshAccount())
            try await Task.sleep(for: .milliseconds(100))
            #expect(app.phase == .main && app.playback != nil)
            app.closePlayer()
            try await house.until { app.phase == .who }
            #expect(app.playback == nil)
        }

        /// Neither the account's primary nor an answer that says nothing of anybody's end leads there.
        @Test func anAnswerThatSaysNothingLeavesEverybodyWhereTheyAre() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.other)
            let without = try JSON(parsing: encodeRoster(house.all.filter { $0.syncId != house.other.syncId }))
            for value in [nil, .null, "nonsense", ["profiles": []], .object(["profiles": without])] as [JSON?] {
                answer(value)
                // By itself: `refreshAccount` makes an account without profiles its first one.
                try await app.pullAccount()
                try await Task.sleep(for: .milliseconds(50))
                #expect(app.phase == .main && app.active?.syncId == house.other.syncId)
            }
            cloud.withLock { $0.down = true }
            #expect(await !app.refreshAccount())
            #expect(app.phase == .main)
        }

        @Test func thePrimaryIsNeverLedAway() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.me)
            try roster(without: [house.me])
            #expect(await app.refreshAccount())
            try await Task.sleep(for: .milliseconds(50))
            #expect(app.phase == .main && app.active?.syncId == house.me.syncId)
        }

        // MARK: Deleted here

        @Test func aDeletedProfileLeavesNoCountAndNoPin() async throws {
            let web = try await house.serve(), app = try await house.app(web, on: house.me), child = house.child, stays = "c_stays"
            for id in [child.syncId, stays] { app.store.set(CurfewRecord(day: CurfewCount.today(), seconds: 60, unlocked: false).write(), for: CurfewCount.key(id)) }
            app.pins.set(child.syncId, "1234"); app.pins.set(PinStore.parent(child.syncId), "1234")
            app.pins.owe(child.syncId)
            await app.forget([child.syncId])
            #expect(app.store.keys.filter { $0.hasPrefix("curfew.") } == [CurfewCount.key(stays)])
            #expect(app.store.keys.filter { $0.hasPrefix("sharedPin.") || $0.hasPrefix("pinWaits.") } == [])
        }
    }
}
