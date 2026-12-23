import Foundation
import Testing
@testable import HarborKit

private func near(_ a: Double, _ b: Double, _ within: Double = 1e-6) -> Bool { a == b || abs(a - b) <= within }
private func number(_ j: JSON?) -> Double { j?.string == "inf" ? .infinity : j?.double ?? .nan }

private func transform(_ j: JSON?) -> SyncTransform? {
    guard let o = j?.object else { return nil }
    if o.string("kind") == "affine" { return .affine(offset: number(o["offsetSec"]), ratio: number(o["ratio"])) }
    return .piecewise(o.array("segments")!.compactMap(\.object).map { .init(from: number($0["fromSec"]), to: number($0["toSec"]), offset: number($0["offsetSec"]), ratio: number($0["ratio"])) })
}

private func same(_ a: SyncTransform?, _ b: SyncTransform?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    guard a.isAffine == b.isAffine, a.segments.count == b.segments.count else { return false }
    return zip(a.segments, b.segments).allSatisfy { near($0.from, $1.from) && near($0.to, $1.to) && near($0.offset, $1.offset) && near($0.ratio, $1.ratio) }
}

private func cues(_ j: JSON) -> [SubCue] { j.array!.map { SubCue(start: $0.at(0).double!, end: $0.at(1).double!, text: $0.at(2).string!) } }

private func quality(_ o: JSON.Object?) -> SyncQuality { SyncQuality(match: o!.double("ncc")!, coverage: o!.double("coverage")!, z: o!.double("z")!) }

private func measurement(_ j: JSON?) -> SyncMeasurement {
    let o = j!.object!
    if let r = o.string("reason") { return .unknown(.init(rawValue: r)!) }
    return .measured(quality(o.object("value")), o.object("validation").map { .init(ids: $0["windowIds"]!.strings) })
}

private func ranges(_ j: JSON?) -> [ClosedRange<Double>] { j!.array!.map { $0.at(0).double!...$0.at(1).double! } }

/// The Swift port beside what the released app's own code answered (scripts/native-subtitle-sync-goldens.mjs).
struct SubtitleSyncTests {
    static let recorded: (all: JSON.Object, films: [[SubCue]]) = {
        let o = try! fixture("subtitles-sync").object!
        return (o, o.array("films")!.map(cues))
    }()
    private var all: JSON.Object { Self.recorded.all }
    private var films: [[SubCue]] { Self.recorded.films }
    private func cases(_ name: String) -> [(Int, JSON.Object)] { all.array(name)!.compactMap(\.object).enumerated().map { ($0.offset, $0.element) } }
    private func film(_ o: JSON.Object, _ key: String) -> [SubCue] { films[o.int(key)!] }

    @Test func correctionsFromAnchors() {
        for (i, c) in cases("fits") {
            let got = SyncFit(c.array("anchors")!.map { SyncAnchor($0.at(0).double!, $0.at(1).double!, weight: $0.at(2).double!) }), want = c.object("out")
            #expect(same(got?.transform, transform(want?["transform"])), "fit \(i)")
            #expect(got?.model.rawValue == want?.string("model"), "fit \(i)")
            guard let got, let want else { continue }
            #expect(near(got.median, want.double("residualMedianSec")!) && near(got.spread, want.double("residualMadSec")!) && near(got.worst, want.double("maxResidualSec")!), "fit \(i)")
            #expect(got.anchors == want.int("anchorCount") && got.inliers == want.int("inlierCount"), "fit \(i)")
        }
    }

