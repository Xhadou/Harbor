import Foundation

/// A clip that stands where a film should be: a debrid service's "not cached yet", or "removed"
/// (dead-streams.ts, use-stub-detection.ts).
public enum PlaceholderClip {
    /// Shorter than this: nothing is kept of it, and nothing follows it.
    public static let keepsFrom = 150.0
    /// Shorter than this it may stand in for the film.
    static let looksFrom = 180.0

    public static func tooShort(_ durationSec: Double?) -> Bool { durationSec.map { $0 > 0 && $0 < keepsFrom } ?? false }

    /// What the title and its source say decides: a short of a minute is no placeholder, and an anime's length is often not known.
    public static func standsIn(durationSec: Double, runtimeMinutes: Int?, anime: Bool = false, bytes: Double? = nil) -> Bool {
        guard durationSec > 0, durationSec < looksFrom else { return false }
        let runtime = runtimeMinutes.flatMap { $0 > 0 ? $0 * 60 : nil }
        if let runtime, runtime < 90 { return false }
        if anime, runtime.map({ $0 < 600 }) ?? true { return false }
        return bytes.map { $0 >= 100 * 1_048_576 } ?? true
    }
}

/// What a film's end brings (use-auto-next-episode.ts, use-auto-end-exit.ts, use-queue-advance.ts).
public enum FilmEnd: Hashable, Sendable {
    case next, close
    /// The last picture stays.
    case stay

    /// `nearEnd`: it was opened close to its end already. `queued`: it plays from the queue.
    public static func of(durationSec: Double?, hasNext: Bool, autoPlay: Bool, queued: Bool = false, nearEnd: Bool = false) -> FilmEnd {
        if nearEnd { return .stay }
        let whole = (durationSec ?? 0) >= PlaceholderClip.keepsFrom
        if hasNext, autoPlay { return whole ? .next : .stay }
        return queued && !whole ? .stay : .close
    }
}

/// What the player's tick looks at beside the film's place, for one video. Times are seconds of a clock that
/// goes on while the Mac sleeps.
public struct SteadyWatch: Sendable {
    /// It was opened from 80% on, or from the point the viewer chose for "watched" where that is later.
    public private(set) var nearEnd: Bool?
    private var seen: Double?
    private var dark: Double?
    private var pictured = false

    public init() {}

    /// Another video: what the one before showed says nothing about it.
    public mutating func another() { self = SteadyWatch(seen: seen) }
    /// The same video from another source.
    public mutating func anotherSource() { dark = nil; pictured = false }

    private init(seen: Double?) { self.seen = seen }

    /// The first place it plays from.
    public mutating func began(at sec: Double, of duration: Double?, watched point: Double?) {
        guard nearEnd == nil, let duration, duration > 0, sec > 0 else { return }
        nearEnd = sec / duration >= max(0.8, point ?? 0)
    }

    /// The Mac slept since the last tick (use-wake-reconnect.ts).
    public mutating func slept(now: Double) -> Bool {
        defer { seen = now }
        return seen.map { now - $0 >= 30 } ?? false
    }

    /// Sound has played for a while and no picture came with it. Peers get longer.
    public mutating func isDark(picture: Bool, playing: Bool, peers: Bool, now: Double) -> Bool {
        if picture { pictured = true }
        guard !pictured, playing else { dark = nil; return false }
        guard let since = dark else { dark = now; return false }
        return now - since > (peers ? 20 : 6)
    }
}
