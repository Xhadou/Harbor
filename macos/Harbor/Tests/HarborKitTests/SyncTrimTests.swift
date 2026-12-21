import Testing
@testable import HarborKit

struct SyncTrimTests {
    private func store(_ times: [Int], gone: [(String, Int)] = []) -> JSON {
        var items = JSON.Object()
        for t in times { items["k\(t)"] = ["t": JSON(t), "v": JSON(String(repeating: "x", count: 100))] }
        var goneObject = JSON.Object()
        for (k, t) in gone { goneObject[k] = JSON(t) }
        return ["items": .object(items), "gone": .object(goneObject)]
    }
    private func items(_ p: JSON.Object, _ name: String) -> Set<String> {
        Set(p[name]!.object!["items"]!.object!.keys)
    }
    private let size: (JSON.Object) -> Int = { $0.serializedSize }

    @Test func limitsAreTheMacs() {
        #expect(SyncLimits.limit("p:sealed.watching") == 96 * 1024)
        #expect(SyncLimits.limit("account:vaultlink") == 96 * 1024)
        #expect(SyncLimits.limit("p:settings") == 32 * 1024)
        #expect(SyncLimits.limit("p:playerlayout") == 16 * 1024)
        #expect(SyncLimits.budget("p:sealed.watched") == Int(Double(96 * 1024) * 0.95))
    }

    @Test func aDocumentThatFitsIsUntouched() {
        let p: JSON.Object = ["cw": store([1, 2, 3])]
        let fit = trimToBudget(p, budget: 1_000_000, sizeOf: size)!
        #expect(fit.dropped == 0)
        #expect(fit.payload == p)
    }

    @Test func theOldestEntriesGoFirstAcrossStores() {
        let p: JSON.Object = ["cw": store([10, 50, 90]), "resume": store([20, 60, 100])]
        let whole = size(p)
        // room for about two thirds
        let fit = trimToBudget(p, budget: whole * 2 / 3, sizeOf: size)!
        #expect(size(fit.payload) <= whole * 2 / 3)
        #expect(fit.dropped >= 2)
        let kept = items(fit.payload, "cw").union(items(fit.payload, "resume"))
        #expect(kept.contains("k100") && kept.contains("k90"))
        #expect(!kept.contains("k10"))
        #expect(!kept.contains("k20"))
        #expect(kept.count == 6 - fit.dropped)
    }

    @Test func removalRecordsAreKeptWhileEntriesCanStillBeDropped() {
        let p: JSON.Object = ["cw": store([10, 20, 30], gone: [("old", 5)])]
        let fit = trimToBudget(p, budget: size(p) - 50, sizeOf: size)!
        #expect(fit.payload["cw"]!.object!["gone"]!.object!["old"] != nil)
    }

    @Test func removalRecordsGoOnlyWhenEntriesAreAllGone() {
        let gone = (1...40).map { ("g\($0)", $0) }
        let p: JSON.Object = ["cw": store([10, 20], gone: gone)]
        let entriesGone: JSON.Object = ["cw": store([], gone: gone)]
        let budget = size(entriesGone) - 60
        let fit = trimToBudget(p, budget: budget, sizeOf: size)!
        #expect(items(fit.payload, "cw").isEmpty)
        let left = fit.payload["cw"]!.object!["gone"]!.object!
        #expect(left.count < 40)
        // the newest removals survive
        #expect(left.keys.contains("g40"))
        #expect(!left.keys.contains("g1"))
        #expect(size(fit.payload) <= budget)
    }

    @Test func somethingThatCannotBeTrimmedIsRefused() {
        let p: JSON.Object = ["stremio": ["authKey": .string(String(repeating: "y", count: 5000))]]
        #expect(trimToBudget(p, budget: 1000, sizeOf: size) == nil)
    }

    @Test func fieldsThatAreNotStoresAreLeftAlone() {
        let p: JSON.Object = ["cw": store([1, 2, 3, 4, 5, 6]), "note": "keep me"]
        let fit = trimToBudget(p, budget: size(p) - 200, sizeOf: size)
        #expect(fit != nil)
        #expect(fit!.payload["note"] == "keep me")
    }

    @Test func aRealSizeThatIsNotProportionalStillConverges() {
        let p: JSON.Object = ["cw": store(Array(1...200))]
        // a measure that counts only half of the bytes of the first hundred entries
        let lumpy: (JSON.Object) -> Int = { x in
            self.size(x) + (JSON.object(x).serialized.contains("k1\"") ? 5000 : 0)
        }
        let fit = trimToBudget(p, budget: 4000, sizeOf: lumpy)!
        #expect(lumpy(fit.payload) <= 4000)
        #expect(items(fit.payload, "cw").contains("k200"))
    }
}

private extension JSON.Object {
    var serializedSize: Int { JSON.object(self).serialized.utf8.count }
}
