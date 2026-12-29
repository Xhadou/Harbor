import Foundation

/// The same moment in the subtitle and in the film.
public struct SyncAnchor: Equatable, Sendable {
    public var source, target: Double
    public var weight: Double
    public init(_ source: Double, _ target: Double, weight: Double = 1) { self.source = source; self.target = target; self.weight = weight }
}

/// The simplest correction that explains a set of anchors: none, a delay, a rate, or a few pieces
/// (autosync/alignment-fit.ts).
struct SyncFit: Equatable {
    enum Model: String { case identity, offset, affine, piecewise }
    var model: Model
    var transform: SyncTransform
    var anchors: Int
    var inliers: Int
    var median: Double
    var spread: Double
    var worst: Double
    var notes: [String]

    struct Options {
        var identity = 0.12, offset = 0.35, affineGain = 0.12, affineSpan = 60.0, ratios = 0.8...1.25, inlierFloor = 0.35
        var pieces = 3
        let snap = 0.0015, minAnchors = 4, penalty = 0.12, pieceGain = 0.18
    }

    private struct Line { var offset = 0.0, ratio = 1.0 }
    private struct Piece { var from, to: Int; var line: Line }

    init?(_ raw: [SyncAnchor], _ o: Options = .init()) {
        let all = raw.filter { $0.source.isFinite && $0.target.isFinite && $0.weight.isFinite && $0.weight > 0 }
            .stableSorted({ $0.source }, { $0.target }, { -$0.weight })
        guard let first = all.first, let last = all.last else { return nil }
        anchors = all.count; inliers = all.count; notes = []; model = .identity; transform = .identity
        (median, spread, worst) = Self.residuals(all, transform)
        if median <= o.identity { notes = ["identity-within-tolerance"]; return }

        let offset = Self.robust(all, affine: false, o)
        model = .offset
        transform = .affine(offset: offset.line.offset, ratio: 1)
        (median, spread, worst) = Self.residuals(all, transform)
        inliers = offset.inliers

        if all.count >= 3, last.source - first.source >= o.affineSpan {
            let a = Self.robust(all, affine: true, o), t = SyncTransform.affine(offset: a.line.offset, ratio: a.line.ratio), r = Self.residuals(all, t)
            if median > o.offset, median - r.0 >= o.affineGain {
                model = .affine; transform = t; inliers = a.inliers
                (median, spread, worst) = r
                notes.append("affine-materially-improves-offset")
            } else { notes.append("simpler-offset-preferred") }
        } else { notes.append("insufficient-span-for-affine") }

        guard all.count >= o.minAnchors * 2, o.pieces > 1 else { return }
        let pieces = Self.pieces(all, Line(offset: transform.lead.offset, ratio: transform.lead.ratio), o)
        guard pieces.count > 1 else { return }
        let t = Self.join(all, pieces)
        guard Self.isForward(t) else { notes.append("non-monotonic-piecewise-rejected"); return }
        let r = Self.residuals(all, t), gain = median - r.0
        if gain >= o.pieceGain, gain / max(0.01, median) >= 0.25 {
            model = .piecewise; transform = t; inliers = all.count
            (median, spread, worst) = r
            notes.append("regularized-piecewise-materially-improves-affine")
        } else { notes.append("simpler-global-model-preferred") }
    }

    private static func residuals(_ a: [SyncAnchor], _ t: SyncTransform) -> (Double, Double, Double) {
        let r = a.map { abs($0.target - t($0.source)) }
        return (SyncMath.median(r), SyncMath.spread(r), r.max() ?? 0)
    }

    private static func snap(_ ratio: Double, _ o: Options) -> Double {
        let b = SyncMath.clamp(ratio, o.ratios.lowerBound, o.ratios.upperBound)
        var best = b, distance = o.snap
        for k in SyncMath.ratios where abs(b - k) <= distance { best = k; distance = abs(b - k) }
        return best
    }

    private static func offsetLine(_ a: some Sequence<SyncAnchor>) -> Line { Line(offset: SyncMath.median(a.map { $0.target - $0.source })) }

