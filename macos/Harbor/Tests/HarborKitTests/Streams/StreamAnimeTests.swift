import Foundation
import Testing
@testable import HarborKit

struct AnimeGoldenTests {
    @Test func fansubNamesAreEnhancedAsTheTypeScriptDid() throws {
        let g = try Golden.load("streams-anime")
        var failures: [String] = []
        for (n, row) in g["enhance"]!.array!.enumerated() {
            let raw = Golden.stream(row["r"]!, addons: [])
            var list = [StreamParser.parse(raw)]
            AnimeFilenames.enhance(&list)
            if let diff = jsonDifference(row["o"]!, goldenFields(list[0])) {
                failures.append("#\(n) \((raw.title ?? raw.name ?? "").debugDescription): \(diff)")
            }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }

    @Test func exactEpisodePartitionDropsWhatTheTypeScriptDropped() throws {
        let g = try Golden.load("streams-anime")
        var failures: [String] = []
        for (n, row) in g["partitions"]!.array!.enumerated() {
            let idx = row[0]!.array!.map { $0.int! }
            let valid = Set(row[1]!.array!.map { $0.double! })
            let coords = row[2]?.array.map { $0.map { ($0[0]!.double!, $0[1]!.double!) } }
            let part = row[3]?.int
            let titles = row[4]?.array?.map { $0.string! } ?? []
            let result = AnimeCore.partitionByExactEpisode(
                idx.map { CorpusFixture.parsed[$0] }, valid: valid, coordinates: coords, splitPart: part, entryTitles: titles.isEmpty ? nil : titles)
            let dropped = result.drop.map { $0.ordinal }
            let want = row[5]!.array!.map { $0.int! }
            if dropped != want { failures.append("#\(n) expected drop \(want) got \(dropped)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }

    @Test func coordinatesAndScopedIdsMatch() throws {
        let g = try Golden.load("streams-anime")
        var failures: [String] = []
        for row in g["split"]!.array! {
            let got = AnimeCore.splitStreamCoordinates(row[0]?.string)
            if let want = row[1], want.object != nil {
                let pairs = want["coordinates"]!.array!.map { [$0[0]!.double!, $0[1]!.double!] }
                let abs = want["absoluteNumbers"]!.array!.map { $0.double! }
                if got?.coordinates.map({ [$0.0, $0.1] }) != pairs || got?.absoluteNumbers != abs { failures.append("split \(row[0]?.serialized ?? "nil")") }
            } else if got != nil {
                failures.append("split \(row[0]?.serialized ?? "nil") expected none")
            }
        }
        for row in g["scoped"]!.array! {
            let got = AnimeCore.absoluteFromScopedId(row[0]?.string)
            if got != row[1]?.double { failures.append("scoped \(row[0]?.serialized ?? "nil") expected \(row[1]?.serialized ?? "nil") got \(String(describing: got))") }
        }
        for row in g["pairs"]!.array! {
            let e = row[0]!
            let got = AnimeCore.coordPairs(season: e["season"]?.double, episode: e["episode"]?.double, imdbSeason: e["imdbSeason"]?.double, imdbEpisode: e["imdbEpisode"]?.double)
            let want = row[1]!.array!.map { [$0[0]!.double!, $0[1]!.double!] }
            if got.map({ [$0.0, $0.1] }) != want { failures.append("pairs \(e.serialized) expected \(row[1]!.serialized) got \(got)") }
        }
        #expect(failures.isEmpty, "\(failures.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}
