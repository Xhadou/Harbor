import Foundation
import Testing
@testable import HarborKit

/// The List's menus and order against what the TypeScript made of the same sources (scripts/native-list-goldens.mjs).
struct SourceListTests {
    let lists: [JSON]
    let sources: [AddonStream]

    init() throws {
        lists = try Golden.load("picker-list")["lists"]!.array!
        let known = try Golden.load("streams-parse"), addons = known["addons"]!.array!
        sources = known["streams"]!.array!.map { Golden.stream($0, addons: addons) }
    }

    private func rows(_ g: JSON) -> [TableSource] {
        let from = g["from"]!.int!, urls = g["urls"]!.array!, names = g["names"]!.array!, held = g["cached"]!.array!
        let list = urls.indices.map { i in
            var s = sources[from + i]
            (s.addonUrl, s.addonName) = (urls[i].string, names[i].string!)
            // The parser knows the addon by the name it was read with.
            var p = StreamParser.parse(sources[from + i])
            p.stream = s
            if held[i].bool!, JS.truthy(s.infoHash) { p.cached[.tb] = true }
            return ScoredStream(parsed: p, score: 0, reasons: [], tier: .sd)
        }
        return SourceTable.readList(list, isEpisode: false, isAnime: false)
    }

    private func ints(_ j: JSON?) -> [Int] { j!.array!.map { $0.int! } }
    private func key(_ k: String) -> SourceTable.Dim { k == "cached" ? .availability : SourceTable.Dim(rawValue: k)! }

    @Test func menusAndChoicesAreTheReleasedOnes() throws {
        for g in lists {
            let list = rows(g)
            for c in g["filters"]!.array! {
                let filters = Dictionary(uniqueKeysWithValues: c["facet"]!.object!.map { (key($0.key), $0.value.string!) })
                #expect(SourceTable.filter(list, filters).map { s in list.firstIndex { $0.id == s.id }! } == ints(c["shown"]))
                let want = c["menus"]!.array!.map { m in "\(key(m["key"]!.string!)) \(m["total"]!.int!): " + m["options"]!.array!.map { "\($0["key"]!.string!) \($0["count"]!.int!)" }.joined(separator: ", ") }
                let have = SourceTable.menus(list, filters).map { m in "\(m.key) \(m.total): " + m.options.map { "\($0.value) \($0.count)" }.joined(separator: ", ") }
                #expect(want == have, "from \(g["from"]!.int!) with \(filters)")
            }
        }
    }

    @Test func theOrderAndTheAddonsAreTheReleasedOnes() throws {
        for g in lists {
            let list = rows(g)
            let rank = Dictionary(uniqueKeysWithValues: g["installed"]!.array!.enumerated().map { ($0.element.string!, $0.offset) })
            func places(_ l: [TableSource]) -> [Int] { l.map { s in list.firstIndex { $0.id == s.id }! } }
            #expect(places(SourceTable.listed(list, [:], by: .default, ranked: false, rank: rank)) == ints(g["order"]))
            #expect(places(SourceTable.listed(list, [:], by: .sizeDesc, ranked: false, rank: rank)) == ints(g["sizes"]))
            #expect(places(SourceTable.listed(list, [:], by: .default, ranked: true, rank: rank)) == Array(list.indices))
            #expect(SourceTable.addons(list, rank: rank).map { "\($0.key) \($0.count)" } == g["addons"]!.array!.map { "\($0.array![0].string!) \($0.array![1].int!)" })
            let one = list[0].addonKey
            #expect(SourceTable.listed(list, [:], by: .default, addon: one, ranked: false, rank: rank) == list.filter { $0.addonKey == one })
        }
    }

    @Test func aChoiceThatNamesNothingAnyMoreIsLetGo() {
        let list = rows(lists[0])
        #expect(SourceTable.holding([.resolution: "4K"], list) == [.resolution: "4K"])
        #expect(SourceTable.holding([.resolution: "4K"], list.filter { $0.source.parsed.resolution != .k4 }).isEmpty)
        #expect(SourceTable.holding([.codec: "none", .hdr: "SDR"], list) == [.hdr: "SDR"])
    }

    /// Rows under the pointer keep their places while answers come: what is new goes underneath.
    @Test func whatIsNewGoesUnderTheRowsInUse() {
        func grow(_ a: [String], _ b: [String], _ holding: Bool) -> (rows: [String], changed: Bool) { SourcePick.growing(a, b, holding: holding) { $0 } }
        #expect(grow(["b", "d"], ["a", "b", "c", "d"], true) == (["b", "d", "a", "c"], true))
        #expect(grow(["b", "d"], ["b", "d", "e"], true) == (["b", "d", "e"], false))
        #expect(grow(["b", "d"], ["a", "b", "c", "d"], false) == (["a", "b", "c", "d"], false))
        #expect(grow(["b", "d"], ["d"], true) == (["b", "d"], true))
    }
}