    private static func affineLine(_ a: [SyncAnchor], _ o: Options) -> Line {
        guard a.count >= 3 else { return offsetLine(a) }
        var slopes: [Double] = []
        slopes.reserveCapacity(a.count * a.count / 2)
        for l in a.indices {
            for r in a.indices where r > l {
                let span = a[r].source - a[l].source
                if abs(span) >= 0.25 { slopes.append((a[r].target - a[l].target) / span) }
            }
        }
        let ratio = snap(slopes.isEmpty ? 1 : SyncMath.median(slopes), o)
        return Line(offset: SyncMath.median(a.map { $0.target - ratio * $0.source }), ratio: ratio)
    }

    private static func leastSquares(_ a: ArraySlice<SyncAnchor>, _ o: Options) -> Line {
        guard a.count >= 3 else { return offsetLine(a) }
        var weight = 0.0, mx = 0.0, my = 0.0, vx = 0.0, vxy = 0.0
        for p in a { weight += p.weight; mx += p.source * p.weight; my += p.target * p.weight }
        mx /= weight; my /= weight
        for p in a { vx += p.weight * ((p.source - mx) * (p.source - mx)); vxy += p.weight * (p.source - mx) * (p.target - my) }
        let ratio = snap(vx > 1 ? vxy / vx : 1, o)
        return Line(offset: my - ratio * mx, ratio: ratio)
    }

    private static func error(_ a: ArraySlice<SyncAnchor>, _ l: Line) -> Double {
        a.reduce(0) { $0 + abs($1.target - (l.offset + l.ratio * $1.source)) * $1.weight }
    }

    private static func robust(_ a: [SyncAnchor], affine: Bool, _ o: Options) -> (line: Line, inliers: Int) {
        func fit(_ a: [SyncAnchor]) -> Line { affine ? affineLine(a, o) : offsetLine(a) }
        let first = fit(a), r = a.map { $0.target - (first.offset + first.ratio * $0.source) }
        let center = SyncMath.median(r), band = max(o.inlierFloor, SyncMath.spread(r) * 3.5)
        let near = zip(a, r).filter { abs($1 - center) <= band }.map(\.0)
        let used = near.count >= min(3, a.count) ? near : a
        return (fit(used), used.count)
    }

    private static func pieces(_ a: [SyncAnchor], _ base: Line, _ o: Options) -> [Piece] {
        var all = [Piece(from: 0, to: a.count, line: base)]
        let cost = o.penalty * Double(a.count)
        while all.count < o.pieces {
            var best: (index: Int, split: Int, left: Line, right: Line, gain: Double)?
            for (i, p) in all.enumerated() where p.to - p.from >= o.minAnchors * 2 {
                let whole = error(a[p.from..<p.to], p.line)
                for split in stride(from: p.from + o.minAnchors, through: p.to - o.minAnchors, by: max(1, (p.to - p.from) / 80)) {
                    let l = a[p.from..<split], r = a[split..<p.to], left = leastSquares(l, o), right = leastSquares(r, o)
                    let gain = whole - error(l, left) - error(r, right) - cost
                    if best == nil || gain > best!.gain { best = (i, split, left, right, gain) }
                }
            }
            guard let b = best, b.gain > 0 else { break }
            let p = all[b.index]
            all.replaceSubrange(b.index...b.index, with: [Piece(from: p.from, to: b.split, line: b.left), Piece(from: b.split, to: p.to, line: b.right)])
        }
        return all.map { Piece(from: $0.from, to: $0.to, line: robust(Array(a[$0.from..<$0.to]), affine: true, o).line) }
    }

    private static func join(_ a: [SyncAnchor], _ pieces: [Piece]) -> SyncTransform {
        .piecewise(pieces.enumerated().map { i, p in
            let first = a[p.from].source, last = a[p.to - 1].source, next = p.to < a.count ? a[p.to].source : last
            return .init(from: i == 0 ? 0 : (a[p.from - 1].source + first) / 2, to: i == pieces.count - 1 ? max(last, next) : (last + next) / 2,
                         offset: p.line.offset, ratio: p.line.ratio)
        })
    }

    /// Time never runs back where one piece ends and the next begins.
    private static func isForward(_ t: SyncTransform) -> Bool {
        let all = t.segments
        for (i, s) in all.enumerated() {
            guard s.from.isFinite, s.to.isFinite, s.offset.isFinite, s.ratio.isFinite, s.from < s.to, s.ratio > 0 else { return false }
            guard i > 0 else { continue }
            let p = all[i - 1]
            if p.to != s.from || s.offset + s.ratio * s.from < p.offset + p.ratio * s.from { return false }
        }
        return !all.isEmpty
    }
}
