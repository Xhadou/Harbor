import Foundation

/// Where a page is going and how far it gets in a moment (smooth-scroll.ts): most of the way at first, then less.
public struct Glide: Sendable {
    static let ease = 0.055, settled = 0.5
    public private(set) var target: Double = 0

    public init() {}

    /// Further the same way adds to what is left; the other way starts from where the page is.
    public mutating func turn(_ by: Double, from now: Double, moving: Bool, within: ClosedRange<Double>) {
        let goes = moving && (target - now).sign == by.sign && target != now
        target = min(max((goes ? target : now) + by, within.lowerBound), within.upperBound)
    }

    public func next(from now: Double, after seconds: Double) -> Double {
        let left = target - now
        guard abs(left) >= Self.settled else { return target }
        return now + left * (1 - exp(-max(seconds, 0) / Self.ease))
    }
}
