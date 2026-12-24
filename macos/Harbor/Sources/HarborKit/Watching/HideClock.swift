import Foundation

/// How long the skip button still stands: its time waits while the pointer is on it (skip-pill.tsx).
public struct HideClock: Hashable, Sendable {
    public let seconds: Double
    private var spent = 0.0
    /// Nil while it is held.
    private var since: Date?

    /// Nil where the button stays for the whole segment.
    public init?(seconds: Int, now: Date) { self.init(lasting: Double(seconds), now: now) }

    public init?(lasting: Double, now: Date) {
        guard lasting > 0 else { return nil }
        seconds = lasting; since = now
    }

    public var held: Bool { since == nil }

    /// How much of the line is filled, 0 to 1.
    public func filled(_ now: Date) -> Double { min(1, max(0, passed(now) / seconds)) }
    public func left(_ now: Date) -> Double { max(0, seconds - passed(now)) }
    public func over(_ now: Date) -> Bool { !held && left(now) <= 0 }

    public mutating func hold(_ on: Bool, now: Date) {
        guard on != held else { return }
        spent = passed(now)
        since = on ? nil : now
    }

    private func passed(_ now: Date) -> Double { spent + (since.map { now.timeIntervalSince($0) } ?? 0) }
}
