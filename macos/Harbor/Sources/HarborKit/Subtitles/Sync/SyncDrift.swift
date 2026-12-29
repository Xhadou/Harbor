import Foundation

/// Watches a subtitle that was timed, and nudges it where it slips as the film goes on (autosync/drift-monitor.ts
/// and drift-dsp.ts). It holds no clock and asks for nothing itself: the player tells it where the film is, brings
/// the speech it wants to hear, and moves the subtitle by what comes back.
public struct SyncDrift: Sendable {
    /// Seconds: one stretch of sound, how often one is heard, and how far behind the viewer it ends.
    static let length = 30.0, every = 20.0, behind = 2.0
    static let maxLag = 2.5, stepCap = 1.0, totalCap = 2.0, damping = 0.85, rest = 30.0, memory = 120.0, qualityMemory = 90.0
    static let steady = 3, spread = 0.12, agree = 0.2, minSpeech = 0.08, hz = 50.0

    public struct Now: Sendable {
        public var at, delay, speed: Double
        public var playing: Bool
        public init(at: Double, delay: Double, speed: Double, playing: Bool) { self.at = at; self.delay = delay; self.speed = speed; self.playing = playing }
    }

    /// How speech and lines lie against each other in one stretch.
    struct Fit { var lag, match, coverage, lead, z: Double }
    private struct Sample { var at, delay, share: Double; var from: Double; var speech: [ClosedRange<Double>]; var cues: [ClosedRange<Double>]; var fit: Fit }

    private let cues: [ClosedRange<Double>]
    private var samples: [Sample] = []
    private var moved = 0.0, mine: Double?
    private var lastHeard = -Double.infinity, restUntil = -Double.infinity
    private var last: (at: Double, time: Double)?
    private var turns: [Double] = [], lastSign = 0.0
    /// It went to and fro, or as far as it may: it leaves the subtitle alone from here.
    public private(set) var done = false

    public init(cues: [SubCue]) { self.cues = cues.filter { $0.end >= $0.start }.map { $0.start...$0.end } }

    /// The stretch to hear now, or nil. `time` is any clock that runs on, in seconds.
    public mutating func look(_ now: Now, time: Double) -> SyncSpan? {
        // Moved by someone else: measured afresh from there.
        if let m = mine, abs(now.delay - m) > 0.02 { moved = 0; mine = now.delay; samples = [] }
        if let l = last {
            let film = now.at - l.at, clock = max(0, time - l.time) * now.speed
            if film < -0.5 || now.playing && film - clock > 2 {
                samples = []
                lastHeard = now.at
                restUntil = now.at + Self.rest / 2
                last = (now.at, time)
                return nil
            }
        }
        last = (now.at, time)
        guard !done, now.playing, abs(now.speed - 1) <= 0.05, cues.count >= 4, now.at - lastHeard >= Self.every else { return nil }
        let from = now.at - Self.behind - Self.length
        guard from >= 0 else { return nil }
        lastHeard = now.at
        return SyncSpan(start: from, length: Self.length)
    }

    /// What was said in `span`, heard while the film stood as in `now`: the subtitle's new delay, or nil to leave it.
    public mutating func hear(_ speech: [ClosedRange<Double>], in span: SyncSpan, _ now: Now) -> Double? {
        let from = span.start, to = from + span.length
        let near = cues.filter { $0.upperBound + now.delay >= from - Self.maxLag && $0.lowerBound + now.delay <= to + Self.maxLag }
        let share = SyncMath.unit(speech.reduce(0) { $0 + max(0, min($1.upperBound, to) - max($1.lowerBound, from)) } / span.length)
        let fit = Self.fit(speech, near, delay: now.delay, from: from)
        let usable = share >= Self.minSpeech && near.count >= 3 && fit.match >= SyncSpeech.minMatch && fit.coverage >= SyncSpeech.minCoverage && fit.lead >= SyncSpeech.minLead
            && Self.onsets(speech, near, delay: now.delay, from: from, to: to).map { abs($0 - fit.lag) <= Self.agree } == true
        samples.removeAll { $0.at < now.at - Self.memory - 5 }
        guard usable else { return nil }
        samples.append(Sample(at: now.at, delay: now.delay, share: share, from: from, speech: speech, cues: near, fit: fit))
        guard now.at >= restUntil, let slip = slip(now.at) else { return nil }

        let step = SyncMath.clamp(slip * Self.damping, -Self.stepCap, Self.stepCap)
        guard abs(moved + step) <= Self.totalCap else { done = true; return nil }
        // Heard no better there, it stays.
        let recent = samples.filter { now.at - $0.at <= Self.qualityMemory }
        let before = Self.quality(recent, moved: 0), after = Self.quality(recent, moved: step)
        guard after.match >= SyncGate.minMatch, after.coverage >= SyncGate.minCoverage, after.match - before.match >= SyncGate.improvement else { return nil }

        let to2 = now.delay + step
        moved += step; mine = to2
        restUntil = now.at + Self.rest
        samples = []
        if lastSign != 0, step.sign != lastSign.sign { turns.append(now.at) }
        lastSign = step
        turns.removeAll { now.at - $0 > 240 }
        if turns.count >= 2 { done = true }
        return to2
    }

