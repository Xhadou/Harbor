import Foundation

/// A film, the subtitle shown over it, and what is known of both.
public struct SyncRequest: Sendable {
    public enum Kind: String, Sendable { case local, http, hls, debrid, torrent }
    public var url: String
    public var headers: [String: String] = [:]
    public var infoHash: String?
    /// The film's place in its torrent, and where the viewer is: only what is already there can be listened to.
    public var torrentFile = 0
    public var position: Double?
    public var kind: Kind
    public var duration: Double
    public var cues: [SubCue]
    public var hash: String?
    public var size: Int?
    /// ffmpeg's name for the chosen audio, such as "0:a:1".
    public var audioMap: String?
    /// Names the native work, so that all of it can be stopped at once.
    public var session: String?
    public var audioLang: String?
    public var subtitleLang: String?
    public var preferredLangs: [String] = []
    public var languages: [String] = []
    public var format: SubtitleFile.Format?
    public var imdb: String?
    public var tmdb: Int?
    public var season: Int?
    public var episode: Int?
    public var runtime: Double?

    public init(url: String, kind: Kind, duration: Double, cues: [SubCue]) { self.url = url; self.kind = kind; self.duration = duration; self.cues = cues }

    public var isTorrent: Bool { kind == .torrent && infoHash?.isEmpty == false }

    /// Words can only be compared when both are in one language.
    var sameLanguage: Bool {
        let a = SubLang.normalize(audioLang)
        return !a.isEmpty && a == SubLang.normalize(subtitleLang)
    }
}

/// Another subtitle that would fit better than the one shown.
public struct SyncSwap: Equatable, Sendable {
    public var url: String
    public var format: SubtitleFile.Format
    public var lang: String?
    public var source: String?
    public init(url: String, format: SubtitleFile.Format, lang: String? = nil, source: String? = nil) { self.url = url; self.format = format; self.lang = lang; self.source = source }
}

/// What other people's subtitles for the film say of this one.
public struct SyncOthers: Equatable, Sendable {
    public enum Verdict: String, Sendable { case right, wrong, unknown }
    public var verdict: Verdict
    public var best: SyncSwap?
    public var agreement: Double
    public var anchors: [SyncAnchor]?
}

public struct SyncSpeechFit: Equatable, Sendable {
    public var transform: SyncTransform
    public var raw: Double
    public var quality: SyncQuality
    public var windows: [String] = []
}

public struct SyncHashHit: Equatable, Sendable { public var raw: Double; public var swap: SyncSwap? }
public struct SyncCrowdHit: Equatable, Sendable { public var transform: SyncTransform; public var raw: Double; public var votes: Int; public var tier: String }

public struct SyncPhrase: Equatable, Sendable {
    public var start, end: Double
    public var text: String
    public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
}
public struct SyncSpan: Equatable, Sendable {
    public var start, length: Double
    public init(start: Double, length: Double) { self.start = start; self.length = length }
}
public struct SyncTranscript: Sendable { public var phrases: [SyncPhrase] = []; public var lang: String?; public var windows: [SyncSpan] = [] }

/// Everything the decision asks of the outside. What is nil isn't available, or is turned off.
public struct SyncPorts: Sendable {
    public var measure: @Sendable (SyncRequest, SyncTransform, SyncCheck?) async -> SyncMeasurement
    public var hash: (@Sendable (SyncRequest) async -> SyncHashHit?)?
    public var swapCues: (@Sendable (SyncSwap) async -> [SubCue]?)?
    public var crowd: (@Sendable (SyncRequest) async -> SyncCrowdHit?)?
    public var others: (@Sendable (SyncRequest) async -> SyncOthers?)?
    /// `late`: also the film's last part.
    public var speech: (@Sendable (SyncRequest, Bool) async -> SyncSpeechFit?)?
    public var pieces: (@Sendable (SyncRequest, SyncTransform) async -> SyncSpeechFit?)?
    public var transcribe: (@Sendable (SyncRequest, [SyncSpan]) async -> SyncTranscript)?
    /// What each step came to, without addresses or lines.
    public var notes: @Sendable () -> [String] = { [] }
}