    @Test func theGateDecidesTheSame() {
        for (i, c) in cases("gates") {
            let o = c.object("in")!, conf = o.object("confidence")!
            var g = SyncGate(transform: transform(o["transform"])!, confidence: SyncConfidence(chance: conf.double("pCorrect")!, conflict: conf.double("conflictK")!, voices: conf.int("agreeingSignals")!),
                             before: measurement(o["qualityBefore"]), after: measurement(o["qualityAfter"]), mayApply: o.bool("structuralAutoApplyEnabled")!, format: .init(rawValue: o.string("subtitleFormat")!))
            g.bounds.maxOffset = o.double("maxOffset")!
            g.exact = o.bool("exactIdentity")!; g.exactFile = o.string("candidateKind") == "exact-file-hash"
            g.fitWindows = o["fitWindowIds"]?.strings ?? []; g.words = o.double("asrWordMatch"); g.runtimeFits = o.bool("priorRuntimeOk")
            g.alreadyGood = o.bool("inputAlreadyGood")!; g.mustImprove = o.bool("requireImprovement")!; g.floor = o.double("offerFloor")
            for (d, key) in [(g.decide(), "out"), (g.bestEffort(), "best")] {
                let w = c.object(key)!
                #expect("\(d.outcome)" == w.string("decision") && d.rule == w.string("bindingRule") && d.reason == w.string("reason"), "gate \(i) \(key): \(d) / \(w)")
            }
        }
    }

    @Test func signalsAddUpTheSame() {
        for (i, c) in cases("fusions") {
            let got = SyncConfidence(c.array("signals")!.compactMap(\.object).map {
                SyncSignal(.init(rawValue: $0.string("tier")!)!, raw: $0.double("rawScore")!, cleared: $0.bool("clearedFloor")!, reliability: $0.double("reliability"), group: $0.string("independenceGroup"),
                           against: $0.double("supportsWrong"), weakCrowd: $0.string("crowdTier") == "C")
            }), want = c.object("out")!
            #expect(near(got.chance, want.double("pCorrect")!) && near(got.conflict, want.double("conflictK")!) && got.voices == want.int("agreeingSignals"), "signals \(i): \(got) / \(want)")
        }
    }

