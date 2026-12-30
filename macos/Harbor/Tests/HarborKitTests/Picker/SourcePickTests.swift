import Synchronization
import Foundation
import Testing
@testable import HarborKit

/// Harbor's pick and its reasons, against modern-rules.ts and picker-utils.ts (scripts/native-picker-goldens.mjs).
struct SourcePickTests {
    private func words(_ r: PickReason) -> String {
        switch r {
        case .playedLast: "played-last"
        case .library(let p): "library \(p.joined(separator: "+"))"
        case .cached(let p): "cached \(p.joined(separator: "+"))"
        case .addonCached: "addon-cached"
        case .notCached(let p): "not-cached \(p ?? "-")"
        case .peers: "peers"
        case .mostSeeders(let r): "most-seeders \(r.rawValue)"
        case .exactEpisode: "exact-episode"
        case .batch: "batch"
        case .hdr(let f): "hdr \(f.joined(separator: "+"))"
        }
    }

    private func words(_ j: JSON) -> String {
        let kind = j["kind"]!.string!
        let more = j["providers"]?.array ?? j["formats"]?.array
        if let more { return "\(kind) \(more.map { $0.string! }.joined(separator: "+"))" }
        if kind == "not-cached" { return "not-cached \(j["provider"]?.string ?? "-")" }
        return j["resolution"]?.string.map { "\(kind) \($0)" } ?? kind
    }

    @Test func picksAndExplainsAsTheTypeScriptDoes() throws {
        let sources = try SourceTableGoldenTests().sources
        let golden = try Golden.load("picker-table")
        let names: [DebridSlug: PickDebrid] = [.tb: .init(slug: .tb, name: "TorBox", queues: true), .rd: .init(slug: .rd, name: "Real-Debrid", queues: false)]
        for (w, g) in golden["picks"]!.array!.enumerated() {
            let from = g["from"]!.int!
            let list = sources[from..<min(from + 60, sources.count)].enumerated().map { i, s in
                var s = s
                if JS.truthy(s.parsed.stream.infoHash) {
                    if i % 5 == 0 { s.parsed.cached[.tb] = true }
                    if i % 15 == 0 { s.parsed.inLibrary = [.tb: true] }
                }
                return s
            }
            let failed = Set(list.enumerated().filter { $0.offset % 4 == w % 4 }.map(\.element))
            let episode = g["episode"]?.object.map { WantedEpisode(season: $0.int("season"), episode: $0.int("episode")!, absolute: $0.int("absolute"), anySeason: $0.bool("anySeason")!) }
            let debrids = g["debrids"]!.array!.map { names[DebridSlug(rawValue: $0.string!)!]! }
            #expect(SourcePick.pick(list, preferred: g["preferred"]?.int.map { list[$0] }, ranked: list.reversed(), failed: failed) == g["pick"]?.int.map { list[$0] }, "from \(from)")
            for (i, want) in g["reasons"]!.array!.enumerated() {
                let got = SourcePick.reasons(list[i], in: list, episode: episode, playedLast: i % 9 == 0, debrids: debrids, streamsPeers: w % 2 == 0)
                #expect(got.map(words) == want.array!.map(words), "#\(from + i)")
            }
        }
    }

    @Test func holdsRowsUnderThePointer() throws {
        for g in try Golden.load("picker-table")["held"]!.array! {
            func list(_ k: String) -> [String] { g[k]!.array!.map { $0.string! } }
            let got = SourcePick.hold(list("shown"), list("incoming"), holding: g["holding"]!.bool!) { String($0.prefix(1)) }
            #expect(got.rows == list("rows") && got.changed == g["changed"]!.bool!)
        }
    }

    @Test func groupsWhatWasLeftOut() throws {
        let g = try Golden.load("picker-table")["leftOut"]!
        let got = SourcePick.leftOut(g["reasons"]!.array!.map { $0.string! })
        #expect(got.map { "\($0.label) \($0.count)" } == g["groups"]!.array!.map { "\($0["label"]!.string!) \($0["count"]!.int!)" })
        #expect(SourcePick.stillInCinemas(daysOut: 10, reasons: ["cinema-window-cam", "size-too-small-x", "scam-score-4"], found: 5))
        #expect(!SourcePick.stillInCinemas(daysOut: 120, reasons: ["cinema-window-cam", "size-too-small-x", "scam-score-4"], found: 5))
        #expect(!SourcePick.stillInCinemas(daysOut: 10, reasons: ["cinema-window-cam", "year-mismatch", "scam-score-4"], found: 5))
    }
}