public struct SyncOutcome: Equatable, Sendable {
    public var decision: SyncDecision
    public var candidate: SyncTransform?
    public var swap: SyncSwap?
    public var signals: [SyncSignal] = []
    public var steps: [SyncSignal.Tier] = []
    public var bestEffort = false
}

/// The automatic sync (autosync/pipeline.ts and smart-layer.ts): cheap and exact answers first, then the
/// film's own speech, then a harder look, each judged by `SyncGate`.
public struct SyncRun: Sendable {
    let film: SyncRequest
    let ports: SyncPorts
    var tryHarder = false
    var mayApply = false

    public init(_ film: SyncRequest, _ ports: SyncPorts, tryHarder: Bool = false, mayApply: Bool = false) {
        self.film = film; self.ports = ports; self.tryHarder = tryHarder; self.mayApply = mayApply
    }

    private var bounds: SyncGate.Bounds {
        var b = SyncGate.Bounds()
        if let r = film.runtime, r > 0, film.duration > 0, abs(film.duration - r) < r * 0.02 { b.maxOffset = min(b.maxOffset, 20) }
        return b
    }

    private var runtimeFits: Bool? {
        guard let r = film.runtime, r > 0, film.duration > 0 else { return nil }
        return abs(film.duration - r) <= r * 0.15
    }

    private static func isGood(_ m: SyncMeasurement) -> Bool { (m.quality?.match ?? 0) >= SyncGate.alreadyGood }

    private func gate(_ t: SyncTransform, _ signals: [SyncSignal], before: SyncMeasurement, after: SyncMeasurement) -> SyncGate {
        SyncGate(transform: t, confidence: SyncConfidence(signals), before: before, after: after, bounds: bounds, mayApply: mayApply, format: film.format,
                 runtimeFits: runtimeFits, alreadyGood: Self.isGood(before), floor: tryHarder ? 0.5 : nil)
    }