    /// The last few all say the same.
    private func slip(_ at: Double) -> Double? {
        let last = samples.filter { at - $0.at <= Self.memory }.suffix(Self.steady).map(\.fit.lag)
        guard last.count == Self.steady, last.allSatisfy({ $0 > 0 }) || last.allSatisfy({ $0 < 0 }), SyncMath.spread(last) <= Self.spread else { return nil }
        let m = SyncMath.median(last)
        return abs(m) < SyncSpeech.deadband ? nil : m
    }

    // MARK: Measuring

    private static func masks(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], delay: Double, from: Double) -> ([Float], [Float]) {
        let n = Int(length * hz)
        return (SyncSpeech.mask(speech, from: from, count: n, hz: hz), SyncSpeech.mask(cues.map { $0.lowerBound + delay...$0.upperBound + delay }, from: from, count: n, hz: hz))
    }

    static func fit(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], delay: Double, from: Double) -> Fit {
        let (s, c) = masks(speech, cues, delay: delay, from: from), most = Int(maxLag * hz)
        let curve = (-most...most).map { SyncSpeech.match(s, c[...], shift: $0) }
        let best = curve.indices.reduce(0) { curve[$1].match > curve[$0].match ? $1 : $0 }, top = curve[best].match
        let guardBand = Int(0.4 * hz), rival = curve.indices.filter { abs($0 - best) > guardBand }.map { curve[$0].match }.max() ?? -1
        let mean = curve.reduce(0) { $0 + $1.match } / Double(curve.count)
        let deviation = (curve.reduce(0) { $0 + ($1.match - mean) * ($1.match - mean) } / Double(curve.count)).squareRoot()
        return Fit(lag: Double(best - most) / hz, match: max(0, top), coverage: curve[best].coverage, lead: rival > 0 ? max(0, top) / rival : top > 0 ? 3 : 0, z: (top - mean) / (deviation == 0 ? 1e-6 : deviation))
    }

    /// How far the lines begin from where somebody starts to speak.
    static func onsets(_ speech: [ClosedRange<Double>], _ cues: [ClosedRange<Double>], delay: Double, from: Double, to: Double) -> Double? {
        let starts = speech.map(\.lowerBound).filter { $0 >= from - 1 && $0 <= to + 1 }
        let off = cues.compactMap { c -> Double? in
            let at = c.lowerBound + delay
            guard at >= from - 1, at <= to + 1, let near = starts.min(by: { abs($0 - at) < abs($1 - at) }), abs(near - at) <= 1 else { return nil }
            return near - at
        }
        return off.count >= 3 ? SyncMath.median(off) : nil
    }

    private static func quality(_ samples: [Sample], moved: Double) -> (match: Double, coverage: Double) {
        var match = 0.0, coverage = 0.0, sum = 0.0
        for s in samples {
            let (a, b) = masks(s.speech, s.cues, delay: s.delay, from: s.from), q = SyncSpeech.match(a, b[...], shift: Int((moved * hz).rounded())), w = max(0.05, s.share)
            match += q.match * w; coverage += q.coverage * w; sum += w
        }
        return sum == 0 ? (0, 0) : (match / sum, coverage / sum)
    }
}
