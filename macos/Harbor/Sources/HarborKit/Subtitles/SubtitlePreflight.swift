import Foundation

/// Holding a few found subtitles against the film's sound before one of them shows (candidate-preflight.ts).
public enum SubtitlePreflight {
    /// How many are fetched and listened to.
    public static let most = 3
    /// What the viewer waits at most.
    public static let patience = 12.0

    public struct Quality: Hashable, Sendable {
        public var ncc, coverage, z: Double
        public init(ncc: Double, coverage: Double, z: Double) { self.ncc = ncc; self.coverage = coverage; self.z = z }
        var isValid: Bool { ncc.isFinite && coverage.isFinite && z.isFinite && abs(ncc) <= 1 && (0...1).contains(coverage) }
    }

    /// As it lies, and moved to where it would lie best.
    public struct Measure: Hashable, Sendable {
        public var asIs: Quality
        public var best: Quality?
        public var offset, ratio: Double?
        public init(asIs: Quality, best: Quality? = nil, offset: Double? = nil, ratio: Double? = nil) { self.asIs = asIs; self.best = best; self.offset = offset; self.ratio = ratio }
    }

    public enum Timing: String, Sendable {
        case aligned, shifted, drifting, unknown
        /// Made for another cut, or its times are broken: never picked by itself.
        case otherCut, invalid
        public var mayShow: Bool { self != .otherCut && self != .invalid }
    }

    /// Whether its lines can be right at all; nil where there are too few to say.
    static func isSane(_ cues: [SubCue], duration: Double) -> Bool? {
        guard cues.count >= 4 else { return nil }
        var before = -1.0
        for c in cues {
            guard c.start.isFinite, c.end.isFinite, c.start >= 0, c.end > c.start, c.start >= before, duration <= 0 || c.end <= duration * 1.25 + 300 else { return false }
            before = c.start
        }
        return true
    }

    public static func timing(_ m: Measure?, cues: [SubCue], duration: Double) -> Timing {
        guard let sane = isSane(cues, duration: duration) else { return .unknown }
        guard sane else { return .invalid }
        guard let m, m.asIs.isValid else { return .unknown }
        if m.asIs.ncc >= 0.75, m.asIs.coverage >= 0.65, m.asIs.z >= 4 { return .aligned }
        if let b = m.best, b.isValid, let o = m.offset, let r = m.ratio, o.isFinite, r.isFinite,
           b.ncc >= 0.55, b.coverage >= 0.55, b.z >= 4, b.ncc >= m.asIs.ncc + 0.08, abs(o) <= 60, abs(r - 1) <= 0.08 {
            if abs(r - 1) > 0.0015 { return .drifting }
            if abs(o) >= 0.25 { return .shifted }
        }
        return .otherCut
    }

    /// The one to show: the first that fits the sound, else the first that may show at all. In the order they were ranked.
    public static func pick(_ timings: [Timing]) -> Int? { timings.firstIndex(of: .aligned) ?? timings.firstIndex(where: \.mayShow) }
}
