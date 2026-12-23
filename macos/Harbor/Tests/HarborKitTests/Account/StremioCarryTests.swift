import Foundation
import Testing
@testable import HarborKit

/// What a profile kept without a Stremio login goes into the account it signs in to (signin-carry.ts).
struct StremioCarryTests {
    /// A Stremio account: its library by id, and its addons. `refuses` is a title it won't take.
    final class Cloud: Sendable {
        let items = Locked<[String: JSON]>([:]), addons = Locked<[JSON]>([Cloud.addon("own")]), refuses = Locked<String?>(nil)

        static func url(_ id: String) -> String { "https://\(id).example/manifest.json" }
        static func addon(_ id: String) -> JSON { ["transportUrl": .string(url(id)), "manifest": ["id": .string(id), "name": .string(id), "resources": ["stream"]]] }
        static func item(_ id: String, removed: Bool = false, at: String = "2026-01-01T00:00:00.000Z") -> JSON {
            ["_id": .string(id), "name": .string(id), "type": "movie", "removed": .bool(removed), "temp": .bool(removed), "_mtime": .string(at), "state": ["timeOffset": 5, "duration": 100, "lastWatched": .string(at)]]
        }

        var http: StubHTTP {
            StubHTTP { [self] r in
                let b = try JSON(parsing: r.body ?? Data())
                let all = items.withLock { $0 }
                let result: JSON
                switch r.url.split(separator: "/").last {
                case "datastoreMeta": result = .array(all.keys.sorted().map { [.string($0), 1] })
                case "datastoreGet": result = b["all"] == true ? .array(all.keys.sorted().map { all[$0]! }) : .array(b["ids"]!.array!.compactMap { all[$0.string!] })
                case "datastorePut":
                    for c in b["changes"]!.array! {
                        let id = c["_id"]!.string!
                        if refuses.withLock({ $0 }) == id { throw Unreachable() }
                        items.withLock { $0[id] = c }
                    }
                    result = ["success": true]
                case "addonCollectionGet": result = ["addons": .array(addons.withLock { $0 })]
                default: addons.withLock { $0 = b["addons"]!.array! }; result = ["success": true]
                }
                return HTTPResponse(200, JSON.object(["result": result]).serialized)
            }
        }
        var saved: [String] { items.withLock { $0.filter { $0.value["removed"] != true }.keys.sorted() } }
        var addonIds: [String] { addons.withLock { $0.compactMap { $0["manifest"]?["id"]?.string } } }
    }

    let cloud = Cloud(), store = MemoryStore()

    private func film(_ id: String, _ imdb: String? = nil) -> Meta { Meta(id: id, type: "movie", name: id, poster: "p", imdbId: imdb) }

    /// The holder "a" with a login, and "b" on it too.
    private func vault() async throws -> Vault {
        let v = unlockedVault(store: store).vault
        #expect(try await v.writeStremio("a", authKey: "AK", user: JSON.Object()))
        return v
    }

    /// Addons say what they are, but for the silent one.
    private func carry(_ v: Vault) -> StremioCarry {
        StremioCarry(vault: v, stremio: StremioAPI(http: cloud.http), store: store, http: StubHTTP { r in
            guard let id = ["new", "own"].first(where: { r.url == Cloud.url($0) }) else { throw Unreachable() }
            return HTTPResponse(200, Cloud.addon(id)["manifest"]!.serialized)
        })
    }

