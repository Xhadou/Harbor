import Foundation
import Testing
@testable import HarborKit

/// The Table's rules against what modern-rules.ts made of the same sources (scripts/native-picker-goldens.mjs).
struct SourceTableGoldenTests {
    let golden: JSON
    let sources: [ScoredStream]

    init() throws {
        golden = try Golden.load("picker-table")
        let known = try Golden.load("streams-parse")
        let addons = known["addons"]!.array!
        let first = known["streams"]!.array!.enumerated().filter { $0.offset % 2 == 0 }.map { Golden.stream($0.element, addons: addons) }
        let written = golden["written"]!.array!.map { AddonStream(json: $0) }
        sources = (first + written).map { ScoredStream(parsed: StreamParser.parse($0), score: 0, reasons: [], tier: .sd) }
    }

    private func number(_ j: JSON?) -> Double? { j?.double }

    @Test func readsEverySourceAsTheTypeScriptDoes() throws {
        var failures: [String] = []
        for (i, want) in golden["facts"]!.array!.enumerated() {
            let p = sources[i].parsed
            func check(_ what: String, _ a: String, _ b: String) { if a != b { failures.append("#\(i) \(what): expected \(a), got \(b)\n   \(p.stream.name ?? "") // \(p.stream.title ?? "") // \(p.stream.description ?? "")") } }
            let title = SourceNames.title(p), line = SourceNames.line(p.stream)
            check("title", "\(want["title"]!["kind"]!.string!) \(want["title"]!["text"]!.string!)", "\(title.kind.rawValue) \(title.text)")
            check("line", "\(want["line"]?["kind"]?.string ?? "-") \(want["line"]?["text"]?.string ?? "")", "\(line?.kind.rawValue ?? "-") \(line?.text ?? "")")
            check("words", "\(want["words"]!.array!.map { $0.string! })", "\(SourceNames.words(p))")
            check("first", "\(want["first"]!.array!.map { $0.string! })", "\(SourceNames.words(p, all: false))")
            check("resolution", want["resolution"]?.string ?? "-", SourceTable.resolution(p)?.rawValue ?? "-")
            check("atmos", "\(want["atmos"]!.bool!)", "\(SourceTable.hasAtmos(p))")
            check("ready", "\(want["ready"]!.bool!)", "\(SourceTable.startsAtOnce(p))")
            let row = SourceTable.read([sources[i]], isEpisode: false, isAnime: false)[0]
            check("seeders", "\(number(want["seeders"]) ?? -1)", "\(row.seeders ?? -1)")
            check("size", "\(number(want["size"]) ?? -1)", "\(row.size ?? -1)")
        }
        #expect(golden["facts"]!.array!.count == sources.count && sources.count > 1100)
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(15).joined(separator: "\n"))")
    }

    private func rows(_ g: JSON) -> [TableSource] {
        let from = g["from"]!.int!, urls = g["urls"]?.array
        let list = sources[from..<min(from + 90, sources.count)].enumerated().map { i, s in
            var s = s
            s.parsed.stream.addonUrl = urls?[i].string
            return s
        }
        return SourceTable.read(list, isEpisode: g["isEpisode"]?.bool ?? false, isAnime: g["isAnime"]?.bool ?? false)
    }

    @Test func sortsByEveryHeading() throws {
        for g in golden["orders"]!.array! {
            let list = rows(g), sort = try #require(TableSort(g))
            let got = SourceTable.sort(list, sort).map { s in list.firstIndex { $0.id == s.id }! }
            #expect(got == g["order"]!.array!.map { $0.int! }, "\(sort) from \(g["from"]!.int!)")
        }
    }

    @Test func filtersAndCountsAsTheTypeScriptDoes() throws {
        for g in golden["groups"]!.array! {
            let list = rows(g)
            let filters = Dictionary(uniqueKeysWithValues: g["filters"]!.object!.map { (SourceTable.Dim(rawValue: $0.key)!, $0.value.string!) })
            #expect(SourceTable.filter(list, filters).map { s in list.firstIndex { $0.id == s.id }! } == g["shown"]!.array!.map { $0.int! })
            let got = SourceTable.groups(list, filters)
            for (side, have) in [("main", got.main), ("more", got.more)] {
                let want = g[side]!.array!.map { "\($0["key"]!.string!): " + $0["options"]!.array!.map { "\($0["value"]!.string!) \($0["count"]!.int!)" }.joined(separator: ", ") }
                #expect(want == have.map { "\($0.key.rawValue): " + $0.options.map { "\($0.value) \($0.count)" }.joined(separator: ", ") }, "\(side) from \(g["from"]!.int!) with \(filters)")
            }
        }
    }

    @Test func everyQualityHasItsBestSource() throws {
        let list = rows(golden["groups"]!.array![0]), steps = SourceTable.steps(list)
        #expect(!steps.isEmpty && steps.map(\.tier) == Tier.allCases.filter { t in list.contains { !$0.opensPage && $0.source.tier == t } })
        for step in steps {
            let here = list.filter { !$0.opensPage && $0.source.tier == step.tier }
            #expect(step.source == here.first(where: \.startsAtOnce) ?? here.first)
        }
        let addons = SourceTable.addons(list)
        #expect(addons.reduce(0) { $0 + $1.count } == list.count && Set(addons.map(\.key)).count == addons.count && addons.first?.key == list.first?.addonKey)
    }

    @Test func aHeadingGoesItsWayThenTheOtherThenBack() {
        let down = TableSort.next(nil, .seeders)
        #expect(down == TableSort(.seeders, .desc))
        let up = TableSort.next(down, .seeders)
        #expect(up == TableSort(.seeders, .asc))
        #expect(TableSort.next(up, .seeders) == nil)
        #expect(TableSort.next(up, .name) == TableSort(.name, .asc))
        #expect(TableSort(["key": "name", "dir": "up"]) == nil && TableSort("name") == nil && TableSort(TableSort(.size, .asc).stored) == TableSort(.size, .asc))
    }
}