struct SourceSearchTests {
    private let hash = String(repeating: "ab", count: 20)
    private func addon(_ n: Int) -> Addon { Addon(base: "https://a\(n).test/secret-\(n)", name: "Addon \(n)", resources: [.init(name: "stream", types: ["movie"], prefixes: nil)], id: "a\(n)") }
    private var clock: StreamClock { StreamClock(now: Date(timeIntervalSince1970: 1_760_000_000), year: 2025, timeZone: .gmt) }
    private var asked: StreamChoices.Asked { .init(type: "movie", id: "tt1", name: "Some Film", year: 2020) }

    @Test func saysWhichAddonsFailedAndHow() async throws {
        let http = StubHTTP { r in
            if r.url.contains("a1.") { return HTTPResponse(200, #"{"streams":[{"name":"x","url":"https://x.test/f.mkv"}]}"#) }
            if r.url.contains("a2.") { return HTTPResponse(500, "") }
            if r.url.contains("a3.") { throw Unreachable() }
            try await Task.sleep(for: .seconds(30))
            return HTTPResponse(200, "{}")
        }
        var choices = StreamChoices()
        choices.addonTimeout = 0.3
        let search = AddonClient(http: http).answers((1...4).map(addon), SourceQuestion(type: "movie", ids: ["tt1"]), choices: choices)
        var got: [Int: AddonAnswer] = [:]
        for await a in search.answers { got[a.place] = a }
        #expect(search.asked.count == 4)
        #expect(got[0]?.streams.count == 1 && got[0]?.failure == nil)
        #expect(got[1]?.failure == .refused && got[2]?.failure == .unreachable && got[3]?.failure == .timedOut)
        #expect(got.values.allSatisfy { !$0.name.contains("secret") })
    }

    @Test func anAddonAskedAheadIsNotAskedAgain() async throws {
        let calls = Mutex<[String: Int]>([:])
        let http = StubHTTP { r in
            let who = r.url.contains("a1.") ? "found" : r.url.contains("a2.") ? "nothing" : "fails"
            calls.withLock { $0[who, default: 0] += 1 }
            try await Task.sleep(for: .milliseconds(40))
            if who == "found" { return HTTPResponse(200, #"{"streams":[{"name":"x","url":"https://x.test/f.mkv"}]}"#) }
            return who == "nothing" ? HTTPResponse(200, #"{"streams":[]}"#) : HTTPResponse(500, "")
        }
        let client = AddonClient(http: http), ahead = AnswersAhead(), three = (1...3).map(addon)
        func search() async -> [Int: AddonAnswer] {
            var got: [Int: AddonAnswer] = [:]
            for await a in client.answers(three, SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices(), ahead: ahead).answers { got[a.place] = a }
            return got
        }
        await client.askAhead(three, SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices(), ahead)
        await client.askAhead(three, SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices(), ahead)
        // Still on their way: the search waits for those, and asks the one that failed itself.
        let got = await search()
        #expect(got[0]?.streams.count == 1 && got[1]?.failure == nil && got[2]?.failure == .refused)
        #expect(calls.withLock { $0 } == ["found": 1, "nothing": 1, "fails": 2])
        // An answer is given out once.
        _ = await search()
        #expect(calls.withLock { $0["found"] } == 2)
        // What found nothing isn't kept.
        await client.askAhead(three, SourceQuestion(type: "movie", ids: ["tt1"]), choices: StreamChoices(), ahead)
        while await ahead.awaited > 0 { try await Task.sleep(for: .milliseconds(10)) }
        _ = await search()
        #expect(calls.withLock { $0 } == ["found": 3, "nothing": 4, "fails": 5])
    }

    private func stream(_ name: String, url: String? = nil, page: String? = nil, torrent: Bool = false) -> AddonStream {
        var s = AddonStream(addonId: "a", addonName: "A")
        s.name = "A 1080p"; s.title = name; s.url = url; s.externalUrl = page; s.infoHash = torrent ? hash : nil
        return s
    }

    @Test func aTorrentTheServiceHoldsNeedsNoPeers() {
        let all = [stream("Some.Film.2020.1080p.WEB-DL.mkv 👤 0", torrent: true), stream("Some Film 2020 1080p WEB-DL", page: "https://p.test")]
        let without = RankedSources.found(all, for: asked, choices: StreamChoices(), clock: clock)
        #expect(without.all.map(\.parsed.stream.opensPage) == [true] && without.playable.isEmpty && without.raw == 2)
        let held = RankedSources.found(all, for: asked, choices: StreamChoices(), services: SourceServices(slugs: [.tb], holdings: [.init(slug: .tb, cachedHashes: [hash])]), clock: clock)
        #expect(held.playable.first?.parsed.heldByDebrid == true && held.playable.first?.parsed.playsFromPeers == false)
        #expect(held.primary?.parsed.heldByDebrid == true)
    }
}
