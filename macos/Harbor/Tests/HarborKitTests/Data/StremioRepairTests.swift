import Foundation
import Testing
@testable import HarborKit

/// Against what the current app sends back for the same library (scripts/native-repair-goldens.mjs).
struct StremioRepairTests {
    let golden: JSON
    let puts = Locked<[JSON]>([])

    init() throws { golden = try fixture("library-repair") }

    private var api: StremioAPI {
        let items = golden["items"] ?? .null, puts = puts, now = golden["now"]!.int!
        return StremioAPI(http: StubHTTP { r in
            let body = try JSON(parsing: r.body ?? Data())
            let result: JSON = switch r.url.split(separator: "/").last {
            case "datastoreMeta": .array(items.array!.enumerated().map { [.string($1["_id"]?.string ?? "row\($0)"), 1] })
            case "datastoreGet": body["all"] == true ? items : .array(items.array!.filter { $0["_id"] == body["ids"]?[0] })
            default: ["success": true]
            }
            if let c = body["changes"] { puts.withLock { $0.append(c) } }
            return HTTPResponse(200, JSON.object(["result": result]).serialized)
        }, now: { now })
    }

    @Test func oddItemsGoBackInStremiosShapeAsTheCurrentAppSendsThem() async throws {
        let steps = Locked<[LibraryRepair.Step]>([])
        let r = try await api.repairLibrary("key") { s in steps.withLock { $0.append(s) } }
        let sent = puts.withLock { $0 }, wanted = golden["puts"]?.array ?? []
        #expect(sent.map(\.array?.count) == [25, 15])
        for (mine, theirs) in zip(sent.flatMap { $0.array ?? [] }, wanted.flatMap { $0.array ?? [] }) { #expect(mine == theirs, "\(mine.serialized) for \(theirs.serialized)") }
        let want = golden["result"]!
        #expect(r.total == want["total"]?.int && r.clean == want["alreadyClean"]?.int && r.repaired == want["repaired"]?.int && r.beyond == want["unrepairable"]?.int)
        #expect(steps.withLock { $0 } == [.fetching(nil), .fetching(r.total), .checking(r.total), .found(r.repaired), .sending(25, of: r.repaired), .sending(r.repaired, of: r.repaired)])
    }

    @Test func animeUnderAFilmsIdIsFoundAndOnlyThatIsTakenOut() async throws {
        let found = try await api.misplacedAnime("key")
        #expect(found.compactMap { $0["_id"] } == golden["corrupt"]?.array)
        #expect(try await api.takeOut("key", found) == found.count)
        let sent = puts.withLock { $0 }.compactMap { $0[0]?.object }
        #expect(sent.allSatisfy { $0["removed"] == true && $0["temp"] == false && $0["_mtime"] == "2026-02-03T04:05:06.000Z" })
        #expect(sent.first?["state"] == found.first?["state"])
    }

    @Test func aWrongNameIsPutRightAndTheRestStays() async throws {
        let items = golden["items"]!.array!.compactMap(LibItem.init(json:)).filter { ["tt1", "tt2", "tt5"].contains($0.id) }
        let n = await api.repairNames("key", items) { i in
            switch i.id {
            case "tt1": ("CLEAN!", nil)
            case "tt2": ("Its Own Name", nil)
            default: nil
            }
        }
        #expect(n == 1)
        let sent = try #require(puts.withLock { $0 }.first?[0]?.object)
        #expect(sent["_id"] == "tt2" && sent["name"] == "Its Own Name" && sent["poster"] == "https://p.example/1.jpg" && sent["isAnime"] == true && sent["_mtime"] == "2026-01-01T00:00:00.000Z")
    }
}
