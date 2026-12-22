import Foundation

/// When somebody speaks against when a line is shown, without the words (autosync/drift-dsp.ts).
public enum SyncSpeech {
    static let deadband = 0.25, minMatch = 0.55, minCoverage = 0.5, minLead = 1.3

    /// What one stretch of sound came to, for the log.
    public struct Note: Equatable, Sendable {
        public var start, length: Double
        public var onsets: Int
        public var match, coverage, rival, lag: Double?
        public var accepted = false
    }

    private struct Anchor { var source, lag: Double }

    static func mask(_ spans: some Sequence<ClosedRange<Double>>, from: Double, count n: Int, hz: Double) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        for s in spans {
            let lo = max(0, ((s.lowerBound - from) * hz - 0.5).rounded(.up)), hi = min(Double(n - 1), ((s.upperBound - from) * hz - 0.5).rounded(.down))
            if lo <= hi { for i in Int(lo)...Int(hi) { out[i] = 1 } }
        }
        return out
    }

    /// The normalised correlation of speech with lines moved by `shift` steps, and how much of the lines is spoken over.
    static func match(_ speech: [Float], _ cue: ArraySlice<Float>, shift: Int = 0) -> (match: Double, coverage: Double) {
        let n = speech.count, from = max(0, shift), to = min(n, n + shift)
        guard from < to else { return (0, 0) }
        let base = cue.startIndex - shift, count = Double(to - from)
        var sx = 0.0, sy = 0.0
        for i in from..<to { sx += Double(speech[i]); sy += Double(cue[base + i]) }
        let mx = sx / count, my = sy / count
        var num = 0.0, xx = 0.0, yy = 0.0, both = 0.0
        for i in from..<to {
            let x = Double(speech[i]), y = Double(cue[base + i]), dx = x - mx, dy = y - my
            num += dx * dy; xx += dx * dx; yy += dy * dy; both += x * y
        }
        let den = (xx * yy).squareRoot()
        return (den > 0 ? num / den : 0, sy > 0 ? both / sy : 0)
    }

    /// Words a breath apart are one phrase.
    private static func phrases(_ spans: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        var out: [ClosedRange<Double>] = []
        for s in spans.filter({ $0.upperBound > $0.lowerBound }).stableSorted({ $0.lowerBound - $1.lowerBound }) {
            if let last = out.last, s.lowerBound - last.upperBound <= 0.4 { out[out.count - 1] = last.lowerBound...max(last.upperBound, s.upperBound) } else { out.append(s) }
        }
        return out
    }

    private static func anchors(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], _ windows: [SyncSpan], maxLag: Double, note: ((Note) -> Void)?) -> [Anchor] {
        let hz = 10.0, pad = Int((maxLag * hz).rounded(.down)), spoken = phrases(speech), shown = phrases(cues)
        var out: [Anchor] = [], end = -Double.infinity
        for w in windows.stableSorted({ $0.start }) {
            guard w.start.isFinite, w.length.isFinite, (5...120).contains(w.length), w.start >= end else { continue }
            end = w.start + w.length
            let n = Int(JS.round(w.length * hz)), s = mask(spoken, from: w.start, count: n, hz: hz)
            let onsets = (1..<n).count { s[$0] > 0 && s[$0 - 1] == 0 }
            guard onsets >= 2 else { note?(Note(start: w.start, length: w.length, onsets: onsets)); continue }
            let m = mask(shown, from: w.start - Double(pad) / hz, count: n + 2 * pad, hz: hz)
            // Every candidate is judged on the same sound, however far it moves.
            let fits = (0...2 * pad).map { i in (lag: Double(pad - i) / hz, fit: match(s, m[i..<(i + n)])) }.stableSorted { $1.fit.match - $0.fit.match }
            let best = fits[0], rival = fits.first { abs($0.lag - best.lag) >= 2 }
            let ok = best.fit.match >= minMatch && best.fit.coverage >= minCoverage && rival.map { best.fit.match > minLead * $0.fit.match } ?? false
            note?(Note(start: w.start, length: w.length, onsets: onsets, match: best.fit.match, coverage: best.fit.coverage, rival: rival?.fit.match, lag: best.lag, accepted: ok))
            if ok { out.append(Anchor(source: w.start + w.length / 2 - best.lag, lag: best.lag)) }
        }
        return out
    }

    /// The delay in the scene being watched. It takes half a minute of agreeing sound, and says nothing
    /// of the rest of the film.
    public static func sceneOffset(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], _ windows: [SyncSpan], maxLag: Double = 30,
                                   note: ((Note) -> Void)? = nil) -> Double? {
        let a = anchors(speech, cues, windows, maxLag: maxLag, note: note)
        let heard = a.reduce(0.0) { sum, x in sum + (windows.first { abs($0.start + $0.length / 2 - (x.source + x.lag)) < 0.01 }?.length ?? 0) }
        let lags = a.map(\.lag)
        guard heard >= 30, SyncMath.range(lags) <= 1 else { return nil }
        let offset = SyncMath.median(lags)
        return abs(offset) < deadband ? 0 : offset
    }

    /// The whole film's correction from samples far apart: a delay from three, a rate from four over half of it.
    static func filmTransform(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], _ windows: [SyncSpan], maxLag: Double, duration: Double) -> SyncTransform? {
        let a = anchors(speech, cues, windows, maxLag: maxLag, note: nil), lags = a.map(\.lag)
        guard a.count >= 3 else { return nil }
        if SyncMath.range(lags) <= 1 {
            let o = SyncMath.median(lags)
            return abs(o) >= deadband ? .affine(offset: o, ratio: 1) : nil
        }
        guard a.count >= 4, a.last!.source - a[0].source >= max(600, duration * 0.5) else { return nil }
        let n = Double(a.count), mx = a.reduce(0) { $0 + $1.source } / n, my = a.reduce(0) { $0 + $1.lag } / n
        let slope = a.reduce(0) { $0 + ($1.source - mx) * ($1.lag - my) } / a.reduce(0) { $0 + ($1.source - mx) * ($1.source - mx) }
        let offset = my - slope * mx
        guard slope.isFinite, abs(slope) <= 0.005, !a.contains(where: { abs(offset + slope * $0.source - $0.lag) > 0.5 }),
              max(abs(offset), abs(offset + slope * duration)) <= maxLag else { return nil }
        return .affine(offset: offset, ratio: 1 + slope)
    }
}
