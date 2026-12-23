import Foundation

/// How well a subtitle sits on the film's speech.
public struct SyncQuality: Equatable, Sendable {
    public var match, coverage, z: Double
    public init(match: Double, coverage: Double, z: Double) { self.match = match; self.coverage = coverage; self.z = z }
}

public struct SyncWindow: Equatable, Sendable {
    public var id: String
    public var from, to: Double
    public init(id: String, from: Double, to: Double) { self.id = id; self.from = from; self.to = to }
}

public enum SyncMeasurement: Equatable, Sendable {
    public enum Unknown: String, Sendable {
        case timeout, noFFmpeg = "ffmpeg-unavailable", noAudio = "audio-unavailable", unsupported = "not-supported", tooLittle = "insufficient-data", failed = "provider-error"
        var words: String { rawValue.replacingOccurrences(of: "-", with: " ") }
    }
    /// The parts of the film it was measured on, when they were kept out of the fit.
    public struct HeldOut: Equatable, Sendable {
        public var ids: [String]
        public var provenance: String?
        public var asked: String?
    }

    case measured(SyncQuality, HeldOut?)
    case unknown(Unknown)

    static func of(_ q: SyncQuality, _ held: HeldOut? = nil) -> SyncMeasurement {
        guard q.match.isFinite, q.coverage.isFinite, q.z.isFinite, (-1...1).contains(q.match), (0...1).contains(q.coverage) else { return .unknown(.tooLittle) }
        return .measured(q, held)
    }

    var quality: SyncQuality? { if case .measured(let q, _) = self { q } else { nil } }
    var heldOut: HeldOut? { if case .measured(_, let h) = self { h } else { nil } }
    var reason: Unknown? { if case .unknown(let r) = self { r } else { nil } }
}

/// What a measurement is asked for: to judge on parts of the film the fit never saw.
public struct SyncCheck: Equatable, Sendable {
    public var without: [String]
    public var windows: [SyncWindow]
    public var provenance: String?
    public init(without: [String] = [], windows: [SyncWindow] = [], provenance: String? = nil) { self.without = without; self.windows = windows; self.provenance = provenance }
}

public struct SyncDecision: Equatable, Sendable {
    public enum Outcome: Int, Comparable, Sendable {
        case refuse, offer, apply
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    public var outcome: Outcome
    public var reason: String
    public var rule: String
    public var chance: Double
    public var transform: SyncTransform
}

/// Whether a correction may be made, only offered, or not at all (autosync/fp-gate.ts). The strictest
/// rule decides, and the first of equals gives its reason.
struct SyncGate {
    struct Bounds: Equatable {
        var maxOffset = 30.0, hardCap = 60.0, maxDrift = 0.1
    }
    static let applyExact = 0.97, applyMany = 0.9, offerFloor = 0.65, improvement = 0.08, slack = 0.05, minMatch = 0.55
    static let minCoverage = 0.6, alreadyGood = 0.85

    var transform: SyncTransform
    var confidence: SyncConfidence
    var before: SyncMeasurement
    var after: SyncMeasurement
    var bounds = Bounds()
    /// The same file, by its hash.
    var exact = false
    var exactFile = false
    var mayApply: Bool
    var format: SubtitleFile.Format?
    var fitWindows: [String] = []
    var words: Double?
    var runtimeFits: Bool?
    var alreadyGood = false
    var mustImprove = false
    var floor: Double?

    /// The released app's values were set by hand, so nothing is moved without asking until measured ones replace them.
    static let calibrated = false

    private typealias Rule = (name: String, ceiling: SyncDecision.Outcome, reason: String)

    func decide() -> SyncDecision {
        var out = SyncDecision(outcome: .apply, reason: "clear to apply", rule: "default", chance: confidence.chance, transform: transform)
        for rule in [measured, shape, heldOut, calibration, optIn, promotion, bounded, neverWorse, content, coverage, conflict, good, runtime] {
            if let r = rule(), r.ceiling < out.outcome { out.outcome = r.ceiling; out.reason = r.reason; out.rule = r.name }
        }
        return out
    }

    /// Never more than an offer.
    func bestEffort() -> SyncDecision {
        var d = decide()
        if d.outcome == .apply { d.outcome = .offer; d.reason = "best-effort estimate requires confirmation"; d.rule = "best-effort-max-offer" }
        return d
    }

    private func measured() -> Rule? {
        let name = "quality-measurement", weak: SyncDecision.Outcome = exactFile ? .offer : .refuse
        if let r = after.reason {
            return (name, weak, exactFile ? "exact file/hash match available, but post-sync quality is unknown (\(r.words))" : "post-sync quality is unknown (\(r.words))")
        }
        return before.reason.map { (name, weak, "pre-sync quality is unknown (\($0.words)), so improvement cannot be verified") }
    }