    public func run() async -> SyncOutcome {
        async let first = ports.measure(film, .identity, SyncCheck())
        async let asked = ports.others?(film)
        let langs = ([film.subtitleLang].compactMap(\.self) + film.preferredLangs + film.languages).filter { !$0.isEmpty }
        let content = film.cues.isEmpty ? nil : SyncContent(film.cues, duration: film.duration, langs: langs)
        var signals: [SyncSignal] = [], steps: [SyncSignal.Tier] = []
        var best = SyncOutcome(decision: SyncDecision(outcome: .refuse, reason: "no candidate produced", rule: "default", chance: 0.5, transform: .identity))
        func out(_ o: SyncOutcome) -> SyncOutcome { var o = o; o.signals = signals; o.steps = steps; return o }
        func keep(_ o: SyncOutcome) {
            if o.decision.outcome > best.decision.outcome || o.decision.outcome == best.decision.outcome && best.decision.rule == "default" { best = o }
        }

        // The very file, known by its hash.
        if let hit = await ports.hash?(film) {
            steps.append(.hash)
            signals.append(SyncSignal(.hash, raw: hit.raw, cleared: true))
            if let swap = hit.swap { return out(await judge(swap, signals, before: await first)) }
            let before = await first
            var g = gate(.identity, signals, before: before, after: await ports.measure(film, .identity, SyncCheck()))
            g.exact = true; g.exactFile = true
            let o = SyncOutcome(decision: g.decide(), candidate: .identity)
            keep(o)
            if o.decision.outcome == .apply { return out(o) }
        }

        if let hit = await ports.crowd?(film) {
            steps.append(.crowd)
            signals.append(SyncSignal(.crowd, raw: hit.raw, cleared: true, reliability: 0.6 + 0.35 * min(1, Double(hit.votes) / 5), weakCrowd: hit.tier == "C"))
            var g = gate(hit.transform, signals, before: await first, after: await ports.measure(film, hit.transform, SyncCheck()))
            g.exact = hit.tier == "A"
            let o = SyncOutcome(decision: g.decide(), candidate: hit.transform)
            keep(o)
            if o.decision.outcome == .apply { return out(o) }
        }

        let others = await asked
        if let others {
            steps.append(.others)
            if others.verdict == .wrong {
                signals.append(others.signal(for: nil))
                let o = others.wrongContent(chance: SyncConfidence(signals).chance)
                keep(o)
                if !tryHarder { return out(o) }
            }
        }

        // Without the film's sound a correction can't be checked, and asking the same slow address
        // three more times only makes the viewer wait.
        if [.http, .hls, .debrid].contains(film.kind), let why = await first.reason, [.timeout, .noAudio, .noFFmpeg].contains(why) {
            if best.decision.outcome > .refuse { return out(best) }
            if let others, others.verdict == .right, others.agreement >= 0.75, let (offset, ratio) = others.fit {
                let same = abs(offset) < 0.25 && abs(ratio - 1) < 0.001
                let writable = switch film.format { case .srt, .vtt: true; case .ass, .ssa: abs(ratio - 1) < 0.000001; default: false }
                if abs(offset) <= bounds.hardCap, abs(ratio - 1) <= bounds.maxDrift, !same, writable, content?.impossible != true {
                    let t = SyncTransform.affine(offset: offset, ratio: ratio)
                    return out(SyncOutcome(decision: SyncDecision(outcome: .offer, reason: "Matching subtitle files suggest this timing, but video audio could not be verified.",
                                                                 rule: "consensus-audio-unverified", chance: 0.5, transform: t), candidate: t, bestEffort: true))
                }
            }
            best.candidate = nil
            best.decision.outcome = .refuse
            best.decision.reason = "pre-sync quality is unknown (\(why.rawValue)), so remote audio verification could not finish"
            best.decision.rule = "quality-measurement"
            return out(best)
        }

        var counted = others?.verdict == .wrong
        if let others, others.verdict == .right, let (offset, ratio) = others.fit {
            let t = SyncTransform.affine(offset: offset, ratio: ratio)
            signals.append(others.signal(for: t))
            counted = true
            let before = await first
            let g = gate(t, signals, before: before, after: await ports.measure(film, t, SyncCheck()))
            var o = SyncOutcome(decision: enforce(content, g.decide()), candidate: t)
            if o.decision.outcome != .apply, content?.impossible != true {
                var easier = g
                easier.floor = nil; easier.runtimeFits = nil
                let b = easier.bestEffort()
                if b.outcome == .offer, b.outcome >= o.decision.outcome { o.decision = b; o.bestEffort = true }
            }
            keep(o)
            if o.decision.outcome == .apply { return out(o) }
        }

        var lead: SyncSpeechFit?
        if let v = await ports.speech?(film, tryHarder || ![.torrent, .debrid].contains(film.kind)) {
            steps.append(.speech)
            signals.append(SyncSignal(.speech, raw: v.raw, cleared: v.quality.match >= 0.55))
            lead = v
            if v.quality.coverage < 0.75, v.quality.match >= 0.5, let p = await ports.pieces?(film, v.transform) {
                steps.append(.pieces)
                signals.append(SyncSignal(.pieces, raw: p.raw, cleared: p.quality.match >= 0.55))
                if p.quality.match > v.quality.match { lead = p }
            }
        }
        if let others, !counted { signals.append(others.signal(for: lead?.transform)) }
        if let content { steps.append(.details); signals.append(content.signal) }

        if let lead {
            let check = SyncCheck(without: lead.windows)
            let before = film.kind == .torrent || !lead.windows.isEmpty ? await ports.measure(film, .identity, check) : await first
            var g = gate(lead.transform, signals, before: before, after: await ports.measure(film, lead.transform, check))
            g.fitWindows = lead.windows
            keep(SyncOutcome(decision: enforce(content, g.decide()), candidate: lead.transform))
        }

        // A harder look could only say the same again after these.
        let settled = ["already-good", "metadata-hard-refuse"].contains(best.decision.rule)
        if !settled, best.decision.outcome != .apply, best.swap == nil, tryHarder || ports.transcribe != nil,
           let o = await harder(lead, others, content, signals, before: await first) {
            if o.decision.outcome == .refuse, ["conflict", "already-good", "metadata-hard-refuse"].contains(o.decision.rule) { return out(o) }
            keep(o)
        }

        if best.candidate == nil, best.decision.rule == "default" { nothing(&best, await first) }
        return out(best)
    }

