import Foundation

/// How a subtitle's times become the film's: `offset + ratio * time`, for the whole file or piece by piece.
public enum SyncTransform: Equatable, Sendable {
    case affine(offset: Double, ratio: Double)
    case piecewise([Segment])

    public struct Segment: Equatable, Sendable {
        public var from, to, offset, ratio: Double

        public init(from: Double, to: Double, offset: Double, ratio: Double) {
            self.from = from
            self.to = to
            self.offset = offset
            self.ratio = ratio
        }
    }

    public static let identity = SyncTransform.affine(offset: 0, ratio: 1)

    /// Only a delay: mpv can do it, and the file stays as it is.
    public var delay: Double? {
        if case .affine(let offset, let ratio) = self, abs(ratio - 1) < 0.000001 { offset } else { nil }
    }

    public var isAffine: Bool { if case .affine = self { true } else { false } }

    /// The offset and ratio of its first piece.
    public var lead: (offset: Double, ratio: Double) {
        switch self {
        case .affine(let offset, let ratio): (offset, ratio)
        case .piecewise(let segments): segments.first.map { ($0.offset, $0.ratio) } ?? (0, 1)
        }
    }

    var segments: [Segment] {
        switch self {
        case .affine(let offset, let ratio): [Segment(from: 0, to: .infinity, offset: offset, ratio: ratio)]
        case .piecewise(let segments): segments
        }
    }

    /// alignment-fit.ts
    public func callAsFunction(_ time: Double) -> Double {
        switch self {
        case .affine(let offset, let ratio): return offset + ratio * time
        case .piecewise(let all):
            guard let first = all.first, let last = all.last else { return time }
            let one = all.first { time >= $0.from && time < $0.to } ?? (time < first.from ? first : last)
            return one.offset + one.ratio * time
        }
    }

    /// The cues at their new times (transformCues in html5-sync.ts). A cue moves whole, by the piece
    /// its start is in.
    public func apply(_ cues: [SubCue]) -> [SubCue] {
        let pieces = segments.stableSorted { $0.from - $1.from }
        guard let last = pieces.last else { return cues }
        return cues.map { cue in
            let p = pieces.first { cue.start >= $0.from && cue.start < $0.to } ?? last
            let start = SyncMath.round3(max(0, p.offset + p.ratio * cue.start))
            return SubCue(start: start, end: SyncMath.round3(max(start + 0.001, p.offset + p.ratio * cue.end)), text: cue.text)
        }
        .stableSorted { $0.start - $1.start }
    }
}
