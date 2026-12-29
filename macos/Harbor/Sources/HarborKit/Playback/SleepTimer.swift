import Foundation

/// When the film stops by itself (use-sleep-timer.ts): after some minutes, or at the end of this
/// episode or the next.
public enum SleepTimer: Hashable, Sendable {
    case off
    case at(Date, minutes: Int)
    /// Episodes still to be played out, this one included.
    case episodes(Int)

    public static let minutes = [15, 30, 45, 60, 120, 180, 240, 360]

    public static func label(minutes m: Int) -> String {
        m == 60 ? tr("1 hour") : m > 60 && m % 60 == 0 ? tr("{n} hours", ["n": m / 60]) : tr("{n} min", ["n": m])
    }

    /// Said on the speed button: the time left, or the episodes.
    public func short(_ now: Date) -> String? {
        switch self {
        case .off: nil
        case .at: left(now).map { "\($0 / 60):" + String(format: "%02d", $0 % 60) }
        case .episodes(let n): n > 1 ? tr("+{n} ep", ["n": n]) : tr("End ep")
        }
    }

    /// The same in words, as the button beside Downloads says it.
    public func status(_ now: Date) -> String? {
        switch self {
        case .off: nil
        case .at:
            left(now).map { s in tr("Pausing in {time}", ["time": s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)]) }
        case .episodes(let n): n > 1 ? tr("Pausing after {n} more", ["n": n]) : tr("Pausing when this one ends")
        }
    }

    /// Seconds left of a timer in minutes.
    public func left(_ now: Date) -> Int? {
        guard case .at(let end, _) = self else { return nil }
        return max(0, Int(end.timeIntervalSince(now).rounded(.up)))
    }

    public func due(_ now: Date) -> Bool { left(now) == 0 }

    /// An episode played to its end: whether to stop there.
    public mutating func episodeEnded() -> Bool {
        guard case .episodes(let n) = self else { return false }
        self = n > 1 ? .episodes(n - 1) : .off
        return n <= 1
    }

    /// Something else was started by hand: "this episode" no longer means anything.
    public mutating func startedAnother() { if self == .episodes(1) { self = .off } }
}