    private func enforce(_ content: SyncContent?, _ d: SyncDecision) -> SyncDecision {
        guard let content, content.impossible, d.outcome != .refuse else { return d }
        return SyncDecision(outcome: .refuse, reason: content.refusal, rule: "metadata-hard-refuse", chance: d.chance, transform: d.transform)
    }

    /// The hash found another file, which has to fit better than the one shown.
    private func judge(_ swap: SyncSwap, _ signals: [SyncSignal], before: SyncMeasurement) async -> SyncOutcome {
        guard let cues = await ports.swapCues?(swap), cues.count >= 4 else {
            return SyncOutcome(decision: SyncDecision(outcome: .offer, reason: "hash-matched subtitle available, swapped timing unverified", rule: "swap-unverified",
                                                      chance: SyncConfidence(signals).chance, transform: .identity), candidate: .identity, swap: swap)
        }
        var other = film
        other.cues = cues
        var g = gate(.identity, signals, before: before, after: await ports.measure(other, .identity, SyncCheck()))
        g.exact = true; g.exactFile = true; g.mustImprove = true
        return SyncOutcome(decision: g.decide(), candidate: .identity, swap: swap)
    }

    /// Why there is nothing: no sound to go by, or sound that doesn't match, take different next steps.
    private func nothing(_ best: inout SyncOutcome, _ before: SyncMeasurement) {
        if let q = before.quality, before.heldOut != nil, q.match >= SyncGate.alreadyGood, q.coverage >= SyncGate.minCoverage, q.z >= 6 {
            best.decision.reason = "The subtitles are already aligned to the detected speech."
            best.decision.rule = "already-good"
            return
        }
        let weak = ports.notes().contains { $0.hasPrefix("vad:low-confidence") }
        best.decision.rule = "no-candidate"
        best.decision.reason = switch (before.reason, weak) {
        case (_?, true): "Audio was analyzed, but speech did not align reliably with this subtitle. The timing could not be verified. Try another subtitle release, Sync from playback, or Manual offset."
        case (let why?, false): "No reliable offset was found, and audio verification was unavailable (\(why.rawValue)). Try another playable source or Manual offset."
        case (nil, true): "The detected speech did not match the subtitle timing reliably. Try a subtitle for this release or another audio track."
        case (nil, false): "Audio analysis and subtitle comparison did not establish a reliable offset. Try a different subtitle release or a scene with clear dialogue."
        }
    }

    // MARK: A harder look (escalateTryHarder)

    private struct Estimate { var offset, ratio, offsetWeight, ratioWeight: Double; var from: String }