    @Test func linesReadTheSame() {
        for (_, c) in cases("words") {
            let raw = c.string("raw")!
            #expect(SyncWords.line(raw, "en") == c.string("en"), "\(raw)")
            #expect(SyncWords.line(raw, "ar") == c.string("ar"), "\(raw)")
            #expect(SyncWords.isDialogue(raw) == c.bool("spoken"), "\(raw)")
        }
        for (i, c) in cases("lineMatches") {
            let windows = c["windows"]!.array!.map { films[$0.int!] }
            let got = SyncWords.matches(film(c, "own"), windows, "en"), want = c.array("out")!
            #expect(got.count == want.count, "lines \(i)")
            for (a, b) in zip(got, want.compactMap(\.object)) { #expect(near(a.source, b.double("sourceSec")!) && near(a.target, b.double("targetSec")!), "lines \(i)") }
        }
    }

    @Test func anotherFilmsSubtitleIsNoticed() {
        for (i, c) in cases("contents") {
            let got = SyncContent(film(c, "cues"), duration: c.double("duration")!, langs: c["langs"]!.strings)
            #expect(got.impossible == c.bool("hard") && near(got.against, c.double("against")!), "content \(i): \(got) / \(c)")
        }
    }

    @Test func scenesToListenTo() {
        for (i, c) in cases("scenes") {
            let position = c.double("position")!
            let got = SyncScene.near(position, film(c, "cues"), duration: c.double("duration")!, length: c.double("length")!,
                                     buffered: c.array("buffered")?.compactMap(\.object).map { $0.double("start")!...$0.double("end")! })
            let want = c.array("out")!.compactMap(\.object)
            #expect(got.count == c.int("count"), "scenes \(i)")
            for (a, b) in zip(got, want) { #expect(near(a.start, b.double("startSec")!) && near(a.end, b.double("endSec")!) && a.lines == b.int("dialogueCount") && near(a.distance, b.double("distanceFromPlaybackSec")!), "scenes \(i)") }
            let retry = got.first.flatMap { SyncScene.retry(got, position: position, after: $0.start)?.start }
            #expect(retry == c.double("retry"), "scenes \(i)")
        }
        for w in all.array("windows")! {
            let got = SyncRun.windows(w.at(0).double!), want = w.at(1).array!.compactMap(\.object)
            #expect(got.count == want.count && zip(got, want).allSatisfy { near($0.start, $1.double("startSec")!) && near($0.length, $1.double("lenSec")!) })
        }
    }

    @Test func speechAgainstAnotherLanguage() {
        for (i, c) in cases("speeches") {
            let speech = ranges(c["speech"]), own = ranges(c["own"]), windows = c.array("windows")!.compactMap(\.object).map { SyncSpan(start: $0.double("startSec")!, length: $0.double("lenSec")!) }
            #expect(SyncSpeech.sceneOffset(speech, own, windows) == c.double("scene"), "speech \(i)")
            let whole = SyncSpeech.filmTransform(speech, own, windows, maxLag: 30, duration: c.double("duration")!)
            #expect(same(whole, transform(c["film"])), "speech \(i): \(String(describing: whole)) / \(String(describing: c["film"]))")
        }
    }

    @Test func subtitlesInsideTheFilm() {
        for (i, c) in cases("tracks") {
            let t = c.array("tracks")!.compactMap(\.object).map { SyncReference.Track(lang: $0.string("lang"), codec: $0.string("codec"), label: $0.string("label"), forced: $0.bool("forced")!) }
            #expect(SyncReference.choose(t, for: c.string("lang"), anyLanguage: c.bool("any")!) == c.int("out"), "track \(i)")
        }
        for (i, c) in cases("references") {
            let own = film(c, "own"), duration = c.double("duration")!, focus = c.double("focus")!
            let spans = SyncReference.windows(duration, focus: focus), want = c.array("windows")!.compactMap(\.object)
            #expect(spans.count == want.count && zip(spans, want).allSatisfy { near($0.start, $1.double("startSec")!) && near($0.length, $1.double("lenSec")!) }, "reference \(i)")
            let regions = zip(spans, c["regions"]!.array!).map { SyncReference.Region($0, films[$1.int!]) }, lines = regions.map(\.cues)
            check(SyncReference.whole(own, lines, "en", duration), c.object("whole"), "reference \(i)")
            check(SyncReference.scene(own, lines, "en", focus), c.object("scene"), "reference \(i), the scene")
            check(SyncReference.timingFit(own, regions, duration: duration), c.object("timing"), "reference \(i), its timing")
        }
    }

    private func check(_ got: SyncReference.Fit?, _ want: JSON.Object?, _ what: String) {
        #expect((got == nil) == (want == nil), "\(what): \(String(describing: got)) / \(String(describing: want))")
        guard let got, let want else { return }
        #expect(same(got.transform, transform(want["transform"])), "\(what): \(got) / \(want)")
        #expect(got.lines == want.int("matchCount") && got.heldOut == want.int("heldOutCount") && got.regions == want.int("regionCount"), "\(what): \(got) / \(want)")
        #expect(near(got.median, want.double("medianErrorSec")!) && near(got.p90, want.double("p90ErrorSec")!) && near(got.change, want.double("maximumChangeSec")!), "\(what): \(got) / \(want)")
        #expect(got.aligned == want.bool("alreadyAligned") && got.strong == want.bool("strongOffset") && got.sceneOnly == want.bool("localOnly"), "\(what): \(got) / \(want)")
    }

    @Test func twoLanguagesLineByLine() {
        for (i, c) in cases("aligned") {
            let got = SyncAlign(film(c, "own"), film(c, "other")), w = c.object("out")!
            #expect(near(got.coverage, w.double("targetCoverage")!) && near(got.pivotCoverage, w.double("pivotCoverage")!) && near(got.confidence, w.double("confidence")!), "align \(i): \(got.coverage) \(got.confidence) / \(w.double("targetCoverage")!)")
            let want = w.array("anchors")!.compactMap(\.object)
            #expect(got.anchors.count == want.count && zip(got.anchors, want).allSatisfy { near($0.source, $1.double("sourceSec")!) && near($0.target, $1.double("targetSec")!) }, "align \(i)")
            let r = w.object("regionCoverage")!
            #expect(zip(got.regions, ["beginning", "middle", "end"]).allSatisfy { near($0, r.double($1)!) }, "align \(i)")
        }
        for (i, c) in cases("pivotGates") {
            let o = c.object("in")!, r = o.object("regionCoverage")!, w = c.object("out")!
            let e = SyncPivot.Evidence(pivotMeasured: o.bool("pivotAudioValidated")!, pivotMatch: o.double("pivotAudioScore")!, pivotCoverage: o.double("pivotAudioCoverage")!,
                                       otherCut: o.bool("pivotWrongCut")! || o.bool("finalWrongCut")!, healthy: o.bool("pivotHealthy")!, anchors: o.int("anchorCount")!, coverage: o.double("targetCoverage")!,
                                       regions: ["beginning", "middle", "end"].map { r.double($0)! }, heldOutError: o.double("heldOutMedianResidualSec"), before: o.double("qualityBefore"), after: o.double("qualityAfter"))
            let got = SyncPivot.judge(e)
            #expect("\(got.outcome)" == w.string("decision") && got.reason == w.string("reason") && got.rule == w.string("bindingRule"), "pivot \(i): \(got) / \(w)")
        }
        for (i, c) in cases("pivotRanks") {
            let all = c.array("in")!.compactMap(\.object).map { SyncPivot.Candidate(id: $0.string("id")!, lang: $0.string("language")!, exact: $0.bool("exactRelease")!, release: $0.double("releaseScore")!, risk: $0.double("wrongEditionRisk")!, popularity: $0.double("popularity")!) }
            #expect(SyncPivot.rank(all, for: "en").map(\.id) == c["out"]?.strings, "pivot rank \(i)")
        }
        for (_, c) in cases("health") {
            let text = c.string("text")!, later = text.isEmpty ? "سطر" : text
            let all = (0..<12).map { (i: Int) -> SubCue in SubCue(start: Double(i * 4), end: Double(i * 4 + 2), text: i > 0 ? later : text) }
            #expect(SyncPivot.isHealthy(all, "ar", text: all.map(\.text).joined(separator: "\n")) == c.bool("ar"), "\(text)")
        }
    }

    @Test func whatOthersSay() {
        for (i, c) in cases("consensus") {
            let own = SyncConsensus.Peer(film(c, "own"), lang: "en")!
            // Fetched together: put back in the order they were found.
            let peers = c.array("peers")!.compactMap(\.object).compactMap { o -> SyncConsensus.Peer? in
                var p = SyncConsensus.Peer(film(o, "cues"), lang: "en")
                p?.url = o.string("url")!; p?.source = o.string("source")!; p?.format = .srt
                return p
            }
            let got = SyncConsensus.judge(own, peers), w = c.object("out")!
            #expect(got.verdict.rawValue == w.string("verdict") && near(got.agreement, w.double("agreement")!) && got.best?.url == w.object("bestCandidate")?.string("url"), "others \(i): \(got.verdict) / \(w.string("verdict")!)")
            let want = w.array("textAnchors") ?? []
            #expect(got.anchors?.count ?? 0 == want.count && zip(got.anchors ?? [], want).allSatisfy { near($0.source, $1.at(0).double!) && near($0.target, $1.at(1).double!) }, "others \(i)")
        }
    }

    @Test func syncingByLines() {
        for (i, c) in cases("byLines") {
            let points = c.array("points")!.map { SyncByLines.Point(line: $0.at(0).double!, heard: $0.at(1).double!) }
            let parts = c.array("parts")!.compactMap(\.object).map { SyncByLines.Part(lines: $0.int("startIdx")!...$0.int("endIdx")!, offset: $0.double("offsetSec")!) }
            let got = SyncByLines.apply(film(c, "cues"), points, nudge: c.double("nudge")!, parts: parts), want = c.array("out")!
            #expect(got.count == want.count && zip(got, want).allSatisfy { near($0.start, $1.at(0).double!) && near($0.end, $1.at(1).double!) }, "lines \(i)")
        }
        for (i, c) in cases("rewritten") {
            let got = transform(c["transform"])!.apply(film(c, "cues")), want = c.array("out")!
            #expect(got.count == want.count && zip(got, want).allSatisfy { near($0.start, $1.at(0).double!) && near($0.end, $1.at(1).double!) && $0.text == $1.at(2).string }, "rewritten \(i)")
        }
        for (i, c) in cases("delays") {
            #expect(startingDelay(external: c.bool("external"), saved: c.double("saved"), savedExternal: c.string("kind").map { $0 == "external" }) == c.double("out"), "delay \(i): \(c)")
        }
    }

    @Test func partsKeptOutOfAFitMustBeNamed() {
        for (i, c) in cases("scores") {
            let n = c.object("native")!, w = c.object("out")!
            func windows(_ j: JSON?) -> [SyncWindow] { (j?.array ?? []).compactMap(\.object).map { SyncWindow(id: $0.string("id")!, from: $0.double("fromSec")!, to: $0.double("toSec")!) } }
            var s = SyncScore(match: n.double("ncc")!, coverage: n.double("coverage")!, z: n.double("z")!)
            s.ids = n["windowIds"]!.strings; s.windows = windows(n["windows"]); s.provenance = n.string("provenance"); s.asked = n.string("requestProvenance")
            let check = c.object("request").map { SyncCheck(without: $0["excludeWindowIds"]?.strings ?? [], windows: windows($0["validationWindows"]), provenance: $0.string("validationProvenance")) }
            let got = SyncMeasuring.measurement(s, check, torrent: c.string("source") == "torrent")
            #expect(got.quality?.match == w.double("ncc") && got.reason?.rawValue == w.string("reason") && got.heldOut?.ids == w["ids"]?.array.map { $0.compactMap(\.string) }, "score \(i): \(got) / \(w)")
        }
    }

    @Test func savedCorrectionsReadAndWriteAlike() throws {
        let k = all.object("kept")!, own = film(k, "cues"), store = MemoryStore()
        let doc = k.string("document")!
        store.set(doc, for: SyncSaved.key)
        let s = SyncSaved(store)
        #expect(SyncSaved.media("tt1", season: 1, episode: 2, infoHash: "ABC", file: nil, release: nil, url: "http://127.0.0.1:1/stream/abc/0") == k.string("mediaKey"))
        #expect(SyncSaved.audio(0, lang: "eng", codec: "eac3", title: nil) == k.string("audioKey"))
        let a = try #require(s.find(media: k.string("mediaKey")!, audio: k.string("audioKey")!, cues: own))
        #expect(a.transform == .affine(offset: -2.71, ratio: 1) && a.verified)
        // Written again from nothing, the document is the same one.
        let fresh = MemoryStore(), w = SyncSaved(fresh), now = 1_700_000_000_000
        w.keep(media: k.string("mediaKey")!, audio: k.string("audioKey")!, cues: own, .affine(offset: -2.71, ratio: 1), focus: nil, verified: true, embedded: false, now: now)
        w.keep(media: #"["tt2",null,null,["url","file:///a/ü.mkv"]]"#, audio: k.string("audioKey")!, cues: own,
               .piecewise([.init(from: 0, to: 100, offset: 1, ratio: 1), .init(from: 100, to: .infinity, offset: 2, ratio: 1)]), focus: 120.5, verified: false, embedded: true, now: now)
        let x = try JSON(parsing: fresh.string(SyncSaved.key)!), y = try JSON(parsing: doc)
        #expect(x == y, "\(x.serialized)\n\(y.serialized)")
    }

    @Test func theViewersOwnServer() async {
        for (i, c) in cases("crowd") {
            var f = SyncRequest(url: "", kind: .http, duration: 300.25, cues: film(c, "cues"))
            f.hash = "0123456789abcdef"; f.imdb = "tt1234567"
            let stub = SubtitleStub { _ in SubtitleAnswer( body: c["answer"]!.data) }
            let crowd = SyncCrowd(settings: JSON.Object([("communitySyncUrl", "https://sync.example//")]), http: stub, memory: .init())!
            let got = await crowd.look(f), w = c.object("out")
            #expect(stub.asked.first?.url == c.string("lookup"), "crowd \(i)")
            #expect(same(got?.transform, transform(w?["transform"])) && got?.raw == w?.double("rawScore") && got?.votes == w?.int("votes") && got?.tier == w?.string("tier"), "crowd \(i): \(String(describing: got)) / \(String(describing: w))")
            #expect(SyncCrowd.report(f, .affine(offset: -2.7104, ratio: 1), sure: 0.91) == c["body"], "crowd \(i)")
        }
        #expect(SyncCrowd(settings: JSON.Object([("communitySyncUrl", "https://sync.example"), ("communitySyncOptOut", true)]), http: SubtitleStub { _ in nil }, memory: .init()) == nil)
        #expect(SyncCrowd(settings: JSON.Object([("communitySyncUrl", " ")]), http: SubtitleStub { _ in nil }, memory: .init()) == nil)
    }

    @Test func whatToSayOfThePlayer() {
        for c in all.array("codes")! { #expect(SyncPlayback.timeline(c.at(0).string!)?.errorDescription == c.at(1).string) }
        for c in all.array("readable")! { #expect(SyncPlayback.canReadAgain(c.at(0).string!) == c.at(1).bool, "\(c)") }
    }

    // MARK: The whole decision

    @Test func wholeRunsDecideTheSame() async throws {
        let o = try #require(try fixture("subtitles-sync-runs").object), index = o.array("index")!.compactMap(\.int), films = o.array("films")!.map(cues)
        for (i, c) in o.array("runs")!.compactMap(\.object).enumerated() {
            let s = c.object("in")!, w = c.object("out")!
            var f = SyncRequest(url: "x", kind: .init(rawValue: s.string("kind")!)!, duration: s.double("duration")!, cues: films[index.firstIndex(of: s.int("own")!)!])
            f.audioLang = s.string("audioLang"); f.subtitleLang = s.string("subLang"); f.preferredLangs = ["en"]; f.languages = ["en"]
            f.format = .init(rawValue: s.string("format")!); f.runtime = s.double("runtime")
            let got = await SyncRun(f, Self.ports(s), tryHarder: s.bool("hard")!, mayApply: s.bool("mayApply")!).run()
            let what = "run \(i): \(got.decision) \(got.steps) / \(w)"
            #expect("\(got.decision.outcome)" == w.string("decision") && got.decision.rule == w.string("rule") && got.decision.reason == w.string("reason"), "\(what)")
            #expect(near(got.decision.chance, w.double("chance")!), "\(what)")
            #expect(same(got.candidate, transform(w["candidate"])), "\(what) candidate \(String(describing: got.candidate))")
            #expect(got.swap?.url == w.string("swap") && got.bestEffort == w.bool("best"), "\(what)")
            #expect(Set(got.steps.map(\.rawValue)) == Set(w["tiers"]!.strings), "\(what)")
            #expect(SyncRun.shouldPivot(got) == w.bool("pivot") && SyncRun.shouldListen(got, f.kind) == w.bool("listen") && SyncRun.rank(got) == w.int("score"), "\(what)")
        }
    }

    private static func ports(_ s: JSON.Object) -> SyncPorts {
        let swapCues = (0..<5).map { (i: Int) -> SubCue in SubCue(start: Double(i * 2 + 1), end: Double(i * 2 + 2), text: "x") }
        let held = SyncMeasurement.HeldOut(ids: ["validation-middle-a", "validation-middle-b"])
        func measured(_ j: JSON?) -> SyncMeasurement {
            if let r = j?.string { return .unknown(.init(rawValue: r)!) }
            return .measured(quality(j!.object), held)
        }
        let hash = s.object("hash"), before = measured(s["before"]), after = measured(s["after"]), swapAfter = hash.map { measured($0["swapAfter"]) }
        var p = SyncPorts(measure: { (f: SyncRequest, t: SyncTransform, _: SyncCheck?) async -> SyncMeasurement in
            if f.cues.count == swapCues.count { return swapAfter! }
            return t == .identity ? before : after
        })
        let weak = s.bool("weak")!
        p.notes = { weak ? ["vad:low-confidence-ncc-0.31"] : [] }
        if let hash {
            p.hash = { _ in SyncHashHit(raw: hash.double("raw")!, swap: hash.bool("swap")! ? SyncSwap(url: "os:file:5", format: .srt) : nil) }
            p.swapCues = { _ in hash.bool("swapCues")! ? swapCues : nil }
        }
        if let c = s.object("crowd") { p.crowd = { _ in SyncCrowdHit(transform: .affine(offset: c.double("offset")!, ratio: 1), raw: c.double("raw")!, votes: c.int("votes")!, tier: c.string("tier")!) } }
        if let o = s.object("others") {
            let anchors = o.array("anchors")?.map { SyncAnchor($0.at(0).double!, $0.at(1).double!) }
            p.others = { _ in SyncOthers(verdict: .init(rawValue: o.string("verdict")!)!, best: o.bool("best")! ? SyncSwap(url: "https://x/y.srt", format: .srt) : nil, agreement: o.double("agreement")!, anchors: anchors) }
        }
        let v = s.object("speech"), windows = v?["windows"]?.strings ?? []
        if let v { p.speech = { _, _ in SyncSpeechFit(transform: .affine(offset: v.double("offset")!, ratio: v.double("ratio")!), raw: v.double("raw")!, quality: SyncQuality(match: v.double("raw")!, coverage: v.double("coverage")!, z: 8), windows: windows) } }
        if let q = s.object("pieces") {
            p.pieces = { _, _ in SyncSpeechFit(transform: .piecewise([.init(from: 0, to: 700, offset: 0, ratio: 1), .init(from: 700, to: .infinity, offset: q.double("offset")!, ratio: 1)]), raw: q.double("raw")!,
                                               quality: SyncQuality(match: q.double("raw")!, coverage: 0.8, z: 8), windows: windows) }
        }
        if let h = s.object("heard") {
            let said = h.array("phrases")!.compactMap(\.object).map { SyncPhrase(start: $0.double("start")!, end: $0.double("end")!, text: $0.string("text")!) }
            p.transcribe = { _, _ in SyncTranscript(phrases: said, lang: h.string("lang")) }
        }
        return p
    }
}

/// The parts that ask outside, with stand-ins.
struct SubtitleSyncAskingTests {
    @Test func theVeryFileIsKnownByItsHash() async {
        func row(_ file: Int, trusted: Bool, downloads: Int, imdb: Int = 1234567) -> JSON {
            ["attributes": ["language": "en", "download_count": JSON(downloads), "moviehash_match": true, "from_trusted": .bool(trusted), "feature_details": ["imdb_id": JSON(imdb)], "files": [["file_id": JSON(file)]]]]
        }
        let rows: JSON = ["data": [row(1, trusted: false, downloads: 900), row(2, trusted: true, downloads: 3), row(3, trusted: true, downloads: 9, imdb: 7)]]
        let stub = SubtitleStub { r in
            r.url.hasSuffix("/download") ? SubtitleAnswer(body: (["link": "https://files.example/2.srt"] as JSON).data) : SubtitleAnswer(body: rows.data)
        }
        var f = SyncRequest(url: "", kind: .http, duration: 600, cues: [])
        f.languages = ["en"]; f.imdb = "tt1234567"
        let h = SyncHash(key: "KEY", http: stub, memory: .init())
        let hit = await h.look(f, hash: "0123456789abcdef")
        #expect(hit?.swap?.url == "os:file:2" && hit?.raw == 1)
        _ = await h.look(f, hash: "0123456789abcdef")
        #expect(stub.asked.count == 1, "an answer is kept")
        #expect(await h.address("os:file:2") == "https://files.example/2.srt")
        #expect(await h.address("https://x/y.srt") == "https://x/y.srt")
        #expect(stub.asked.allSatisfy { $0.headers["Api-Key"] == "KEY" && !$0.url.contains("KEY") })

        let busy = SubtitleStub { _ in SubtitleAnswer(status: 429, headers: ["Retry-After": "60"], body: Data()) }
        let b = SyncHash(key: "KEY", http: busy, memory: .init())
        #expect(await b.look(f, hash: "0123456789abcdef") == nil)
        #expect(await b.look(f, hash: "fedcba9876543210") == nil)
        #expect(busy.asked.count == 1, "asked to wait, it waits")
    }

    @Test func nativeErrorsAreSortedWithoutTheirAddress() {
        struct Said: LocalizedError { var errorDescription: String? }
        let cases: [(String, SyncMeasurement.Unknown, [String])] = [
            ("ffmpeg-failed:http-auth https://secret", .noAudio, ["audio:http-auth"]), ("scoring-timeout", .timeout, ["audio:scoring-timeout"]),
            ("scoring-too-few-cues-in-sampled-windows", .tooLittle, ["audio:sampled-windows-too-few-cues"]), ("ffmpeg-unavailable", .noFFmpeg, []),
            ("not supported", .unsupported, []), ("https://secret broke", .failed, []),
        ]
        for (text, want, noted) in cases {
            var notes: [String] = []
            #expect(SyncListening.unknown(Said(errorDescription: text)) { notes.append($0) } == want, "\(text)")
            #expect(notes == noted, "\(text)")
        }
    }

    /// A German subtitle on an English film: held against an English one that sits on the sound.
    @Test func overAnotherLanguage() async throws {
        let film = SubtitleSyncTests.recorded
        let o = try #require(film.all.array("aligned")!.compactMap(\.object).first { film.films[$0.int("own")!].count > 60 })
        let c = (film.films[o.int("own")!], film.films[o.int("other")!])
        // How far apart the released app's own alignment has the two.
        let apart = SyncMath.median(o.object("out")!.array("anchors")!.compactMap(\.object).map { $0.double("targetSec")! - $0.double("sourceSec")! })
        var f = SyncRequest(url: "x", kind: .local, duration: 1200, cues: c.0.map { SubCue(start: $0.start + 5, end: $0.end + 5, text: $0.text) })
        f.audioLang = "en"; f.subtitleLang = "de"; f.format = .srt
        let ports = SyncPorts(measure: { film, t, check in
            let ids = check.map { $0.windows.isEmpty ? ["validation-middle-a", "validation-middle-b"] : $0.windows.map(\.id) } ?? []
            let own = film.subtitleLang == "en" || t != .identity
            return .measured(SyncQuality(match: own ? 0.8 : 0.2, coverage: 0.9, z: 9), .init(ids: ids, provenance: SyncMeasuring.direct, asked: check?.provenance))
        })
        let p = SyncPivot(film: f, ports: ports, search: { _ in [.init(id: "a", lang: "en", exact: true, release: 1), .init(id: "b", lang: "fr", exact: true, release: 1)] },
                          fetch: { _ in SyncPivot.Prepared(cues: c.1, healthy: true) })
        let got = try #require(await p.run())
        #expect(got.decision.outcome == .offer && got.decision.rule == "pivot-safety-ceiling")
        #expect(got.candidate!.isAffine && abs(got.candidate!.lead.offset - (apart - 5)) < 0.3, "\(String(describing: got.candidate)) / \(apart)")
    }
}
