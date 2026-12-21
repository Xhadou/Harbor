import Foundation
import Testing
@testable import HarborKit

// This Mac in the account's devices document (Sessions.kt has no test of its own on the TV).
struct SessionsTests {
    let clock = TestClock()
    let store = MemoryStore()
    let service = FakeService()
    let key = "account:devices"
    let device = DeviceDescription(name: "Mac", app: "Harbor 2.0.0", os: "macOS 26.2")

    func sessions() -> Sessions {
        store.set("acct", for: "harborUserId")
        let harbor = HarborAccount(store: store, secrets: MemoryStore(), http: StubHTTP { _ in throw Unreachable() }, api: "https://harbor.test")
        return Sessions(store: store, harbor: harbor, device: device, sync: service, now: clock.read)
    }

    func settle(_ s: Sessions) async throws -> Bool { try await s.settle(try await service.state()) }

    var mine: String? { service.value(key)?["sessions"]?.object?.keys.first { $0 != "old" && $0 != "new" } }

    /// Another session's change to this Mac's entry.
    func edit(_ id: String, _ fields: [(String, JSON)], adding other: String? = nil) {
        var doc = service.value(key)!.object!
        var all = doc["sessions"]!.object!
        all[id] = .object(all[id]!.object!.setting(fields))
        if let other { all[other] = ["id": .string(other), "name": "Phone"] }
        doc["sessions"] = .object(all)
        service.put(key, rev: service.rev(key)! + 1, .object(doc))
    }

    @Test func aHeartbeatEveryTenMinutesKeepingWhatOthersWrote() async throws {
        let old: JSON = ["id": "old", "name": "Living room", "app": "Harbor TV 0.10.9", "os": "Android 9", "lastSeen": 1, "fromATv": "kept"]
        service.put(key, rev: 3, ["autoEndDays": 180, "aFieldFromANewerMac": "kept", "sessions": ["old": old]])
        let s = sessions()
        #expect(try await !settle(s))
        let doc = try #require(service.value(key))
        #expect(service.rev(key) == 4)
        #expect(doc["aFieldFromANewerMac"] == "kept")
        #expect(doc["sessions"]?["old"] == old)
        let id = try #require(mine)
        let entry = try #require(doc["sessions"]?[id])
        #expect(entry["name"] == "Mac" && entry["app"] == "Harbor 2.0.0" && entry["os"] == "macOS 26.2")
        #expect(entry["lastSeen"] == JSON(clock.now) && entry["signedInAt"] == JSON(clock.now))
        #expect(entry["endedBy"] == .null && entry["endRefusedAt"] == .null)

        service.clearWrites()
        clock.advance(5 * 60_000)
        #expect(try await !settle(s))
        #expect(service.writes.isEmpty)
        clock.advance(6 * 60_000)
        #expect(try await !settle(s))
        #expect(service.writes == [key])
        #expect(service.value(key)?["sessions"]?[id]?["lastSeen"] == JSON(clock.now))
    }

    @Test func aNameGivenElsewhereIsKept() async throws {
        let s = sessions()
        _ = try await settle(s)
        let id = try #require(mine)
        edit(id, [("name", "Study"), ("lastSeen", 0)])
        _ = try await settle(s)
        #expect(service.value(key)?["sessions"]?[id]?["name"] == "Study")
    }

    @Test func anOlderSessionMaySignThisMacOut() async throws {
        service.put(key, rev: 1, ["sessions": ["old": ["id": "old", "name": "TV"]]])
        let s = sessions()
        _ = try await settle(s)
        _ = try await settle(s)  // sees itself in the document
        let id = try #require(mine)
        edit(id, [("endedBy", "old"), ("endReason", "signed-out")])
        #expect(try await settle(s))
        #expect(store.string("session.acct") == nil)
        #expect(store.string("sessionOrder.acct") == nil)
    }

    @Test func aNewerSessionMayNot() async throws {
        let s = sessions()
        _ = try await settle(s)
        _ = try await settle(s)
        let id = try #require(mine)
        clock.advance(60_000)
        edit(id, [("endedBy", "new"), ("endReason", "signed-out")], adding: "new")
        #expect(try await !settle(s))
        let entry = try #require(service.value(key)?["sessions"]?[id])
        #expect(entry["endedBy"] == .null && entry["endReason"] == .null)
        #expect(entry["endRefusedAt"] == JSON(clock.now))
        #expect(store.string("session.acct") != nil)
    }

    @Test func anInactivityEndOnlyWhenThisMacWasIdle() async throws {
        let s = sessions()
        _ = try await settle(s)
        let id = try #require(mine)
        edit(id, [("endedBy", "server"), ("endReason", "inactive")])
        #expect(try await !settle(s), "used a moment ago")
        clock.advance(181 * 24 * 3_600_000)
        edit(id, [("endedBy", "server"), ("endReason", "inactive")])
        #expect(try await settle(s))
    }

    @Test func aSignOutHereIsAnnounced() async throws {
        let s = sessions()
        _ = try await settle(s)
        let id = try #require(mine)
        await s.announceSignOut()
        let entry = try #require(service.value(key)?["sessions"]?[id])
        #expect(entry["endedBy"] == .string(id) && entry["endReason"] == "signed-out")
        #expect(store.string("session.acct") == nil)
    }

    @Test func aMacDescribesItself() {
        let d = DeviceDescription.mac(appVersion: "2.0.0", osVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 2, patchVersion: 0))
        #expect(d.app == "Harbor 2.0.0")
        #expect(d.os.hasPrefix("macOS 26.2"))
    }
}
