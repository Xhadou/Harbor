import Foundation
import Synchronization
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
        let search = AddonClient(http: http).answers((1...4).map(addon), type: "movie", id: "tt1", choices: choices)
        var got: [Int: AddonAnswer] = [:]
        for await a in search.answers { got[a.place] = a }
        #expect(search.asked == 4)
        #expect(got[0]?.streams.count == 1 && got[0]?.failure == nil)
        #expect(got[1]?.failure == .refused && got[2]?.failure == .unreachable && got[3]?.failure == .timedOut)
        #expect(got.values.allSatisfy { !$0.name.contains("secret") })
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
        let held = RankedSources.found(all, for: asked, choices: StreamChoices(), debrids: [.init(slug: .tb, cachedHashes: [hash])], clock: clock)
        #expect(held.playable.first?.parsed.heldByDebrid == true && held.playable.first?.parsed.playsFromPeers == false)
        #expect(held.primary?.parsed.heldByDebrid == true)
    }
}

struct TorBoxDebridTests {
    private let t = TorrentSource(infoHash: String(repeating: "AB", count: 20))
    private func box(_ http: StubHTTP) -> TorBoxDebrid { TorBoxDebrid(key: "k y", http: http, base: "https://t.test", pause: .milliseconds(1)) }

    @Test func asksWhatIsCachedInBatches() async {
        let known = String(repeating: "ab", count: 20)
        let http = StubHTTP { r in HTTPResponse(200, r.url.contains(known) ? #"{"success":true,"data":{"\#(known)":{"hash":"\#(known.uppercased())"},"ffff":{"name":"x"}}}"# : #"{"success":true,"data":null}"#) }
        let some = (0..<30).map { String(format: "%040x", $0) } + [known.uppercased()]
        #expect(await box(http).cached(some) == [known])
        #expect(http.sent.count == 2 && http.sent.allSatisfy { $0.headers["Authorization"] == "Bearer k y" })
    }

    @Test func playsTheEpisodeOfAPackOnceItIsThere() async throws {
        let turns = Counter()
        let http = StubHTTP { r in
            if r.url.contains("createtorrent") { return HTTPResponse(200, #"{"success":true,"data":{"torrent_id":7}}"#) }
            if r.url.contains("requestdl") { return HTTPResponse(200, #"{"success":true,"data":"https://cdn.test/file"}"#) }
            if r.url.contains("mylist?id=7") {
                return HTTPResponse(200, #"{"success":true,"data":{"id":7,"download_finished":\#(turns.next() > 1),"files":[{"id":0,"name":"Show/Show.S01E01.mkv","size":9},{"id":4,"name":"Show/Show.S01E02.mkv","size":5}]}}"#)
            }
            return HTTPResponse(200, #"{"success":true,"data":[]}"#)
        }
        #expect(try await box(http).link(t, episode: EpisodeHint(season: 1, episode: 2)) == "https://cdn.test/file")
        #expect(http.sent.contains { $0.url.contains("file_id=4") && $0.url.contains("token=k%20y") })
        #expect(http.sent.first { $0.method == "POST" }?.bodyText.contains("as_queued=false") == true)
        await #expect(throws: TorBoxDebrid.Failure.wrongEpisode) { try await box(http).link(t, episode: EpisodeHint(season: 1, episode: 9)) }
    }

    @Test func fetchesOnlyWhatTheAccountHasNot() async throws {
        let has = StubHTTP { _ in HTTPResponse(200, #"{"success":true,"data":[{"id":3,"hash":"\#(String(repeating: "ab", count: 20))","download_state":"downloading"}]}"#) }
        try await box(has).queue(t)
        #expect(has.sent.count == 1)
        let hasNot = StubHTTP { r in HTTPResponse(200, r.method == "POST" ? #"{"success":true,"data":{"queued_id":9}}"# : #"{"success":true,"data":[]}"#) }
        try await box(hasNot).queue(t)
        #expect(hasNot.sent.last?.bodyText.contains("as_queued=true") == true)
        #expect(has.sent.allSatisfy { !$0.url.contains("controltorrent") })
        let refused = StubHTTP { _ in HTTPResponse(403, "") }
        await #expect(throws: TorBoxDebrid.Failure.unauthorized) { try await box(refused).queue(t) }
    }
}

private final class Counter: Sendable {
    private let n = Mutex(0)
    func next() -> Int { n.withLock { $0 += 1; return $0 } }
}
