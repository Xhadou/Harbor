import Foundation

/// Syncing by hand from the lines themselves: a line, and the moment it was heard (text-sync.ts).
public enum SyncByLines {
    public struct Point: Equatable, Sendable {
        /// When the subtitle has the line, and when it is said.
        public var line, heard: Double
        public init(line: Double, heard: Double) { self.line = line; self.heard = heard }
    }

    /// Lines moved together, on top of the rest.
    public struct Part: Equatable, Sendable {
        public var lines: ClosedRange<Int>
        public var offset: Double
        public init(lines: ClosedRange<Int>, offset: Double) { self.lines = lines; self.offset = SyncMath.round3(offset) }
    }

    /// How far a time moves. Two lines far enough apart also give the rate.
    public static func shift(_ points: [Point], nudge: Double) -> @Sendable (Double) -> Double {
        guard let latest = points.last else { return { _ in nudge } }
        let s = points.stableSorted({ $0.line }), a = s[0], b = s[s.count - 1], d = a.heard - a.line, span = b.line - a.line
        let slope = (b.heard - b.line - d) / span
        // Presses close together measure the viewer's hand, not the film's rate.
        guard points.count > 1, span >= 3, slope.isFinite, abs(slope) <= 0.05 else { return { _ in latest.heard - latest.line + nudge } }
        return { d + slope * ($0 - a.line) + nudge }
    }

    public static func apply(_ cues: [SubCue], _ points: [Point], nudge: Double = 0, parts: [Part] = []) -> [SubCue] {
        let f = shift(points, nudge: nudge)
        return cues.enumerated().map { i, c in
            let extra = parts.reduce(0) { $0 + ($1.lines.contains(i) ? $1.offset : 0) }
            let start = SyncMath.round3(max(0, c.start + f(c.start) + extra))
            return SubCue(start: start, end: max(start + 0.001, SyncMath.round3(c.end + f(c.end) + extra)), text: c.text)
        }
    }
}