    @Test func titlesAndAddonsGoOverOnceAndLeaveHarborsLists() async throws {
        let v = try await vault()
        cloud.items.withLock { $0["tt2"] = Cloud.item("tt2") }
        #expect(try await v.recordTitle("a", meta: film("tmdb:1", "tt1"), forms: ["tmdb:1", "tt1"], on: true))
        #expect(try await v.recordTitle("a", meta: film("tt2"), forms: ["tt2"], on: true))
        let kept = ["own", "new", "silent"].enumerated().map { AddonEntry(url: Cloud.url($1), id: $1, name: $1, order: $0) }
        #expect(try await v.recordAddons("a", before: [], after: kept))

        let moved = await carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false)
        #expect((moved.titles, moved.addons, moved.places) == (1, 1, 0))
        #expect(cloud.saved == ["tt1", "tt2"])
        #expect(cloud.addonIds == ["own", "new"])
        // What was there already is as it was, its place included.
        #expect(cloud.items.withLock { $0["tt2"] } == Cloud.item("tt2"))
        #expect(await v.titles("a").isEmpty)
        // The one that didn't answer waits for the next time.
        #expect(await v.addons("a").map(\.id) == ["silent"])
        #expect(await !carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false).any)
    }

    @Test func onASharedLoginTheTitleStaysTheProfilesOwn() async throws {
        let v = try await vault()
        cloud.items.withLock { $0["tt2"] = Cloud.item("tt2") }
        #expect(try await v.recordTitle("b", meta: film("tt1"), forms: ["tt1"], on: true))
        #expect(try await v.recordTitle("b", meta: film("tt2"), forms: ["tt2"], on: true))
        await carry(v).run(holder: "a", group: ["b", "a"], key: "AK", apart: false)
        #expect(cloud.saved == ["tt1", "tt2"])
        #expect(await v.owners("a")["tt1"]?.on == false)
        // The holder had this one, and still does.
        #expect(await v.owners("a")["tt2"] == nil)
        #expect(await v.owners("b").filter(\.value.on).keys.sorted() == ["tt1", "tt2"])
        #expect(await v.titles("b").isEmpty)
    }

    @Test func whatDidNotGetThereIsKept() async throws {
        let v = try await vault()
        for id in ["tt1", "tt2"] { #expect(try await v.recordTitle("a", meta: film(id), forms: [id], on: true)) }
        cloud.refuses.withLock { $0 = "tt2" }
        await carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false)
        #expect(await v.titles("a").map(\.item.id) == ["tt2"])
        cloud.refuses.withLock { $0 = nil }
        await carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false)
        #expect(cloud.saved == ["tt1", "tt2"])
        #expect(await v.titles("a").isEmpty)
    }

    @Test func anEmptyAddonListIsNotWrittenOverAndAnotherLoginIsLeftAlone() async throws {
        let v = try await vault()
        #expect(try await v.recordAddons("a", before: [], after: [AddonEntry(url: Cloud.url("new"), id: "new", name: "new", order: 0)]))
        cloud.addons.withLock { $0 = [] }
        await carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false)
        #expect(cloud.addonIds.isEmpty)
        #expect(await v.addons("a").count == 1)
        cloud.addons.withLock { $0 = [Cloud.addon("own")] }
        await carry(v).run(holder: "a", group: ["a"], key: "another", apart: false)
        #expect(cloud.addonIds == ["own"])
    }

    @Test func placesGoOverOnceNeverOverANewerOne() async throws {
        let v = try await vault()
        for id in ["tt1", "tt2"] {
            let cw: JSON.Object = ["id": .string(id), "type": "movie", "name": .string(id), "positionMs": 600_000, "durationMs": 6_000_000, "t": 70]
            #expect(try await v.recordWatching("a", cw: cw, resumeKey: id, resume: ["positionMs": 600_000, "t": 70], finishedMovie: false))
        }
        cloud.items.withLock { $0["tt2"] = Cloud.item("tt2", at: "2099-01-01T00:00:00.000Z") }
        // Nobody has just signed in: they are left where they are.
        #expect(await carry(v).run(holder: "a", group: ["a"], key: "AK", apart: false).places == 0)
        let c = carry(v)
        await c.signedIn("a")
        #expect(await c.run(holder: "a", group: ["a"], key: "AK", apart: false).places == 1)
        #expect(cloud.items.withLock { $0["tt1"]?["state"]?["timeOffset"]?.int } == 600_000)
        // Playing it never saved it.
        #expect(cloud.saved == ["tt2"])
        #expect(await c.run(holder: "a", group: ["a"], key: "AK", apart: false).places == 0)
        await c.signedIn("a")
        #expect(await c.run(holder: "a", group: ["a"], key: "AK", apart: true).places == 0)
        #expect(await c.run(holder: "a", group: ["a"], key: "AK", apart: false).places == 0)
    }
}
