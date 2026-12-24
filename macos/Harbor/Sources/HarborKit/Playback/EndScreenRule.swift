import Foundation

/// When "More like this" stands at a film's end (use-end-screen.ts, series-finale.ts). Seconds throughout.
public struct EndScreenRule: Sendable {
    public enum Mode: Hashable, Sendable {
        /// The film is over: it has the whole window.
        case full
        /// The film plays on in a corner.
        case shrink
    }

    public enum Step: Hashable, Sendable {
        case none, show(Mode)
        /// Nothing to recommend: the player closes as it would without this screen.
        case close
        /// The viewer went back to the film's start: it steps aside.
        case away
    }

    /// Where the film is.
    public struct Place: Sendable {
        public var position: Double, duration: Double, playing: Bool, ended: Bool
        public init(position: Double, duration: Double, playing: Bool, ended: Bool) {
            self.position = position; self.duration = duration; self.playing = playing; self.ended = ended
        }
        var isNaturalEnd: Bool { ended && (duration <= 0 || position / duration >= 0.85) }
    }

    /// Clips never get one.
    public static let shortest = 90.0
    /// At the film's end only; 0 is never.
    public static let atEnd = -1
    public static let leads = [-1, 0, 30, 60, 120, 180, 300]
    public static let countdowns = [5, 10, 15, 20, 30]

    public private(set) var mode: Mode?
    private var early = false, over = false, lead: Int?
    private var since: Double?

    public init() {}

    /// `lead`: how long before the end it comes. `titles`: how many there are to show, nil while they aren't known.
    public mutating func look(_ p: Place, lead: Int, titles: Int?, now: Double) -> Step {
        if lead != self.lead { self.lead = lead; early = false; since = nil }
        let atStart = p.position > 0 && p.position < 30
        if let mode {
            if atStart { self.mode = nil; return .away }
            if mode == .shrink, p.isNaturalEnd { self.mode = .full; over = true; return .show(.full) }
            return .none
        }
        guard lead != 0, let titles, p.duration >= Self.shortest else { return .none }
        if atStart { early = false; over = false }
        if p.isNaturalEnd || (!p.playing && p.position >= p.duration - 1) {
            if over { return .none }
            over = true
            guard titles > 0 else { return .close }
            mode = .full
            return .show(.full)
        }
        guard lead > 0, Double(lead) < p.duration, titles > 0 else { return .none }
        guard p.position >= p.duration - Double(lead) else { since = nil; return .none }
        // A replay is near the end for a moment before it is back at the start.
        guard let from = since else { since = now; return .none }
        guard now - from >= 1.5, !early else { return .none }
        early = true
        mode = .shrink
        return .show(.shrink)
    }

    public mutating func dismiss() { mode = nil }

    // MARK: A lead of the viewer's own

    /// Minutes and seconds as typed, either alone being enough: 30 of the one and 59 of the other at most. Nil for none.
    public static func lead(minutes: String, seconds: String) -> Int? {
        func number(_ s: String, most: Int) -> Int { min(Int(s.filter { $0.isASCII && $0.isNumber }.prefix(6)) ?? 0, most) }
        let all = number(minutes, most: 30) * 60 + number(seconds, most: 59)
        return all > 0 ? all : nil
    }

    // MARK: Which episode is a show's last

    /// No episode follows `video`, not even one that is still to air; with `airing`, the newest that has aired will do.
    public static func isFinale(_ video: Video, of all: [Video], airing: Bool, now: Int) -> Bool {
        guard let at = all.first(where: { $0.id == video.id }) ?? all.first(where: { $0.season == video.season && $0.episode == video.episode }) else { return false }
        func after(_ a: Video, _ b: Video) -> Bool { (a.season, a.episode) > (b.season, b.episode) }
        guard all.contains(where: { after($0, at) }) else { return true }
        guard airing else { return false }
        var last: Video?
        for v in all { if let ms = v.released.flatMap({ ISODate.dateMs($0) ?? ISODate.instantMs($0) }), ms <= now, last.map({ after(v, $0) }) ?? true { last = v } }
        return last.map { ($0.season, $0.episode) == (at.season, at.episode) } ?? false
    }
}