    private func shape() -> Rule? {
        guard transform.delay == nil else { return nil }
        switch format {
        case .ass, .ssa: return ("format-safety", .refuse, "\(format!.rawValue.uppercased()) structural rewriting is disabled to preserve formatting")
        case .srt, .vtt: return nil
        default: return ("format-safety", .refuse, "subtitle format is unknown, so structural rewriting is disabled")
        }
    }

    private func heldOut() -> Rule? {
        guard before.quality != nil, after.quality != nil else { return nil }
        let name = "held-out-validation", b = before.heldOut?.ids ?? [], a = after.heldOut?.ids ?? []
        guard !b.isEmpty, !a.isEmpty else { return (name, .offer, "held-out validation has not been measured") }
        guard Set(b).count == b.count, Set(a).count == a.count, Set(a) == Set(b) else {
            return (name, .refuse, "pre-sync and post-sync quality used different validation windows")
        }
        let fit = Set(fitWindows)
        if !exactFile, fit.isEmpty { return (name, .offer, "transform fit windows are unknown, so held-out independence cannot be verified") }
        return a.contains(where: fit.contains) ? (name, .refuse, "validation overlaps windows used to fit the transform") : nil
    }

    private func calibration() -> Rule? {
        Self.calibrated ? nil : ("calibration-release", .offer, exactFile ? "auto-apply calibration is provisional" : "structural calibration is provisional")
    }

    private func optIn() -> Rule? { exactFile || mayApply ? nil : ("structural-opt-in", .offer, "structural auto-apply is disabled") }

    private func promotion() -> Rule? {
        let p = confidence.chance
        if exact && p >= Self.applyExact || confidence.voices >= 2 && p >= Self.applyMany { return nil }
        return p >= (floor ?? Self.offerFloor) ? ("promotion", .offer, "single-signal moderate confidence") : ("promotion", .refuse, "confidence below offer floor")
    }

    private func bounded() -> Rule? {
        let name = "bounded-search"
        var rule: Rule?
        for s in transform.segments {
            let off = abs(s.offset)
            if off > bounds.hardCap { return (name, .refuse, "offset \(JS.toFixed(s.offset, 1))s exceeds hard cap") }
            if abs(s.ratio - 1) > bounds.maxDrift, !SyncMath.ratios.contains(where: { abs(s.ratio - $0) <= 0.0015 }) {
                return (name, .refuse, "ratio \(JS.toFixed(s.ratio, 4)) off physical fps grid")
            }
            if off > bounds.maxOffset {
                guard exact else { return (name, .refuse, "offset \(JS.toFixed(s.offset, 1))s beyond plausible range") }
                rule = (name, .offer, "large offset on exact match, confirm before applying")
            }
        }
        return rule
    }

    private func neverWorse() -> Rule? {
        guard let b = before.quality?.match, let a = after.quality?.match else { return nil }
        let name = "never-worse"
        if a < Self.minMatch { return (name, .refuse, "post-sync ncc \(JS.toFixed(a, 2)) below absolute floor") }
        let lenient = exact && !mustImprove, delta = a - b
        guard delta < (lenient ? -Self.slack : Self.improvement) else { return nil }
        if lenient, delta >= -Self.slack * 2 { return (name, .offer, "exact match shows no clear improvement") }
        if mustImprove, delta >= -Self.slack { return (name, .offer, "swapped subtitle not clearly better than input") }
        return (name, .refuse, "not better than input (delta ncc \(JS.toFixed(delta, 2)))")
    }

    private func content() -> Rule? {
        words.flatMap { $0 < 0.2 ? ("class-c", .refuse, "wrong content: asr word-match \(JS.toFixed($0 * 100, 0))%") : nil }
    }

    private func coverage() -> Rule? {
        guard let c = after.quality?.coverage, c < (exact && !mustImprove ? 0.4 : Self.minCoverage) else { return nil }
        return ("coverage", .refuse, "cue-on-speech coverage \(JS.toFixed(c * 100, 0))% too low")
    }

    private func conflict() -> Rule? {
        let k = confidence.conflict
        if k > 0.6 { return ("conflict", .refuse, "signals in hard conflict (K=\(JS.toFixed(k, 2)))") }
        return k > 0.35 ? ("conflict", .offer, "independent signals disagree (K=\(JS.toFixed(k, 2)))") : nil
    }

    private func good() -> Rule? {
        guard alreadyGood else { return nil }
        return exact ? ("already-good", .offer, "input already good, exact swap optional") : ("already-good", .refuse, "input already well aligned, leaving untouched")
    }

    private func runtime() -> Rule? { runtimeFits == false ? ("runtime-prior", .offer, "duration disagrees with expected runtime, confirm") : nil }
}
