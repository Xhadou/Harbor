import Foundation

/// One thing that speaks for or against a correction, and how much it is worth (autosync/confidence.ts
/// and calibration.ts, whose hand-set values the released app ships).
public struct SyncSignal: Equatable, Sendable {
    public enum Tier: String, Sendable, CaseIterable {
        case hash = "hash_exact", crowd = "crowd_db", speech = "vad_affine", pieces = "vad_piecewise", words = "asr_match"
        case others = "consensus", details = "metadata_prior"

        var group: String {
            switch self {
            case .hash: "hash"
            case .crowd: "crowd"
            case .speech, .pieces: "vad"
            case .words: "asr"
            case .others: "consensus"
            case .details: "meta"
            }
        }

        var reliability: Double {
            switch self {
            case .hash: 0.99
            case .crowd: 0.9
            case .speech: 0.75
            case .pieces: 0.7
            case .words: 0.85
            case .others: 0.6
            case .details: 0.4
            }
        }

        /// What a raw score means as a chance of being right.
        func calibrate(_ raw: Double) -> Double {
            func curve(_ a: Double, _ b: Double) -> Double { SyncMath.probability(SyncMath.sigmoid(a * raw + b)) }
            return switch self {
            case .hash, .crowd, .details: SyncMath.probability(raw)
            case .speech: curve(8.8, -4.8)
            case .pieces: curve(8, -4.4)
            case .words: curve(9.8, -3.7)
            case .others: curve(6, -3)
            }
        }
    }

    public var tier: Tier
    public var raw: Double
    public var reliability: Double
    public var group: String
    /// Good enough on its own to count as a voice for the timing.
    public var cleared: Bool
    public var against: Double?
    /// The weakest kind of crowd answer, which counts but isn't a voice.
    public var weakCrowd = false

    init(_ tier: Tier, raw: Double, cleared: Bool, reliability: Double? = nil, group: String? = nil, against: Double? = nil, weakCrowd: Bool = false) {
        self.tier = tier; self.raw = raw; self.cleared = cleared; self.against = against; self.weakCrowd = weakCrowd
        self.reliability = reliability ?? tier.reliability
        self.group = group ?? tier.group
    }

    var chance: Double { tier.calibrate(raw) }
    static let timing: Set<String> = ["hash", "crowd", "vad", "asr", "consensus"]
    var isVoice: Bool { Self.timing.contains(group) && cleared && !(group == "crowd" && weakCrowd) }
}

/// All of it together.
public struct SyncConfidence: Equatable, Sendable {
    public static let prior = 0.5
    public var chance: Double
    /// How strongly two independent signals disagree.
    public var conflict: Double
    public var voices: Int

    init(chance: Double, conflict: Double, voices: Int) { self.chance = chance; self.conflict = conflict; self.voices = voices }

    init(_ signals: [SyncSignal]) {
        func term(_ s: SyncSignal) -> Double { SyncMath.logOdds(s.chance) * SyncMath.unit(s.reliability) }
        // The one that moves the most speaks for its group.
        var order: [String] = [], best: [String: SyncSignal] = [:]
        for s in signals {
            guard let had = best[s.group] else { order.append(s.group); best[s.group] = s; continue }
            if abs(term(s)) > abs(term(had)) { best[s.group] = s }
        }
        let all = order.map { best[$0]! }
        let summed = all.reduce(0.0) { sum, s in
            let t = SyncMath.clamp(term(s), -8, 8)
            return sum + (SyncSignal.timing.contains(s.group) ? t : min(0, t))
        }
        chance = SyncMath.sigmoid(SyncMath.clamp(summed, -9.2, 9.2))
        voices = all.count { $0.isVoice && $0.chance >= 0.5 }
        let masses = all.map { s -> (right: Double, wrong: Double) in
            let r = SyncMath.unit(s.reliability), p = s.chance
            return (r * p, r * (1 - p) + SyncMath.unit(s.against ?? 0) * (1 - r))
        }
        conflict = 0
        for i in masses.indices {
            for j in masses.indices where j > i {
                conflict = max(conflict, masses[i].right * masses[j].wrong + masses[i].wrong * masses[j].right)
            }
        }
    }
}
