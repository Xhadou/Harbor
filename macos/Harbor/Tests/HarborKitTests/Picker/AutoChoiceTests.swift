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

/// At the month's limit for mobile data a smaller source is picked: 720p at most, or the smallest there is.
@Suite struct SmallerSourcesTests {
    private func source(_ words: String, _ gigabytes: Double?, name: String = "Harbour 2020") -> ScoredStream {
        var s = AddonStream(addonId: "a", addonName: "a"), h = AddonStream.BehaviorHints()
        s.title = "\(name) \(words)"; s.url = "https://h.test/\((name + words).replacing(" ", with: "-")).mkv"
        h.videoSize = gigabytes.map { $0 * 1e9 }
        s.behaviorHints = h
        let p = StreamParser.parse(s)
        return ScoredStream(parsed: p, score: 0, reasons: [], tier: StreamScoring.tier(of: p))
    }

    private var choice: AutoChoice {
        var c = AutoChoice()
        c.name = "Harbour"; c.smaller = true
        return c
    }

    @Test func aSmallOneComesFirstAndThenTheSmallest() {
        let big = source("2160p WEB", 20), large = source("1080p WEB", 8), lean = source("1080p x265", 2), vague = source("1080p BluRay", nil), small = source("720p WEB", 1.5)
        #expect(choice.candidates([big, large, small, vague, lean]) == [small, lean, large, big, vague])
        #expect(choice.candidates([big, large, lean]) == [lean, large, big])
        var usual = choice
        usual.smaller = false
        #expect(usual.candidates([big, large, small, lean]).first == big)
    }

    @Test func aLargerOneStillGoesBeforeOneThatMayNotEvenBeTheFilm() {
        let large = source("1080p WEB", 8), waits = source("720p WEB download", 1.5), other = source("720p WEB", 1, name: "Another 2020")
        #expect(choice.candidates([waits, other, large]).first == large)
        var german = choice
        german.languages = ["German"]
        let foreign = source("720p WEB Italian", 1.2)
        #expect(german.candidates([foreign, large]).first == (foreign.parsed.audioLanguages.isEmpty ? foreign : large))
    }

    @Test func whoPicksByHandIsAskedWhereNoneIsSmall() {
        let big = source("2160p WEB", 20), small = source("720p WEB", 1.5)
        var c = choice
        c.knownOnly = true
        c.played = PlayedSource(big.parsed)
        #expect(c.candidates([big, small]).isEmpty)
        c.played = PlayedSource(small.parsed)
        #expect(c.candidates([big, small]) == [small])
        c.smaller = false
        c.played = PlayedSource(big.parsed)
        #expect(c.candidates([big, small]) == [big])
    }

    @Test func aSmallOneIsWaitedForButNotWithoutEnd() {
        let big = source("2160p WEB", 20), small = source("720p WEB", 1.5)
        func ready(_ c: AutoChoice, _ s: ScoredStream, _ at: Double) -> (go: Bool, again: Double?) {
            AutoSettle().ready(.init(sinceStart: at, sinceFirst: at - 0.5, asked: ["a", "b", "c", "d"], answered: ["a"]), c, [s])
        }
        var usual = choice
        usual.smaller = false
        #expect(ready(usual, big, 5).go && ready(choice, small, 5).go)
        #expect(!ready(choice, big, 5).go && ready(choice, big, 5).again == 5 && ready(choice, big, 10).go)
    }
}