    private func harder(_ lead: SyncSpeechFit?, _ others: SyncOthers?, _ content: SyncContent?, _ signals: [SyncSignal], before: SyncMeasurement) async -> SyncOutcome? {
        if let content, content.impossible {
            return SyncOutcome(decision: SyncDecision(outcome: .refuse, reason: content.refusal, rule: "metadata-hard-refuse", chance: 0.5, transform: lead?.transform ?? .identity),
                               candidate: lead?.transform, bestEffort: true)
        }
        let wrong = others?.verdict == .wrong
        var all: [Estimate] = []
        if let lead, !wrong {
            let w = SyncMath.unit(lead.quality.match) * 0.8, (o, r) = lead.transform.lead
            if w > 0 { all.append(Estimate(offset: o, ratio: r, offsetWeight: w, ratioWeight: w, from: "vad")) }
        }
        var heard = false
        if let transcribe = ports.transcribe, film.audioLang?.isEmpty != false || film.sameLanguage {
            let t = await transcribe(film, Self.windows(film.duration))
            var f = film
            if f.audioLang?.isEmpty != false { f.audioLang = t.lang }
            if f.sameLanguage, let e = Self.align(film.cues, t.phrases, lang: f.subtitleLang ?? f.audioLang) { heard = true; all.append(e) }
        }
        if wrong, !heard { return nil }
        if let others, !wrong, let a = others.anchors, a.count >= 3, let fit = Self.robust(a), fit.residual <= 3 {
            let w = SyncMath.unit(others.agreement) * 0.7
            all.append(Estimate(offset: fit.offset, ratio: fit.ratio, offsetWeight: w, ratioWeight: w, from: "consensus"))
        }
        if let r = film.runtime, r > 0, let a = film.cues.first, let b = film.cues.last, b.end - a.start > 60 {
            all.append(Estimate(offset: 0, ratio: Self.snap(r / (b.end - a.start)), offsetWeight: 0, ratioWeight: 0.3, from: "meta"))
        }
        guard let (t, spread, sources) = Self.fuse(all) else { return nil }
        let after = await ports.measure(film, t, SyncCheck())
        let chance = SyncMath.clamp(0.4 + 0.15 * Double(sources) - spread * 0.1, 0.3, 0.85)
        var g = gate(t, signals, before: before, after: after)
        g.confidence = SyncConfidence(chance: chance, conflict: max(SyncConfidence(signals).conflict, SyncMath.unit(spread / 3)), voices: sources)
        g.floor = nil; g.runtimeFits = nil
        return SyncOutcome(decision: g.bestEffort(), candidate: t, bestEffort: true)
    }

    /// Where to listen: a few short stretches over the film (denseAsrWindows).
    static func windows(_ duration: Double) -> [SyncSpan] {
        guard duration > 0 else { return [] }
        let len = min(12, duration), lo = max(5, duration * 0.06), hi = max(lo, duration * 0.94 - len)
        let n = Int(JS.round(SyncMath.clamp(duration / 600 + 4, 3, 4)))
        guard hi > lo else { return [SyncSpan(start: lo, length: len)] }
        return (0..<n).map { SyncSpan(start: lo + (hi - lo) / Double(n - 1) * Double($0), length: len) }
    }

    private static func snap(_ r: Double) -> Double {
        let b = SyncMath.clamp(r, 0.8, 1.25)
        return abs(b - 1) < 0.004 ? 1 : b
    }

    private struct Line { var offset, ratio, residual: Double; var n: Int }

    private static func line(_ a: [SyncAnchor]) -> Line? {
        guard a.count >= 2 else { return nil }
        let n = Double(a.count), mx = a.reduce(0) { $0 + $1.source } / n, my = a.reduce(0) { $0 + $1.target } / n
        let xx = a.reduce(0) { $0 + ($1.source - mx) * ($1.source - mx) }, xy = a.reduce(0) { $0 + ($1.source - mx) * ($1.target - my) }
        let ratio = a.count >= 3 && xx > 1 ? snap(xy / xx) : 1, offset = my - ratio * mx
        return Line(offset: offset, ratio: ratio, residual: SyncMath.median(a.map { abs(offset + ratio * $0.source - $0.target) }), n: a.count)
    }

    private static func robust(_ a: [SyncAnchor]) -> Line? {
        guard let first = line(a) else { return nil }
        let band = max(1.5, 2.5 * SyncMath.spread(a.map { $0.target - (first.offset + first.ratio * $0.source) }))
        return line(a.filter { abs(first.offset + first.ratio * $0.source - $0.target) <= band }) ?? first
    }

    static func anchorFit(_ a: [SyncAnchor]) -> (Double, Double)? {
        guard a.count >= 8, let f = robust(a), f.n >= 8, f.residual <= 0.6 else { return nil }
        return (f.offset, f.ratio)
    }

