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
        let other = source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url: "https://x.test/2"), mine = source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group: "g")
        #expect(!ready(4.9, [other], c, start: 5) && !ready(4.9, [other], c, start: 12))
        #expect(ready(2, [other], c, start: 3, answered: ["a", "e"]))
        #expect(ready(0, [mine], c, answered: ["e"], resumes: true) && !ready(0, [mine], c, answered: ["e"]))
    }

    @Test func waitsForTheAddonOfLastTimeOnlySoLong() {
        var c = show
        c.played = PlayedSource(source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e", group: "g").parsed)
        let other = source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url: "https://x.test/2"), dead = source("Severance.S02E03.1080p.WEB-DL", url: nil, hash: String(repeating: "a", count: 40))
        func now(_ first: Double, _ answered: [String] = ["a"]) -> AutoSettle.Now { .init(sinceStart: first + 1, sinceFirst: first, asked: ["a", "b", "c", "e"], answered: answered) }
        let s = AutoSettle()
        #expect(s.awaitsLast(now(4.9), c, [other]) && !s.awaitsLast(now(5), c, [other]) && s.ready(now(5), c, [other]).go)
        #expect(s.ready(now(2), c, [other]).again.map { abs($0 - 3) < 0.001 } == true)
        // Started without it, and it is known that it was.
        #expect(s.lacksLast(now(5), c, [other]) && !s.lacksLast(now(5, ["a", "e"]), c, [other]))
        // Nothing else could start: then it is waited for as long as it takes.
        #expect(s.awaitsLast(now(20), c, [dead]) && s.awaitsLast(now(20), c, []))
        // The same release from another addon is as good.
        let same = source("⚡ Severance.S02E03.1080p.WEB-DL.H264-FLUX", "a")
        #expect(!s.awaitsLast(now(0.5), c, [same]) && s.ready(now(1.6), c, [same]).go)
        // A season that keeps to its source is given longer.
        c.series = c.played; c.locked = true
        #expect(s.awaitsLast(now(9.9), c, [other]) && !s.awaitsLast(now(10), c, [other]))
    }

    @Test func waitsForWhatTheServicesHoldOnlyWhereItIsNeeded() {
        var c = show
        c.played = PlayedSource(source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e").parsed)
        let s = AutoSettle(), other = source("Severance.S02E03.1080p.WEB-DL.H264-NTb", url: "https://x.test/2"), mine = source("Severance.S02E03.1080p.WEB-DL.H264-FLUX", "e")
        #expect(s.restForServices(c, [mine]) == 0 && s.restForServices(c, [other]) == AutoSettle.servicesGrace)
        #expect(s.restForServices(c, []) == nil && s.restForServices(c, [source("Severance 1080p WEB-DL")]) == nil)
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
