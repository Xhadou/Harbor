import Foundation
import Testing
@testable import HarborKit

/// Reads the options a golden scenario was run with, as the TypeScript received them.
enum ScenarioOptions {
    static func trust(_ j: JSON?) -> TrustOptions? {
        guard let j, j.object != nil else { return nil }
        var t = TrustOptions()
        t.kind = j["kind"]?.string.flatMap(MediaKind.init(rawValue:))
        t.expectedTitle = j["expectedTitle"]?.string
        t.expectedYear = j["expectedYear"]?.int
        t.expectedSeason = j["expectedSeason"]?.int
        t.expectedEpisode = j["expectedEpisode"]?.int
        t.releaseDate = j["releaseDate"]?.string
        t.allowSeasonPacks = j["allowSeasonPacks"]?.bool
        t.allowCam = j["allowCam"]?.bool
        t.strict = j["strict"]?.bool
        t.disabled = j["disabled"]?.bool
        t.isAnime = j["isAnime"]?.bool
        t.expectedTitles = j["expectedTitles"]?.array?.compactMap(\.string)
        return t
    }

    static func score(_ j: JSON) -> ScoreOptions {
        var o = ScoreOptions(activeDebrids: j["activeDebrids"]?.array?.compactMap { $0.string.flatMap(DebridSlug.init(rawValue:)) } ?? [])
        o.preferredLanguages = j["preferredLanguages"]?.array?.compactMap(\.string)
        o.bandwidthMbps = j["bandwidthMbps"]?.double
        o.releaseDate = j["releaseDate"]?.string
        o.mediaKind = j["mediaKind"]?.string.flatMap(MediaKind.init(rawValue:))
        o.runtimeMinutes = j["runtimeMinutes"]?.double
        o.preferSingleAudioTrack = j["preferSingleAudioTrack"]?.bool
        o.preferAddonId = j["preferAddonId"]?.string
        o.preferredReleaseGroup = j["preferredReleaseGroup"]?.string
        o.respectAddonOrder = j["respectAddonOrder"]?.bool
        return o
    }
}

struct StreamRankingGoldenTests {
    private static let addonURLs: [String?] = ["https://addon-a.example.com/manifest.json", "https://addon-b.example.com/x/manifest.json", nil]

    private func scenarioStreams(_ sc: JSON, corpus: [JSON], addons: [JSON]) -> [AddonStream] {
        var out: [AddonStream] = []
        for (pos, item) in sc["s"]!.array!.enumerated() {
            let index = item.int ?? item[0]!.int!
            var s = Golden.stream(corpus[index], addons: addons)
            if let mods = item.int == nil ? item[1] : nil {
                if mods["h"] != nil { s.infoHash = s.infoHash.map { JS.uppercased($0) } }
                if let u = mods["u"]?.int { s.addonUrl = Self.addonURLs[u] }
                if let p = mods["p"]?.double { s.addonPriority = p }
                if let r = mods["r"]?.double { s.addonReturnIdx = r }
                if let src = mods["src"]?.array { s.sources = src.compactMap(\.string) }
            }
            s.availability = Double(pos)
            out.append(s)
        }
        return out
    }

