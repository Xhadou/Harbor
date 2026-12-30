/// How many bytes mpv read, worked out from the speed it shows; it has no sum of its own to ask for.
///
/// Once a second or later, as long as something moves, mpv takes the speed since the last time and shows the mean of
/// it and the one before (`update_cache` in demux.c). So each second's own speed is twice what is shown less the one
/// before, and that times the time between two such moments is what was read. Taking the shown speed times the time
/// instead loses most of a burst after a pause, which is how a film with a full cache is read.
public struct ReadCount: Sendable {
    /// `demuxer-cache-state` at a moment of mpv's clock, in seconds.
    public struct Reading: Sendable {
        public var time: Double
        /// `raw-input-rate`: bytes a second.
        public var rate: Int64
        /// How far the film is read.
        public var end: Double?
        /// Enough is read for now.
        public var idle: Bool

        public init(time: Double, rate: Int64, end: Double?, idle: Bool) { self.time = time; self.rate = rate; self.end = end; self.idle = idle }
    }

    private var last: Reading?
    /// Between what the speed of the last stretch by itself lies: the same, unless a look was missed.
    private var speed = 0.0 ... 0.0
    /// When mpv took it. Its first stretch began with its clock.
    private var taken = 0.0
    /// When it last read on, and whether it has at every look since `taken`.
    private var readAt = 0.0, steady = false

    public init() {}

    /// mpv has shown what opening the film took.
    public var began: Bool { taken > 0 }

    /// The bytes read by now that weren't counted yet. Asked about four times a second.
    public mutating func next(_ r: Reading) -> Int64 {
        let last = last ?? Reading(time: r.time, rate: 0, end: nil, idle: false)
        let before = last.time, now = r.time, reads = last.end != r.end
        // Asked too late, mpv has taken more than one speed meanwhile.
        let late = now - before > 1.9
        defer { self.last = r; if reads { readAt = (before + now) / 2 } }
        steady = steady && reads
        // It takes one with the first packet after a second, and once it rests a second after the last.
        let due = (reads ? taken : max(taken, readAt)) + 1
        var bytes = 0.0

        if r.rate == 0, last.rate == 0, taken == 0 {
            // It has begun, with too little to show.
            if r.end != nil { taken = now; steady = true }
        } else if r.rate == 0, last.rate == 0, reads, before - due > 0.35 {
            // It reads on after a rest.
            taken = (before + now) / 2; steady = true
        } else if r.rate != last.rate {
            let at = if taken == 0 || due > now { now } else if due >= before { due } else if before - due < 0.15 { before } else { (before + now) / 2 }
            let gap = last.rate == 0 && steady ? min(at - taken, 1.03) : at - taken
            bytes = own(r.rate, late: late) * gap
            taken = at; steady = true
        } else if now > due + 0.3, reads || (r.idle && r.rate > 0) {
            // The same speed again, but not the same look at it: it was due. While mpv waits for the server it takes none.
            let own = own(r.rate, late: late)
            bytes = late ? 0 : own * (due - taken)
            taken = late ? now : due
        }
        return Int64(max(0, bytes))
    }

    /// The film is closed: what came since mpv last took the speed.
    public func finish(at time: Double) -> Int64 {
        guard let last, last.rate > 0 else { return 0 }
        let until = steady && !last.idle ? time : readAt
        return Int64((speed.lowerBound + speed.upperBound) / 2 * min(max(0, until - taken), 1))
    }

    private mutating func own(_ shown: Int64, late: Bool) -> Double {
        let twice = 2 * Double(shown)
        if shown == 0 { speed = 0 ... 0 } else {
            // Shown in whole bytes, it is off by a little each time.
            let low = max(0, twice - speed.upperBound - 4), high = twice - speed.lowerBound + 4
            speed = late || high < low ? 0 ... twice : low ... high
        }
        return (speed.lowerBound + speed.upperBound) / 2
    }
}