    private static let tags = JSRegex(#"<[^>]*>"#), marks = JSRegex(#"[^\p{L}\p{N}\s]"#, "u"), spaces = JSRegex(#"\s+"#)
    private static func words(_ s: String, _ lang: String?) -> Set<String> {
        let t = SubLang.normalize(lang) == "ar" ? SyncWords.arabic(s) : JS.lowercased(s)
        return Set(spaces.split(marks.replacingAll(in: tags.replacingAll(in: t, with: " "), with: " ")).filter { $0.length > 1 })
    }

    /// The spoken words against the subtitle's.
    private static func align(_ cues: [SubCue], _ phrases: [SyncPhrase], lang: String?) -> Estimate? {
        guard !cues.isEmpty, !phrases.isEmpty else { return nil }
        let sets = cues.map { words($0.text, lang) }
        var anchors: [SyncAnchor] = [], asked = 0
        for p in phrases {
            let own = words(p.text, lang)
            guard own.count >= 2 else { continue }
            asked += 1
            var best = 0.34, at: Int?
            for (i, s) in sets.enumerated() {
                let shared = own.intersection(s).count
                guard shared >= 2 else { continue }
                let j = Double(shared) / Double(own.count + s.count - shared)
                if j > best { best = j; at = i }
            }
            if let at { anchors.append(SyncAnchor(cues[at].start, p.start)) }
        }
        guard anchors.count >= 3, let f = robust(anchors), f.residual <= 3 else { return nil }
        let w = SyncMath.unit(Double(f.n) / Double(asked)) * SyncMath.clamp(1 - f.residual / 3, 0.2, 1)
        return Estimate(offset: f.offset, ratio: f.ratio, offsetWeight: w, ratioWeight: w * 0.7, from: "asr")
    }

    private static func fuse(_ all: [Estimate]) -> (SyncTransform, Double, Int)? {
        func mean(_ v: [(Double, Double)], _ fallback: Double) -> Double {
            let w = v.reduce(0) { $0 + $1.1 }
            return w > 0 ? v.reduce(0) { $0 + $1.0 * $1.1 } / w : fallback
        }
        let o = all.filter { $0.offsetWeight > 0 }
        guard !o.isEmpty else { return nil }
        let mid = SyncMath.median(o.map(\.offset)), spread = SyncMath.spread(o.map(\.offset))
        let near = o.filter { abs($0.offset - mid) <= 2.5 * spread + 0.5 }
        let r = all.filter { $0.ratioWeight > 0 }, rm = r.isEmpty ? 1 : SyncMath.median(r.map(\.ratio))
        let ratio = snap(mean(r.filter { abs($0.ratio - rm) <= 0.03 }.map { ($0.ratio, $0.ratioWeight) }, 1))
        return (.affine(offset: mean(near.map { ($0.offset, $0.offsetWeight) }, mid), ratio: ratio), spread, Set(near.map(\.from)).count)
    }
}

extension SyncOthers {
    var fit: (Double, Double)? { verdict == .right ? anchors.flatMap(SyncRun.anchorFit) : nil }

    func signal(for lead: SyncTransform?) -> SyncSignal {
        var agrees = false
        if verdict == .right, let a = anchors, a.count >= 3, let (offset, ratio) = lead?.lead {
            agrees = SyncMath.median(a.map { abs(offset + ratio * $0.source - $0.target) }) <= 0.7
        }
        let raw = switch verdict { case .wrong: SyncMath.clamp(0.5 - agreement * 0.5, 0, 0.5); case .right: SyncMath.clamp(0.5 + agreement * 0.5, 0.5, 1); case .unknown: 0.5 }
        return SyncSignal(.others, raw: raw, cleared: agrees, reliability: agrees ? 0.7 : 0.45, group: agrees ? "consensus" : "content",
                          against: verdict == .wrong ? max(0.6, 1 - agreement) : verdict == .unknown ? 0.15 : 0)
    }

    func wrongContent(chance: Double) -> SyncOutcome {
        SyncOutcome(decision: SyncDecision(outcome: best == nil ? .refuse : .offer,
                                           reason: best == nil ? "wrong content, no better subtitle found" : "subtitle looks like a different version",
                                           rule: "consensus-wrong-content", chance: chance, transform: .identity),
                    candidate: best == nil ? nil : .identity, swap: best)
    }
}
