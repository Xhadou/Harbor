import Foundation
import Testing
@testable import HarborKit

/// When Play stops waiting for more addons (use-auto-fire.ts).
@Suite struct AutoSettleTests {
    private func source(_ title: String, _ addon: String = "a", url: String? = "https://x.test/1", hash: String? = nil, group: String? = nil) -> ScoredStream {
        var s = AddonStream(addonId: addon, addonName: addon)
        s.title = title; s.url = url; s.infoHash = hash
        if let group { var h = AddonStream.BehaviorHints(); h.bingeGroup = group; s.behaviorHints = h }
        let p = StreamParser.parse(s)
        return ScoredStream(parsed: p, score: 0, reasons: [], tier: StreamScoring.tier(of: p))
    }

    private var show: AutoChoice {
        var c = AutoChoice()
        c.name = "Severance"; c.season = 2; c.episode = 3
        return c
    }

    private func ready(_ first: Double?, _ order: [ScoredStream], _ c: AutoChoice, start: Double? = nil, answered: [String] = ["a"], of asked: [String] = ["a", "b", "c", "d", "e"], resumes: Bool = false) -> Bool {
        AutoSettle().ready(.init(sinceStart: start ?? first ?? 0, sinceFirst: first, asked: asked, answered: answered, resumes: resumes), c, order).go
    }

    @Test func waitsForTheRestOnlySoLong() {
        let exact = source("Severance.S02E03.1080p.WEB-DL.H264-NTb"), vague = source("Severance 1080p WEB-DL"), quick = source("⚡ Severance.S02E03.1080p.WEB-DL.H264-NTb")
        #expect(!ready(nil, [], show) && !ready(1.4, [exact], show) && ready(1.6, [exact], show))
        #expect(!ready(0.2, [quick], show) && ready(0.4, [quick], show))
        // Nothing says it is this episode: four seconds, or nearly all addons, or ten seconds in all.
        #expect(!ready(3.9, [vague], show))
        #expect(ready(1.6, [vague], show, answered: ["a", "b", "c", "d"]))
        #expect(ready(2, [vague], show, start: 10))
        #expect(ready(0, [], show, answered: ["a", "b", "c", "d", "e"]))
        // A torrent nobody holds can't start: nothing is settled by it.
        #expect(!ready(9, [source("Severance.S02E03.1080p.WEB-DL", url: nil, hash: String(repeating: "a", count: 40))], show, start: 11))
    }

    @Test func saysWhenToAskAgain() {
        let again = AutoSettle().ready(.init(sinceStart: 1, sinceFirst: 0.5, asked: ["a", "b"], answered: ["a"]), show, [source("Severance.S02E03.1080p.WEB-DL")]).again
        #expect(again.map { abs($0 - 1) < 0.001 } == true)
    }

    @Test func waitsForTheAddonOfLastTime() {
        var c = show
        c.played = PlayedSource(source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group: "g").parsed)
        let other = source("Severance.S02E03.1080p.WEB-DL.H264-NTb"), mine = source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group: "g")
        #expect(!ready(8, [other], c, start: 12))
        #expect(ready(8, [other], c, start: 12, answered: ["a", "e"]))
        #expect(ready(0, [mine], c, answered: ["e"], resumes: true) && !ready(0, [mine], c, answered: ["e"]))
    }

    @Test func onlyWhatIsKnownWhereTheRestIsPickedByHand() {
        var c = show
        let a = source("Severance.S02E03.1080p.WEB-DL.H264-NTb"), b = source("Severance.S02E03.720p.WEB-DL.H264-FLUX", url: "https://x.test/2")
        c.knownOnly = true
        #expect(c.candidates([a, b]).isEmpty)
        c.played = PlayedSource(b.parsed)
        #expect(c.candidates([a, b]) == [b])
        c.knownOnly = false
        #expect(c.candidates([a, b]) == [b, a])
        c.failed = [b.parsed.stream.sourceKey!]
        #expect(c.candidates([a, b]) == [a])
    }
}
