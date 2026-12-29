import Foundation
import Testing
@testable import HarborKit

/// Answers in auto-choice.json are the released app's, over 240 lists (scripts/native-auto-choice.mjs).
@Suite struct AutoChoiceTests {
    private struct Stop: Error {}

    @Test func startsWhatTheReleasedAppStarts() throws {
        let file = try Golden.load("auto-choice")
        func parse(_ j: JSON) -> ParsedStream { StreamParser.parse(AddonStream(json: j)) }
        let streams = file["streams"]!.array!.enumerated().map { i, j -> ParsedStream in var p = parse(j); p.ordinal = i; return p }
        let older = file["older"]!.array!.map(parse), names = file["names"]!.object!
        let hosts = file["hosts"]!.array!.map { h -> RoomSource? in
            guard let o = h.object else { return nil }
            var r = RoomSource()
            r.title = o["title"]?.string; r.resolution = o["resolution"]?.string.flatMap(RoomSource.tidy); r.sizeBytes = o["sizeBytes"]?.double; r.infoHash = o["infoHash"]?.string
            return r
        }
        let graveyard = DeadSources(MemoryStore())
        graveyard.mark(streams[file["dead"]!.int!].stream, reason: "test")
        for (n, c) in file["cases"]!.array!.enumerated() {
            let list = streams.enumerated().map { i, p -> ScoredStream in
                var p = p
                if i == c["held"]?.int { p.cached = [.rd: true] }
                return ScoredStream(parsed: p, score: 0, reasons: [], tier: .p1080)
            }
            var a = AutoChoice()
            a.name = "Severance"
            a.isAnime = c["anime"]!.bool!
            a.titles = a.isAnime ? ["Another Show", "Severance"] : []
            a.season = c["ep"]?.array?[0].int; a.episode = c["ep"]?.array?[1].int
            a.unchecked = c["off"]!.bool!
            a.languages = c["langs"]!.array!.compactMap(\.string)
            a.prefers1080 = c["kid"]!.bool!
            a.prefersPacks = c["packs"]!.bool!
            a.played = c["played"]?.int.map { PlayedSource(streams[$0]) }
            a.series = c["series"]?.int.map { PlayedSource(older[$0]) }
            a.locked = c["locked"]!.bool!
            a.take(c["addons"]!.array!.map { Addon(base: "", name: names[$0.string!]!.string!, resources: [], id: $0.string!) })
            a.torrents = TorrentRules(enabled: true)
            a.host = hosts[c["host"]!.int!]
            a.dead = graveyard.list
            let got = a.candidates(c["all"]!.array!.map { list[$0.int!] }, raw: c["raw"]!.array!.map { list[$0.int!] })
                .map { $0.parsed.stream.addonName == "Host" ? -1 : $0.parsed.ordinal }
            #expect(got == c["out"]!.array!.map { $0.int! }, "case \(n): \(c.serialized)")
        }
    }
}