    @Test func everyRankingMatchesTheTypeScript() throws {
        let parse = try Golden.load("streams-parse")
        let addons = parse["addons"]!.array!
        let corpus = parse["streams"]!.array!
        let rank = try Golden.load("streams-rank")
        let scenarios = rank["scenarios"]!.array!
        var failures: [String] = []
        var rankedTotal = 0

        for (n, sc) in scenarios.enumerated() {
            let streams = scenarioStreams(sc, corpus: corpus, addons: addons)
            var library: [AddonStream] = []
            for (k, raw) in (sc["lib"]?.array ?? []).enumerated() {
                var s = AddonStream(json: raw)
                s.availability = Double(1000 + k)
                library.append(s)
            }
            func lowerHash(_ pos: Int) -> String? { streams[pos].infoHash.map { JS.lowercased($0) } }
            var holdings: [DebridHoldings] = []
            for d in sc["d"]!.array! {
                let slug = DebridSlug(rawValue: d["slug"]!.string!)!
                var h = DebridHoldings(slug: slug)
                if d["f"] == nil { for p in d["c"]!.array! { if let x = lowerHash(p.int!) { h.cachedHashes.insert(x) } } }
                if d["lf"] == nil {
                    for l in d["l"]!.array! {
                        if let pos = l.int { if let x = lowerHash(pos) { h.libraryHashes.insert(x) } } else if let str = l.string {
                            h.libraryHashes.insert(JS.lowercased(str))
                        }
                    }
                }
                holdings.append(h)
            }
            var input = PipelineInput(trust: ScenarioOptions.trust(sc["t"]), score: ScenarioOptions.score(sc["o"]!), debrids: holdings)
            input.isAnime = sc["isAnime"] != nil
            input.priorityActive = sc["pr"] != nil
            input.preferAAC = sc["aac"]?.int == 1
            if let an = sc["an"] {
                input.animeAbsoluteEpisode = an["abs"]?.double
                input.animeEpisodeAliases = an["al"]?.array?.compactMap(\.double)
                input.animeEpisodeCoordinates = an["co"]?.array?.map { ($0[0]!.double!, $0[1]!.double!) }
                input.animeSplitPart = an["sp"]?.int
            }

            let result = StreamPipeline.run(library: library, addons: streams, input: input, clock: Golden.clock)

            func tag(_ s: ParsedStream) -> Int { Int(s.stream.availability!) }
            let out = sc["out"]!
            let expectedAll = out["all"]!.array!
            var got: [String] = []
            for s in result.picker.all {
                got.append("\(tag(s.parsed))")
            }
            let want = expectedAll.map { "\($0[0]!.int!)" }
            rankedTotal += expectedAll.count
            if got != want {
                failures.append("scenario \(n) order: expected \(want.joined(separator: ",")) got \(got.joined(separator: ","))")
                continue
            }
            var problem: String?
            for (i, row) in expectedAll.enumerated() where problem == nil {
                let s = result.picker.all[i]
                if s.score != row[1]!.double! { problem = "stream \(row[0]!.int!) score expected \(row[1]!.double!) got \(s.score)" }
                else if s.tier.rawValue != row[2]!.string! { problem = "stream \(row[0]!.int!) tier expected \(row[2]!.string!) got \(s.tier.rawValue)" }
                else {
                    let want = row[3]!.array!.map { "\($0[0]!.string!)=\($0[1]!.double!)" }
                    let have = s.reasons.map { "\($0.signal)=\($0.delta)" }
                    if want != have { problem = "stream \(row[0]!.int!) reasons expected \(want) got \(have)" }
                    else {
                        let wantSources = row[4]?.array?.compactMap(\.string)
                        if wantSources != s.stream.sources { problem = "stream \(row[0]!.int!) sources expected \(String(describing: wantSources)) got \(String(describing: s.stream.sources))" }
                    }
                }
            }
            if problem == nil {
                let primary = result.picker.primary.map { tag($0.parsed) }
                if primary != out["primary"]?.int { problem = "primary expected \(String(describing: out["primary"]?.int)) got \(String(describing: primary))" }
            }
            if problem == nil {
                let want = Dictionary(uniqueKeysWithValues: out["byTier"]!.object!.map { ($0.key, $0.value.int!) })
                let have = Dictionary(uniqueKeysWithValues: result.picker.byTier.map { ($0.key.rawValue, tag($0.value.parsed)) })
                if want != have { problem = "tiers expected \(want) got \(have)" }
            }
            if problem == nil {
                let want = out["rejected"]!.array!.map { "\($0[0]!.int!):\($0[1]!.string!)" }
                let have = result.rejected.map { "\(tag($0.stream)):\($0.reason)" }
                if want != have { problem = "rejected expected \(want) got \(have)" }
            }
            if let problem { failures.append("scenario \(n) (\(sc["w"]!["t"]!.string!)): \(problem)") }
        }
        #expect(scenarios.count >= 190)
        #expect(rankedTotal > 1200)
        #expect(failures.isEmpty, "\(failures.count) of \(scenarios.count) differ:\n\(failures.prefix(10).joined(separator: "\n"))")
    }
}
