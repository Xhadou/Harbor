import Foundation
import Testing
@testable import HarborKit

/// Addons kept on this Mac because the account couldn't be written, and their way into it.
struct DeviceAddonsTests {
    private actor Shelf: AddonShelf {
        nonisolated let id = "test", stremio: Bool
        var items: [JSON.Object]
        var fails = (read: false, write: false)
        var forgets = false
        init(_ items: [JSON.Object], stremio: Bool = true) { self.items = items; self.stremio = stremio }
        func set(read: Bool = false, write: Bool = false, forgets: Bool = false) { fails = (read, write); self.forgets = forgets }
        func read() throws -> [JSON.Object] { if fails.read { throw NotSealed() }; return items }
        func write(before: [JSON.Object], next: [JSON.Object]) throws {
            if fails.write { throw NotSealed() }
            if !forgets { items = next }
        }
    }

    private func addon(_ id: String, _ at: String = "one", full: Bool = true) -> JSON.Object {
        var m: JSON.Object = ["id": .string(id), "name": .string(id.uppercased())]
        if full { m["resources"] = ["stream"] }
        return ["transportUrl": .string("https://\(id).example/\(at)/manifest.json"), "manifest": .object(m)]
    }

    private func names(_ l: [JSON.Object]) -> [String] { l.map(AddonManager.nameOf) }

    @Test func keptPerProfileWithoutPictures() {
        let secrets = MemoryStore()
        var a = addon("a")
        a["manifest"] = .object(a.object("manifest")!.setting([("logo", "data:image/png;base64,AAAA"), ("background", "https://x/y.png")]))
        DeviceAddons.set([a, addon("b")], secrets, "p")
        let kept = DeviceAddons.list(secrets, "p")
        #expect(names(kept) == ["A", "B"])
        #expect(kept[0].object("manifest")?.text("logo") == nil)
        #expect(kept[0].object("manifest")?.text("background") == "https://x/y.png")
        #expect(DeviceAddons.list(secrets, "q").isEmpty)
        DeviceAddons.set([], secrets, "p")
        #expect(secrets.keys.isEmpty)
    }

    @Test func anotherSetupTakesThePlace() {
        let list = [addon("a"), addon("b"), addon("c")]
        #expect(DeviceAddons.put(addon("d"), in: list).map(AddonManager.urlOf) == (list + [addon("d")]).map(AddonManager.urlOf))
        #expect(DeviceAddons.put(addon("b", "two"), in: list)[1] == addon("b", "two"))
        #expect(names(DeviceAddons.put(addon("z"), managed: AddonManager.urlOf(list[0]), in: list)) == ["Z", "B", "C"])
    }

    @Test func theAccountsOwnAreNotShownTwice() {
        #expect(names(DeviceAddons.outside([addon("a")], [addon("a"), addon("a", "two"), addon("b")])) == ["A", "B"])
    }

    @Test func harborsOwnAccountTakesThemByItself() async throws {
        let secrets = MemoryStore(), shelf = Shelf([addon("a")], stremio: false)
        func kept() -> [String] { names(DeviceAddons.list(secrets, "p")) }
        DeviceAddons.set([addon("a"), addon("b")], secrets, "p")
        // One that can't be written, or forgets what it was given, leaves them here.
        await shelf.set(write: true)
        await DeviceAddons.handOver(to: shelf, secrets, "p")
        #expect(kept() == ["A", "B"])
        await shelf.set(forgets: true)
        await DeviceAddons.handOver(to: shelf, secrets, "p")
        #expect(kept() == ["B"])
        await shelf.set()
        await DeviceAddons.handOver(to: shelf, secrets, "p")
        let there = await shelf.items
        #expect(kept() == [] && names(there) == ["A", "B"])
        // A Stremio account is asked about first.
        DeviceAddons.set([addon("c")], secrets, "p")
        let theirs = Shelf([])
        await DeviceAddons.handOver(to: theirs, secrets, "p")
        let given = await theirs.items
        #expect(kept() == ["C"] && given.isEmpty)
    }

    @Test func movesWhatTheAccountDoesntHave() async throws {
        let shelf = Shelf([addon("a")]), backed = MemoryStore()
        let here = [addon("a"), addon("b"), addon("c", full: false), addon("d")]
        let moved = try await DeviceAddons.move(here, to: shelf, ask: { $0.contains("//d.") ? self.addon("d") : nil }) { AddonOrder.backUp($0, backed, "p", now: Date(timeIntervalSince1970: 1)) }
        #expect(moved.count == 2)
        #expect(moved.skipped == ["C"])
        #expect(names(moved.left) == ["C"])
        #expect(await names(shelf.items) == ["A", "B", "D"])
        #expect(AddonOrder.backups(backed, "p").map(\.names) == [["A"]])
        let again = try await DeviceAddons.move([addon("b")], to: shelf, ask: { _ in nil }) { _ in Issue.record("nothing to write") }
        #expect(again.count == 0 && again.left.isEmpty)
    }

    @Test func saysWhereItStopped() async {
        func fails(_ set: (Shelf) async -> Void) async -> DeviceAddons.Failure? {
            let shelf = Shelf([addon("a")])
            await set(shelf)
            do { _ = try await DeviceAddons.move([addon("b")], to: shelf, ask: { _ in nil }) { _ in }; return nil } catch { return error }
        }
        #expect(await fails { await $0.set(read: true) } == .unreachable)
        #expect(await fails { await $0.set(write: true) } == .notWritten)
        #expect(await fails { await $0.set(forgets: true) } == .unconfirmed)
    }
}
