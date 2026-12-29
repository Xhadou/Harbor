import Foundation

/// A stretch of the film with enough being said to sync by (autosync/scene-window.ts).
public struct SyncScene: Equatable, Sendable {
    public var start, end: Double
    /// Different lines said in it.
    public var lines: Int
    /// The lines' times from its start.
    public var spans: [ClosedRange<Double>]
    /// How far it is from where the viewer is.
    public var distance: Double

    public static let length = 45.0

    /// Scenes near `position`, the best first. With `buffered`, only those wholly in it.
    public static func near(_ position: Double, _ cues: [SubCue], duration: Double, length: Double = length, buffered: [ClosedRange<Double>]? = nil,
                            minimum: Int = 4) -> [SyncScene] {
        guard position.isFinite, duration.isFinite, length > 0, duration >= length else { return [] }
        let focus = SyncMath.clamp(position, 0, duration), last = duration - length, ranges = buffered.map(merged)
        let said = cues.compactMap { c in c.start.isFinite && c.end.isFinite && c.end > c.start ? SyncWords.dialogue(c.text, "").map { (c, $0) } : nil }
        var starts = [focus, focus - length / 2, focus - length] + (ranges ?? []).flatMap { [$0.lowerBound, $0.upperBound - length] }
        starts += (0...Int(((length + 180) / 5).rounded(.up))).map { focus - length - 90 + Double($0) * 5 }
        var seen = Set<Double>(), out: [SyncScene] = []
        for s in starts {
            let start = SyncMath.clamp(s, 0, last), end = start + length
            guard seen.insert(JS.round(start * 1000)).inserted else { continue }
            let away = focus < start ? start - focus : focus > end ? focus - end : 0
            guard away <= 90, ranges?.contains(where: { $0.lowerBound <= start + 0.05 && $0.upperBound >= end - 0.05 }) ?? true else { continue }
            var words = Set<String>(), spans: [ClosedRange<Double>] = []
            for (c, w) in said where c.end > start + 0.5 && c.start < end && words.insert(w).inserted {
                spans.append(max(0, c.start - start)...min(length, c.end - start))
            }
            if spans.count >= minimum { out.append(SyncScene(start: start, end: end, lines: spans.count, spans: spans, distance: away)) }
        }
        // Something said close by, but a fuller scene just behind beats a sparse one here.
        func middle(_ s: SyncScene) -> Double { abs(s.start + length / 2 - focus) }
        return out.stableSorted({ -(Double(min(12, $0.lines)) * 2.5 - $0.distance * 0.35 - middle($0) * 0.06) }, { $0.distance }, { middle($0) })
    }

    /// Another scene to listen to after one that said too little: the next one, already buffered.
    public static func retry(_ scenes: [SyncScene], position: Double, after failed: Double) -> SyncScene? {
        scenes.filter { $0.start >= position && $0.start - failed >= ($0.end - $0.start) / 3 }.stableSorted({ $0.start }).first
    }

    private static func merged(_ r: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        var out: [ClosedRange<Double>] = []
        for x in r.filter({ $0.upperBound > $0.lowerBound }).stableSorted({ $0.lowerBound }) {
            if let l = out.last, x.lowerBound <= l.upperBound + 0.01 { out[out.count - 1] = l.lowerBound...max(l.upperBound, x.upperBound) } else { out.append(x) }
        }
        return out
    }
}
